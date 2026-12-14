# frozen_string_literal: true

module ToMods
  # Maps subjects from cocina to MODS XML
  class Subject # rubocop:disable Metrics/ClassLength
    TAG_NAME = {
      'time' => :temporal,
      'genre' => :genre,
      'occupation' => :occupation
    }.freeze
    DEORDINAL_REGEX = /(?<=[0-9])(?:st|nd|rd|th)/

    # @params [Nokogiri::XML::Builder] xml
    # @params [Array<Hash>] subjects
    # @params [Array<Hash>] forms
    # @params [IdGenerator] id_generator
    def self.write(xml:, subjects:, id_generator:, forms: [])
      new(xml: xml, subjects: subjects, forms: forms, id_generator: id_generator).write
    end

    def initialize(xml:, subjects:, forms:, id_generator:)
      @xml = xml
      @subjects = Array(subjects).map { |subject| CocinaDisplay::DescriptiveValue.new(subject) }
      @forms = Array(forms).map { |form| CocinaDisplay::DescriptiveValue.new(form) }
      @id_generator = id_generator
    end

    def write # rubocop:disable Metrics/AbcSize
      subjects.each do |subject|
        next if subject.type == 'map coordinates'

        parallel_subject_values = subject.parallel_values
        subject_value = subject
        type = nil

        # Make adjustments for a parallel person.
        if parallel_subject_values.present? && NameWriter::NAME_TYPE.key?(subject.type)
          display_values, parallel_subject_values = partition_display_values(subject)
          if parallel_subject_values.size == 1
            subject_value = parallel_subject_values.first
            parallel_subject_values = []
            type = subject.type
          end
        end

        if parallel_subject_values.size > 1
          write_parallel(subject, parallel_subject_values, alt_rep_group: id_generator.next_altrepgroup,
                                                           display_values: display_values)
        else
          write_subject(subject, subject_value, display_values: display_values, type: type)
        end
      end
      write_cartographic
    end

    private

    attr_reader :xml, :subjects, :forms, :id_generator

    def write_subject(subject, subject_value, alt_rep_group: nil, type: nil, display_values: nil)
      if subject_value.structured? || subject_value.grouped?
        write_structured_or_grouped(subject, subject_value, alt_rep_group: alt_rep_group, type: type,
                                                            display_values: display_values)
      else
        write_basic(subject, subject_value, alt_rep_group: alt_rep_group, type: type,
                                            display_values: display_values)
      end
    end

    def write_parallel(subject, subject_values, alt_rep_group:, display_values: nil)
      # A geographic and geographicCode get written as a single subject.
      if geographic_and_geographic_code?(subject, subject_values)
        xml.subject do
          subject_values.each do |geo|
            geographic(subject, geo, is_parallel: true)
          end
        end
      else
        subject_values.each do |subject_value|
          write_subject(subject, subject_value, alt_rep_group: alt_rep_group, type: subject.type,
                                                display_values: display_values)
        end
      end
    end

    def geographic_and_geographic_code?(subject, subject_values)
      subject.type == 'place' &&
        subject_values.one?(&:value) &&
        subject_values.one?(&:code)
    end

    def write_structured_or_grouped(subject, subject_value, alt_rep_group: nil, type: nil, display_values: nil) # rubocop:disable Metrics/AbcSize, Metrics/MethodLength, Metrics/PerceivedComplexity, Metrics/CyclomaticComplexity
      type ||= subject_value.type || subject.type
      xml.subject(structured_attributes_for(subject_value, type, alt_rep_group: alt_rep_group)) do
        if type == 'place' && subject_value.structured?
          hierarchical_geographic(subject_value)
        elsif type == 'time'
          time_range(subject_value)
        elsif type == 'title'
          write_title(subject_value)
        elsif NameWriter::NAME_TYPE.key?(type)
          write_structured_person(subject, subject_value, type: type, display_values: display_values)
        else
          values = subject_value.structured_values.presence || subject_value.grouped_values
          values.each do |value|
            if NameWriter::NAME_TYPE.key?(value.type)
              if value.structured?
                write_structured_person(subject, value, display_values: display_values)
              elsif value.parallel?
                write_parallel_structured_person(value)
              else
                write_person(subject, value, display_values: display_values)
              end
            else
              write_topic(subject, value, is_parallel: alt_rep_group.present?, type: type,
                                          subject_values_have_same_authority: all_values_have_same_authority?(values))
            end
          end
        end
      end
    end

    def write_title(subject_value)
      title = subject_value.cocina.except('type', 'source', 'valueLanguage')
      Title.write(xml: xml, titles: [title], id_generator: id_generator)
    end

    def structured_attributes_for(subject_value, type, alt_rep_group: nil) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/AbcSize, Metrics/PerceivedComplexity
      values = subject_value.structured_values.presence || subject_value.grouped_values
      {
        altRepGroup: alt_rep_group,
        displayLabel: subject_value.display_label,
        lang: subject_value.language&.code,
        script: subject_value.language&.script&.code
      }.tap do |attrs|
        if type == 'person'
          attrs[:authority] = authority_for(subject_value)
        else
          attrs[:valueURI] = subject_value.uri
          if subject_value.source
            # If all values in structuredValue have uri, then authority only.
            attrs[:authority] = authority_for(subject_value)
            attrs[:authorityURI] = subject_value.source.uri if !all_values_have_uri?(values) || subject_value.uri
          elsif all_values_have_lcsh_authority?(values)
            # No source, but all values in structuredValue are lcsh or naf then add authority
            attrs[:authority] = 'lcsh'
          elsif subject_value.type == 'place' && all_values_have_same_authority?(values)
            attrs[:authority] = authority_for(values.first)
          end
        end
      end.compact
    end

    def all_values_have_uri?(values)
      values.present? && values.all?(&:uri)
    end

    def all_values_have_lcsh_authority?(values)
      values.present? && values.all? { |value| authority_for(value) == 'lcsh' }
    end

    def all_values_have_same_authority?(values)
      return false if values.blank?

      check_authority = authority_for(values.first)
      return false if check_authority.nil?

      values.all? { |value| authority_for(value) == check_authority }
    end

    def write_basic(subject, subject_value, alt_rep_group: nil, type: nil, display_values: nil)
      subject_attributes = subject_attributes_for(subject_value, alt_rep_group)
      type ||= subject_value.type

      if type == 'classification'
        write_classification(subject_value.value, subject_attributes)
      elsif NameWriter::NAME_TYPE.key?(type) || type == 'name'
        xml.subject(subject_attributes) do
          write_person(subject, subject_value, display_values: display_values)
        end
      elsif !type && !subject_value.value
        # For subject only (no children).
        xml.subject subject_attributes.merge(topic_attributes_for(subject, subject_value, type))
      else
        xml.subject(subject_attributes) do
          write_topic(subject, subject_value, type: type)
        end
      end
    end

    def subject_attributes_for(subject, alt_rep_group) # rubocop:disable Metrics/AbcSize
      {
        altRepGroup: alt_rep_group,
        authority: authority_for(subject),
        lang: subject.language&.code,
        script: subject.language&.script&.code,
        usage: subject.status
      }.tap do |attrs|
        attrs[:displayLabel] = subject.display_label unless subject.type == 'genre'
        attrs[:edition] = edition(subject.source&.version) if subject.source&.version
        attrs['xlink:href'] = subject.value_at
      end.compact
    end

    def authority_for(subject)
      # Both lcsh and naf map to lcsh for the subject.
      authority = subject.source&.code
      return 'lcsh' if %w[lcsh naf].include?(authority)

      authority
    end

    def write_classification(value, attrs)
      xml.classification value, attrs
    end

    # Write nodes within MODS subject
    def write_topic(subject, subject_value, is_parallel: false, type: nil, subject_values_have_same_authority: true) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/AbcSize, Metrics/MethodLength
      type ||= subject_value.type
      topic_attributes = topic_attributes_for(subject,
                                              subject_value,
                                              type,
                                              is_parallel: is_parallel,
                                              subject_values_have_same_authority: subject_values_have_same_authority)
      case type
      when 'person'
        xml.name topic_attributes.merge(type: 'personal') do
          xml.namePart(subject_value.value) if subject_value.value
        end
      when 'name'
        xml.name topic_attributes do
          xml.namePart(subject_value.value) if subject_value.value
        end
      when 'title'
        title = subject_value.cocina.except('type', 'valueLanguage')
        title['source'] = title['source'].except('code') if subject_value.source&.code && !topic_attributes[:authority]
        Title.write(xml: xml, titles: [title],
                    id_generator: id_generator, additional_attrs: topic_attributes)
      when 'place'
        geographic(subject, subject_value, is_parallel: is_parallel)
      else
        xml.public_send(TAG_NAME.fetch(subject_value.type, :topic), subject_value.value, topic_attributes)
      end
    end

    def topic_attributes_for(subject, subject_value, type, is_parallel: false, subject_values_have_same_authority: true)
      {
        authority: authority_for_topic(subject, subject_value, type, is_parallel,
                                       subject_values_have_same_authority),
        authorityURI: subject_value.source&.uri,
        encoding: subject_value.encoding&.code,
        valueURI: subject_value.uri
      }.tap do |topic_attributes|
        if subject_value.type == 'genre'
          topic_attributes[:displayLabel] = subject_value.display_label
          topic_attributes[:usage] = subject_value.status
        end
      end.compact
    end

    def authority_for_topic(subject, subject_value, type, is_parallel, subject_values_have_same_authority) # rubocop:disable Metrics/AbcSize, Metrics/PerceivedComplexity, Metrics/CyclomaticComplexity
      authority = subject_value.source&.code
      subject_authority = subject.source&.code
      return nil unless subject_value.source&.uri ||
                        subject_value.uri ||
                        (type == 'place' && is_parallel) ||
                        (authority && subject_authority && subject_authority != authority) ||
                        (subject_authority == 'naf' && authority == 'naf' && type == 'person') ||
                        (authority && !subject_values_have_same_authority)

      authority
    end

    def geographic(subject, subject_value, is_parallel: false)
      if subject_value.code
        xml.geographicCode subject_value.code,
                           topic_attributes_for(subject, subject_value, 'place', is_parallel: is_parallel)
      else
        xml.geographic subject_value.value,
                       topic_attributes_for(subject, subject_value, 'place', is_parallel: is_parallel)
      end
    end

    def time_range(subject)
      subject.structured_values.each do |point|
        xml.temporal point.value, point: point.type, encoding: subject.encoding&.code
      end
    end

    def write_cartographic
      parallel_forms, other_forms = forms.partition(&:parallel?)

      parallel_forms.each do |parallel_form|
        alt_rep_group = id_generator.next_altrepgroup
        parallel_form.parallel_values.each do |form|
          write_parallel_cartographic_without_authority([form], alt_rep_group: alt_rep_group)
          write_cartographic_with_authority([form], alt_rep_group: alt_rep_group)
        end
      end

      write_cartographic_without_authority(other_forms)
      write_cartographic_with_authority(other_forms)
    end

    def write_cartographic_without_authority(forms) # rubocop:disable Metrics/AbcSize, Metrics/PerceivedComplexity, Metrics/CyclomaticComplexity
      # With all subject/forms without authorities.
      scale_forms = forms.select do |form|
                      form.type == 'map scale'
                    end.flat_map { |form| form.grouped_values.presence || form } # rubocop:disable Style/MultilineBlockChain
      projection_forms = forms.select { |form| form.type == 'map projection' && form.source.nil? }
      carto_subjects = subjects.select { |subject| subject.type == 'map coordinates' }
      return unless scale_forms.present? || projection_forms.present? || carto_subjects.present?

      xml.subject do
        xml.cartographics do
          scale_forms.each { |scale_form| xml.scale scale_form.value }
          projection_forms.each { |projection_form| xml.projection projection_form.value }
          carto_subjects.each { |carto_subject| xml.coordinates carto_subject.value }
        end
      end
    end

    def write_parallel_cartographic_without_authority(forms, alt_rep_group:) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/AbcSize
      # With all subject/forms without authorities.
      scale_forms = forms.select do |form|
                      form.type == 'map scale'
                    end.flat_map { |form| form.grouped_values.presence || form } # rubocop:disable Style/MultilineBlockChain
      projection_forms = forms.select { |form| form.type == 'map projection' && form.source.nil? }
      return unless scale_forms.present? || projection_forms.present?

      subject_attrs = { altRepGroup: alt_rep_group }
      xml.subject subject_attrs do
        xml.cartographics do
          scale_forms.each { |scale_form| xml.scale scale_form.value }
          projection_forms.each { |projection_form| xml.projection projection_form.value }
        end
      end
    end

    def write_cartographic_with_authority(forms, alt_rep_group: nil)
      # Each for form with authority.
      projection_forms_with_authority = forms.select do |form|
        form.type == 'map projection' && form.source.present?
      end
      projection_forms_with_authority.each do |projection_form|
        xml.subject carto_subject_attributes_for(projection_form, alt_rep_group: alt_rep_group) do
          xml.cartographics do
            xml.projection projection_form.value
          end
        end
      end
    end

    def carto_subject_attributes_for(form, alt_rep_group: nil)
      {
        displayLabel: form.display_label,
        authority: form.source&.code,
        authorityURI: form.source&.uri,
        valueURI: form.uri,
        altRepGroup: alt_rep_group
      }.compact
    end

    def hierarchical_geographic(subject)
      xml.hierarchicalGeographic do
        subject.structured_values.each do |structured_value|
          xml.send(camelize(structured_value.type), structured_value.value)
        end
      end
    end

    def camelize(str)
      str.tr(' ', '_').camelize(:lower)
    end

    def write_person(subject, subject_value, display_values: nil)
      name_attrs = topic_attributes_for(subject, subject_value, 'person').tap do |attrs|
        attrs[:type] = name_type_for(subject.type || subject_value.type)
      end.compact
      xml.name name_attrs do
        write_name_part(subject_value)
        write_display_form(display_values)
        write_roles(subject_value.notes)
        write_identifier(subject.identifiers)
        write_other_notes(subject.notes, 'description')
        write_other_notes(subject.notes, 'affiliation')
      end
    end

    def write_structured_person(subject, subject_value, type: nil, display_values: nil)
      type ||= subject_value.type
      name_attrs = topic_attributes_for(subject, subject_value, type).tap do |attrs|
        attrs[:type] = name_type_for(type)
      end.compact
      xml.name name_attrs do
        write_name_parts(subject_value)
        write_display_form(display_values)
        write_roles(subject.notes)
        write_other_notes(subject.notes, 'description')
        write_other_notes(subject_value.notes, 'affiliation')
      end
      write_genres(subject_value)
    end

    def write_display_form(display_values)
      Array(display_values).each do |display_value|
        xml.displayForm display_value.value
      end
    end

    def write_roles(notes)
      notes.filter do |note|
        note.type == 'role'
      end.each { |role| RoleWriter.write(xml: xml, role: role.cocina) } # rubocop:disable Style/MultilineBlockChain
    end

    def write_identifier(identifiers)
      identifiers.each do |identifier|
        xml.nameIdentifier identifier.value, type: identifier.source&.code
      end
    end

    def write_other_notes(notes, type)
      notes.filter { |note| note.type == type }.each { |note| xml.public_send(type, note.value) }
    end

    def write_name_parts(descriptive_value)
      descriptive_value.structured_values
                       .reject { |value| value.type == 'genre' }
                       .each { |value| write_name_part(value) }
    end

    def write_genres(descriptive_value)
      descriptive_value.structured_values
                       .select { |value| value.type == 'genre' }
                       .each { |genre| xml.genre genre.value }
    end

    def write_name_part(name_part)
      return unless name_part.value

      attributes = {}.tap do |attrs|
        attrs[:type] = NameWriter::NAME_PART[name_part.type]
      end.compact
      xml.namePart name_part.value, attributes
      write_other_notes(name_part.notes, 'affiliation')
    end

    def name_type_for(type)
      NameWriter::NAME_TYPE[type]
    end

    def edition(version)
      version.split.first.gsub(DEORDINAL_REGEX, '')
    end

    # CocinaDisplay identifies which parallel values have the "display" role. The values are returned as
    # plain DescriptiveValues because SubjectValue#type is inherited from the main value, whereas MODS
    # needs each value's own type.
    # @return [Array(Array<CocinaDisplay::DescriptiveValue>, Array<CocinaDisplay::DescriptiveValue>)]
    #   the display values and the other parallel values
    def partition_display_values(subject)
      CocinaDisplay::Subjects::Subject.new(subject.cocina).parallel_values
                                      .partition(&:display?)
                                      .map { |values| values.map { |value| CocinaDisplay::DescriptiveValue.new(value.cocina) } }
    end

    def write_parallel_structured_person(value)
      display_values, parallel_subject_values = partition_display_values(value)

      # there will not be more than one parallelValue within a structuredValue
      parallel_subject_value = parallel_subject_values.first
      if parallel_subject_value.structured?
        write_structured_person(value, parallel_subject_value, type: value.type,
                                                               display_values: display_values)
      else
        write_person(value, parallel_subject_value, display_values: display_values)
      end
    end
  end
end
