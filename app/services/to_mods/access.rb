# frozen_string_literal: true

module ToMods
  # Maps the Access subschema from cocina to MODS XML
  class Access # rubocop:disable Metrics/ClassLength
    # @params [Nokogiri::XML::Builder] xml
    # @params [Hash] access a cocina DescriptiveAccessMetadata
    # @params [string] purl
    def self.write(xml:, access:, purl:)
      new(xml: xml, access: access, purl: purl).write
    end

    def initialize(xml:, access:, purl:)
      @xml = xml
      @access = access
      @purl = purl
    end

    def write
      write_purl unless purl.nil?
      return if access.nil?

      write_access_conditions

      urls.each do |url|
        xml.location do
          write_url(url)
        end
      end

      write_physical_locations
      write_digital_locations
      write_shelf_locators
      write_access_contact_locations
    end

    private

    attr_reader :xml, :access, :purl

    def urls
      @urls ||= Array(access&.dig('url')).map { |url| CocinaDisplay::Description::Url.new(url) }
    end

    def physical_locations
      Array(access['physicalLocation']).map { |location| CocinaDisplay::Description::Access.new(location) }
    end

    def digital_locations
      Array(access['digitalLocation']).map { |location| CocinaDisplay::Description::Access.new(location) }
    end

    def access_contacts
      Array(access['accessContact']).map { |contact| CocinaDisplay::Description::AccessContact.new(contact) }
    end

    def access_notes
      Array(access&.dig('note')).map { |note| CocinaDisplay::DescriptiveValue.new(note) }
    end

    def write_physical_locations
      physical_locations.reject { |physical_location| shelf_locator?(physical_location) }.each do |physical_location|
        xml.location do
          xml.physicalLocation value_or_code(physical_location), descriptive_attrs(physical_location)
        end
      end
    end

    def write_digital_locations
      digital_locations.select { |digital_location| digital_location.type == 'discovery' }.each do |digital_location|
        xml.location do
          xml.physicalLocation value_or_code(digital_location), descriptive_attrs(digital_location)
        end
      end
    end

    def write_access_contact_locations
      access_contacts.each do |access_contact|
        if access_contact.contact_email?
          xml.note access_contact.value, descriptive_attrs(access_contact).merge({ type: 'contact' })
        else
          xml.location do
            xml.physicalLocation value_or_code(access_contact), { type: 'repository' }.merge(descriptive_attrs(access_contact)) # rubocop:disable Performance/CollectionLiteralInLoop
          end
        end
      end
    end

    def write_shelf_locators
      physical_locations.select { |physical_location| shelf_locator?(physical_location) }.each do |physical_location|
        xml.location do
          xml.shelfLocator physical_location.value
        end
      end
    end

    # @param [CocinaDisplay::Description::Url] url
    def write_url(url)
      url_attrs = {
        usage: ('primary display' if url.primary?),
        displayLabel: url.link_text,
        note: url.notes.first&.value
      }.compact
      xml.url url.value, url_attrs
    end

    def primary_url_is_not_purl?
      urls.any?(&:primary?)
    end

    def write_purl
      purl_attrs = {}.tap do |attrs|
        attrs[:note] = purl_note_value(nil)
        attrs[:usage] = 'primary display' unless primary_url_is_not_purl?
        attrs[:displayLabel] = purl_note_value('display label')
      end.compact

      xml.location do
        xml.url purl, purl_attrs
      end
    end

    def purl_note_value(note_type)
      access_notes.find { |note| note.type == note_type && purl_note?(note) }&.value
    end

    # @param [CocinaDisplay::DescriptiveValue] node
    def value_or_code(node)
      node.value || node.code
    end

    # @param [CocinaDisplay::DescriptiveValue] node
    def descriptive_attrs(node)
      {
        valueURI: node.uri,
        authorityURI: node.source&.uri,
        authority: node.source&.code,
        script: node.language&.script&.code,
        lang: node.language&.code,
        type: node.type,
        displayLabel: node.display_label,
        'xlink:href' => node.value_at
      }.compact
    end

    # @param [CocinaDisplay::Description::Access] physical_location
    def shelf_locator?(physical_location)
      physical_location.type == 'shelf locator'
    end

    def write_access_conditions
      access_notes.reject { |note| purl_note?(note) }.each do |note|
        attributes = {
          type: note.type == 'access restriction' ? 'restriction on access' : note.type,
          displayLabel: note.display_label,
          'xlink:href' => note.value_at
        }.compact
        xml.accessCondition note.value, attributes
      end
    end

    def purl_note?(note)
      note.applies_to.map(&:value).include?('purl')
    end
  end
end
