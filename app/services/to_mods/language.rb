# frozen_string_literal: true

module ToMods
  # Maps languages from cocina to MODS XML
  class Language
    # @params [Nokogiri::XML::Builder] xml
    # @params [Array<Hash>] languages
    def self.write(xml:, languages:)
      new(xml: xml, languages: languages).write
    end

    def initialize(xml:, languages:)
      @xml = xml
      @languages = Array(languages).map { |language| CocinaDisplay::Languages::Language.new(language) }
    end

    def write
      languages.each do |language|
        write_basic(language)
      end
    end

    private

    attr_reader :xml, :languages

    # @param [CocinaDisplay::Languages::Language] language
    def write_basic(language) # rubocop:disable Metrics/AbcSize
      top_attributes = {
        displayLabel: language.display_label,
        # NOTE: appliesTo is an array in cocina, but it is an xml attribute (thus single value) in MODS
        objectPart: language.applies_to.first&.value,
        usage: language.status
      }.compact
      xml.language top_attributes do
        attributes = term_attributes(language)

        # Language#to_s would decode a missing value from the code, but MODS only records the cocina value.
        if language.value
          attributes[:type] = 'text'
          xml.languageTerm language.value, attributes
        end

        if language.code
          attributes[:type] = 'code'
          xml.languageTerm language.code, attributes
        end

        write_script(language.script) if language.script
      end
    end

    # @param [CocinaDisplay::DescriptiveValue] node
    def term_attributes(node)
      {
        valueURI: node.uri,
        authorityURI: node.source&.uri,
        authority: node.source&.code
      }.compact
    end

    # @param [CocinaDisplay::Languages::Script] language_script
    def write_script(language_script)
      # Script is a plain Node in CocinaDisplay, so it is read as a DescriptiveValue to get its source.
      script = CocinaDisplay::DescriptiveValue.new(language_script.cocina)
      attributes = { authority: script.source&.code }.compact

      if script.value
        attributes[:type] = 'text'
        xml.scriptTerm script.value, attributes
      end

      return unless script.code

      attributes[:type] = 'code'
      xml.scriptTerm script.code, attributes
    end
  end
end
