# frozen_string_literal: true

module ToMods
  # Maps adminMetadata from cocina to MODS XML recordInfo
  #
  # NOTE: CocinaRecord#admin_creation_event is not used: its dates are filtered to those
  # CocinaDisplay can parse, but MODS records every creation and modification date.
  class AdminMetadata
    # @params [Nokogiri::XML::Builder] xml
    # @params [Hash] admin_metadata
    def self.write(xml:, admin_metadata:)
      new(xml: xml, admin_metadata: admin_metadata).write
    end

    def initialize(xml:, admin_metadata:)
      @xml = xml
      @admin_metadata = admin_metadata
    end

    def write
      return unless admin_metadata

      xml.recordInfo do
        build_language
        build_content_source
        build_description_standard
        build_record_origin
        build_record_info_notes
        build_event
        build_identifier
      end
    end

    private

    attr_reader :xml, :admin_metadata

    def notes
      Array(admin_metadata['note']).map { |note| CocinaDisplay::DescriptiveValue.new(note) }
    end

    def build_record_origin
      notes.select { |note| note.type == 'record origin' }.each do |note|
        xml.recordOrigin note.value
      end
    end

    def build_record_info_notes
      notes.each do |info_note|
        if info_note.value_at
          xml.recordInfoNote nil, { 'xlink:href' => info_note.value_at }
        elsif info_note.type == 'record information'
          xml.recordInfoNote info_note.value
        end
      end
    end

    def build_content_source
      Array(admin_metadata['contributor']).each do |contributor|
        source = CocinaDisplay::Contributors::Contributor.new(contributor).names.first
        xml.recordContentSource source.code || source.value, with_uri_info(source)
      end
    end

    def build_description_standard
      Array(admin_metadata['metadataStandard']).map { |standard| CocinaDisplay::DescriptiveValue.new(standard) }.each do |standard|
        xml.descriptionStandard standard.code || standard.value, with_uri_info(standard)
      end
    end

    def build_event
      build_event_for('creation', 'recordCreationDate')
      build_event_for('modification', 'recordChangeDate')
    end

    def build_event_for(type, tag)
      Array(admin_metadata['event']).select { |event| event['type'] == type }.each do |event|
        Array(event['date']).map { |date| CocinaDisplay::DescriptiveValue.new(date) }.each do |date|
          xml.public_send(tag, date.value, { encoding: date.encoding&.code }.compact)
        end
      end
    end

    def build_identifier
      Array(admin_metadata['identifier']).map { |identifier| CocinaDisplay::Identifier.new(identifier) }.each do |identifier|
        id_attributes = {
          displayLabel: identifier.display_label,
          source: identifier.uri ? 'uri' : IdentifierType.mods_type_for_cocina_type(identifier.type)
        }.tap do |attrs|
          attrs[:invalid] = 'yes' if identifier.status == 'invalid'
        end.compact
        xml.recordIdentifier identifier.value || identifier.uri, id_attributes
      end
    end

    def build_language # rubocop:disable Metrics/AbcSize
      Array(admin_metadata['language']).map { |language| CocinaDisplay::Languages::Language.new(language) }.each do |language|
        xml.languageOfCataloging({ usage: language.status }.compact) do
          language_attrs = with_uri_info(language)
          # Language#to_s would decode a missing value from the code, but MODS only records the cocina value.
          xml.languageTerm language.value, language_attrs.merge(type: 'text') if language.value
          xml.languageTerm language.code, language_attrs.merge(type: 'code') if language.code
          if language.script
            script = CocinaDisplay::DescriptiveValue.new(language.script.cocina)
            script_attrs = with_uri_info(script)
            xml.scriptTerm script.value, script_attrs.merge(type: 'text')
            xml.scriptTerm script.code, script_attrs.merge(type: 'code')
          end
        end
      end
    end

    # @param [CocinaDisplay::DescriptiveValue] node
    def with_uri_info(node)
      {
        valueURI: node.uri,
        authorityURI: node.source&.uri,
        authority: node.source&.code
      }.compact
    end
  end
end
