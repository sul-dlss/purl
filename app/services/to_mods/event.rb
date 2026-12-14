# frozen_string_literal: true

module ToMods
  # Maps events from cocina to MODS XML
  #
  # NOTE: CocinaDisplay::Events::Event#dates is not used: it drops dates it cannot parse and
  # flattens structured values into ranges, whereas MODS must reproduce every date as recorded.
  # Location#to_s is not used either, because it decodes MARC country codes into names.
  class Event # rubocop:disable Metrics/ClassLength
    # cocina date type => MODS originInfo date element
    DATE_ELEMENT_FOR_TYPE = {
      'copyright' => 'copyrightDate',
      'capture' => 'dateCaptured',
      'creation' => 'dateCreated',
      'publication' => 'dateIssued',
      'modification' => 'dateModified',
      'validity' => 'dateValid'
    }.freeze

    # @params [Nokogiri::XML::Builder] xml
    # @params [Array<Hash>] events
    # @params [IdGenerator] id_generator
    def self.write(xml:, events:, id_generator:)
      new(xml: xml, events: events, id_generator: id_generator).write
    end

    def initialize(xml:, events:, id_generator:)
      @xml = xml
      @events = Array(events).map { |event| CocinaDisplay::Events::Event.new(event) }
      @id_generator = id_generator
    end

    def write
      events.each do |event|
        write_event(event)
      end
    end

    private

    attr_reader :xml, :events, :id_generator

    # @param [CocinaDisplay::Events::Event] event
    def write_event(event) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/AbcSize, Metrics/PerceivedComplexity
      # Event#dates drops dates it can't parse, so the dates are read as recorded.
      dates = Array(event.cocina['date']).map { |date| CocinaDisplay::DescriptiveValue.new(date) }
      names = event.contributors.filter_map { |contributor| contributor.names.first }
      return if dates.blank? && event.locations.blank? && names.blank? && event.notes.blank?

      xml.originInfo origin_info_attributes(event) do
        dates.each { |date| write_basic_date(date, event.type) }
        event.locations.each { |location| write_location(as_recorded(location)) }
        names.each { |name| xml.publisher name.value, name_attributes(name) }
        event.notes.each { |note| write_note(as_recorded(note)) }
      end
    end

    def origin_info_attributes(event)
      {
        displayLabel: event.display_label,
        eventType: event.type,
        script: event.language&.script&.code,
        lang: event.language&.code
      }.compact
    end

    # Location and Note inherit their type from the main parallel value, but MODS needs the type as
    # recorded.
    def as_recorded(node)
      CocinaDisplay::DescriptiveValue.new(node.cocina)
    end

    def write_note(note)
      if note.parallel?
        note.parallel_values.each do |parallel_note|
          write_note(parallel_note)
        end
      else
        attributes = { authority: note.source&.code }.compact
        xml.send(note_tag_for(note), note.value, attributes)
      end
    end

    def note_tag_for(note)
      type = note.type
      return 'copyrightDate' if type == 'copyright statement'
      return type if type

      'edition'
    end

    def write_location(location) # rubocop:disable Metrics/AbcSize
      place_attrs = {}.tap do |attrs|
        attrs[:supplied] = 'yes' if location.type == 'supplied'
      end
      xml.place place_attrs do
        placeterm_attrs = {
          authority: location.source&.code,
          authorityURI: location.source&.uri,
          valueURI: location.uri
        }.compact

        xml.placeTerm location.value, placeterm_attrs.merge({ type: 'text' }) if location.value
        xml.placeTerm location.code, placeterm_attrs.merge({ type: 'code' }) if location.code
      end
    end

    def write_basic_date(date, cocina_event_type)
      if date.structured?
        date_type = date.type
        structured_val_attribs = {
          encoding: date.encoding&.code,
          qualifier: date.qualifier,
          type: date_type
        }
        date_type = cocina_event_type if date_type.blank?
        date.structured_values.each do |structured_date|
          write_date_element(structured_date, date_type, structured_val_attribs)
        end
      else
        write_date_element(date, cocina_event_type)
      end
    end

    # @param [CocinaDisplay::DescriptiveValue] date
    # @param [Hash] structured_val_attribs - populated when structuredValue parent has attributes for individual date elements
    def write_date_element(date, cocina_event_type, structured_val_attribs = {}) # rubocop:disable Metrics/AbcSize
      date_type = date.type
      element_name = date_element_name(date_type, cocina_event_type, structured_val_attribs[:type])
      attributes = {}.tap do |attrs|
        attrs[:encoding] = date.encoding&.code || structured_val_attribs[:encoding]
        attrs[:qualifier] = date.qualifier || structured_val_attribs[:qualifier]
        attrs[:keyDate] = 'yes' if date.primary?
        attrs[:type] = date_type_attr(date_type, element_name)
        attrs[:calendar] = date.notes.find { |note| note.type == 'calendar' }&.value
        attrs[:point] = date_type if %w[start end].include?(date_type)
      end.compact
      xml.public_send(element_name, date.value, attributes)
    end

    def date_element_name(date_type, cocina_event_type, structured_val_type)
      el_name = DATE_ELEMENT_FOR_TYPE.fetch(structured_val_type, nil)
      return el_name if el_name.present?

      el_name = DATE_ELEMENT_FOR_TYPE.fetch(date_type, nil)
      return el_name if el_name.present?

      # the date type overrides the eventType for choosing date flavor, even if it ends up with dateOther
      return 'dateOther' if date_type.present?

      if cocina_event_type.present?
        el_name = DATE_ELEMENT_FOR_TYPE.fetch(cocina_event_type, nil)
        return el_name if el_name.present?
      end

      'dateOther'
    end

    # MODS only allows a type attr on dateOther; no other date flavors
    def date_type_attr(date_type, date_element_name)
      return unless date_element_name == 'dateOther'

      date_type if date_type.present? && %w[start end].exclude?(date_type)
    end

    # @param [CocinaDisplay::Contributors::Name] name
    def name_attributes(name)
      {
        lang: name.language&.code,
        script: name.language&.script&.code,
        transliteration: name.standard&.value
      }.compact
    end
  end
end
