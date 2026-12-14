# frozen_string_literal: true

module ToMods
  # Maps relatedResource from cocina to MODS relatedItem
  class RelatedResource
    # see https://docs.google.com/spreadsheets/d/1d5PokzgXqNykvQeckG2ND43B6i9_CsjfIVwS_IsphS8/edit#gid=0
    # TODO: Replace with FromMods::RelatedResource::TYPES.invert
    TYPES = {
      'has original version' => 'original',
      'has other format' => 'otherFormat',
      'has part' => 'constituent',
      'has version' => 'otherVersion',
      'in series' => 'series',
      'part of' => 'host',
      'preceded by' => 'preceding',
      'related to' => nil, # 'related to' is a null type by design
      'reviewed by' => 'reviewOf',
      'referenced by' => 'isReferencedBy',
      'references' => 'references',
      'succeeded by' => 'succeeding'
    }.freeze

    OTHER_TYPES = [
      'supplement to',
      'supplemented by',
      'derived from',
      'source of',
      'version of record',
      'identical to'
    ].freeze

    # TODO: Replace with FromMods::RelatedResource::DETAIL_TYPES.invert
    DETAIL_TYPES = {
      'location within source' => 'part',
      'volume' => 'volume',
      'issue' => 'issue',
      'chapter' => 'chapter',
      'section' => 'section',
      'paragraph' => 'paragraph',
      'track' => 'track',
      'marker' => 'marker'
    }.freeze

    OTHER_TYPE_NOTE = 'other relation type'

    # @params [Nokogiri::XML::Builder] xml
    # @params [Array<Hash>] related_resources
    # @param [string] druid
    # @param [IdGenerator] id_generator
    def self.write(xml:, related_resources:, druid:, id_generator:)
      new(xml: xml, related_resources: related_resources, druid: druid, id_generator: id_generator).write
    end

    def initialize(xml:, related_resources:, druid:, id_generator:)
      @xml = xml
      @related_resources = Array(related_resources)
      @druid = druid
      @id_generator = id_generator
    end

    def write
      related_resources.each do |related|
        if (value_at = CocinaDisplay::DescriptiveValue.new(related).value_at)
          deferred_links << value_at
          next
        end

        xml.relatedItem attributes_for(related) do
          ModsWriter.write(xml: xml, record: related_record_for(related), druid: druid, id_generator: id_generator)
        end
      end

      deferred_links.each do |value_at|
        xml.relatedItem nil, { 'xlink:href' => value_at }
      end
    end

    private

    attr_reader :xml, :related_resources, :druid, :id_generator

    # relatedItems that only link to another record are written after the others
    def deferred_links
      @deferred_links ||= []
    end

    # The related resource, without the note that is mapped to relatedItem attributes,
    # as a CocinaDisplay record that can be written like a description.
    # @return [CocinaDisplay::RelatedResource]
    def related_record_for(related)
      notes = Array(related['note']).reject { |note| note['type'] == OTHER_TYPE_NOTE }
      CocinaDisplay::RelatedResource.new(related.merge('note' => notes))
    end

    def attributes_for(related) # rubocop:disable Metrics/AbcSize
      resource = CocinaDisplay::DescriptiveValue.new(related)
      other_type_note = resource.notes.find { |note| note.type == OTHER_TYPE_NOTE }
      type = resource.type
      {}.tap do |attrs|
        if type
          if (mapped_type = TYPES[type])
            attrs[:type] = mapped_type
          elsif OTHER_TYPES.include?(type)
            attrs[:otherType] = type
          end
        end
        attrs[:displayLabel] = resource.display_label

        if other_type_note
          attrs[:otherType] = other_type_note.value
          attrs[:otherTypeURI] = other_type_note.uri
          attrs[:otherTypeAuth] = other_type_note.source&.value
        end
      end.compact
    end
  end
end
