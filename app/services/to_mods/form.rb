# frozen_string_literal: true

module ToMods
  # Maps forms from cocina to MODS XML
  class Form # rubocop:disable Metrics/ClassLength
    PHYSICAL_DESCRIPTION_TAG = {
      'carrier' => :form,
      'digital origin' => :digitalOrigin,
      'extent' => :extent,
      'form' => :form,
      'material' => :form,
      'media' => :form,
      'media type' => :internetMediaType,
      'reformatting quality' => :reformattingQuality,
      'technique' => :form
    }.freeze

    # @params [Nokogiri::XML::Builder] xml
    # @params [Array<Hash>] forms
    # @params [IdGenerator] id_generator
    def self.write(xml:, forms:, id_generator:)
      new(xml: xml, forms: forms, id_generator: id_generator).write
    end

    def initialize(xml:, forms:, id_generator:)
      @xml = xml
      @forms = Array(forms).map { |form| CocinaDisplay::DescriptiveValue.new(form) }
      @id_generator = id_generator
    end

    def write
      other_forms = forms.reject do |form|
        physical_description?(form) || manuscript?(form) || collection?(form)
      end
      is_manuscript = forms.any? { |form| manuscript?(form) }
      is_collection = forms.any? { |form| collection?(form) }

      if other_forms.present?
        write_other_forms(other_forms, is_manuscript, is_collection)
      else
        write_attributes_only(is_manuscript, is_collection)
      end

      write_physical_descriptions
    end

    private

    # @return [Array<CocinaDisplay::DescriptiveValue>]
    attr_reader :forms
    attr_reader :xml, :id_generator

    def physical_description?(form, type: nil)
      (form.notes.present? && form.type != 'genre') ||
        PHYSICAL_DESCRIPTION_TAG.key?(type) ||
        PHYSICAL_DESCRIPTION_TAG.key?(form.type) ||
        PHYSICAL_DESCRIPTION_TAG.key?(form.grouped_values.first&.type) ||
        (form.parallel? && physical_description?(form.parallel_values.first))
    end

    def manuscript?(form)
      form.value == 'manuscript' && resource_type(form).mods?
    end

    def collection?(form)
      form.value == 'collection' && resource_type(form).mods?
    end

    # CocinaDisplay's ResourceType knows the MODS and self-deposit resource type vocabularies.
    # It is built directly (rather than via Forms::Form.from_cocina) because the vocabulary
    # determines how a form is mapped, even when the form's type isn't "resource type".
    # @param [CocinaDisplay::DescriptiveValue] form
    def resource_type(form)
      CocinaDisplay::Forms::ResourceType.new(form.cocina)
    end

    def write_other_forms(forms, is_manuscript, is_collection)
      forms.each do |form|
        if form.parallel?
          write_parallel_forms(form, is_manuscript, is_collection)
        else
          write_form(form, is_manuscript, is_collection)
        end
      end
    end

    def write_parallel_forms(form, is_manuscript, is_collection)
      alt_rep_group = id_generator.next_altrepgroup
      form.parallel_values.each do |form_value|
        write_form(form_value, is_manuscript, is_collection, alt_rep_group: alt_rep_group)
      end
    end

    def write_form(form, is_manuscript, is_collection, alt_rep_group: nil)
      if form.structured?
        write_structured(form)
      elsif form.value
        write_basic(form, is_manuscript: is_manuscript, is_collection: is_collection,
                          alt_rep_group: alt_rep_group)
      end
    end

    def write_physical_descriptions
      parallel_physical_descr_forms, other_physical_descr_forms = forms.select { |form| physical_description?(form) }
                                                                       .partition(&:parallel?)
      write_physical_description(other_physical_descr_forms)

      parallel_physical_descr_forms.each do |parallel_physical_descr_form|
        alt_rep_group = id_generator.next_altrepgroup
        write_physical_description(parallel_physical_descr_form.parallel_values,
                                   alt_rep_group: alt_rep_group,
                                   display_label: parallel_physical_descr_form.display_label,
                                   form: parallel_physical_descr_form)
      end
    end

    def write_physical_description(physical_descr_forms, alt_rep_group: nil, display_label: nil, form: nil) # rubocop:disable Metrics/CyclomaticComplexity, Metrics/AbcSize, Metrics/MethodLength, Metrics/PerceivedComplexity
      grouped_forms = []
      # Each of these are its own physicalDescription
      simple_forms = []
      # These all get grouped together to form a single physicalDescription.
      other_forms = []
      other_notes = []
      physical_description_values(physical_descr_forms, form).each do |physical_descr_form|
        if physical_descr_form.grouped?
          grouped_forms << physical_descr_form
        elsif merge_form?(physical_descr_form, display_label) || alt_rep_group
          simple_forms << physical_descr_form
        else
          other_notes << physical_descr_form if physical_descr_form.notes.present?
          other_forms << physical_descr_form if physical_descr_form.value
        end
      end

      if other_forms.present?
        write_basic_physical_description(other_forms, other_notes, alt_rep_group: alt_rep_group, form: form)
      else
        other_notes.each do |other_note|
          write_basic_physical_description([], [other_note], alt_rep_group: alt_rep_group, form: form)
        end
      end
      simple_forms.each do |simple_form|
        write_basic_physical_description([simple_form], [simple_form], alt_rep_group: alt_rep_group,
                                                                       form: form)
      end
      grouped_forms.each do |grouped_form|
        write_grouped_physical_description(grouped_form, alt_rep_group: alt_rep_group, form: form)
      end
    end

    def physical_description_values(physical_descr_forms, form)
      physical_descr_forms.select do |physical_descr_form|
        physical_description?(physical_descr_form, type: form&.type)
      end
    end

    def merge_form?(form, display_label)
      form.value && (form.notes.any? { |note| note.type != 'unit' } || form.display_label || display_label)
    end

    def write_basic_physical_description(forms, note_forms, alt_rep_group: nil, form: nil)
      physical_description_attrs = {
        displayLabel: forms.first&.display_label || form&.display_label,
        altRepGroup: alt_rep_group
      }.compact

      xml.physicalDescription physical_description_attrs do
        write_physical_description_form_values(forms, form: form)
        note_forms.each { |note_form| write_notes(note_form) }
      end
    end

    def write_grouped_physical_description(grouped_form, alt_rep_group: nil, form: nil)
      physical_description_attrs = {
        displayLabel: grouped_form.display_label || form&.display_label,
        altRepGroup: alt_rep_group
      }.compact

      xml.physicalDescription physical_description_attrs do
        write_physical_description_form_values(grouped_form.grouped_values, form: form)
        write_notes(grouped_form)
      end
    end

    def write_physical_description_form_values(form_values, form: nil)
      form_values.each do |form_value|
        form_type = form_value.type || form&.type
        attributes = {
          unit: unit_for(form_value)
        }.tap do |attrs|
          attrs[:type] = form_type if PHYSICAL_DESCRIPTION_TAG.fetch(form_type) == :form && form_type != 'form'
        end.compact

        xml.public_send PHYSICAL_DESCRIPTION_TAG.fetch(form_type), form_value.value,
                        attributes.merge(uri_attrs(form_value)).merge(uri_attrs(form))
      end
    end

    def write_notes(form)
      form.notes.reject { |note| note.type == 'unit' }.each do |note|
        attributes = {
          displayLabel: note.display_label,
          type: note.type
        }.compact
        xml.note note.value, attributes
      end
    end

    def write_basic(form, is_manuscript: false, is_collection: false, alt_rep_group: nil)
      return write_datacite(form) if form.source&.value == 'DataCite resource types'

      attributes = form_attributes(form, alt_rep_group)

      case form.type
      when 'resource type'
        attributes[:manuscript] = 'yes' if is_manuscript
        attributes[:collection] = 'yes' if is_collection
        xml.typeOfResource form.value, attributes
      when 'map scale', 'map projection'
        # do nothing, these end up in subject/cartographics
      else # genre
        xml.genre form.value, attributes.merge({ type: genre_type_for(form) }.compact)
      end
    end

    def write_datacite(form)
      xml.extension displayLabel: 'datacite' do
        xml.resourceType(datacite_resource_type, resourceTypeGeneral: form.value)
      end
    end

    def datacite_resource_type
      self_deposit_types = forms.find do |candidate|
        # Why do we need to verify that the candidate's source is non-nil
        # here? Before this change, our datacite resource-type handling
        # could safely assume that the descriptive form metadata was
        # constrained to the H2/H3 shape. As of August 2025, we're minting
        # DOIs for ETDs which have their own descriptive form metadata
        # (now including datacite resource types), and this assumption no
        # longer holds. One of the ETD form values includes no source.
        resource_type(candidate).stanford_self_deposit?
      end
      return unless self_deposit_types

      parts = self_deposit_types.structured_values.select do |val|
        val.type == 'subtype'
      end.presence || self_deposit_types.structured_values
      parts.map(&:value).join('; ')
    end

    def unit_for(form)
      note_value_of_type(form, 'unit')
    end

    def genre_type_for(form)
      note_value_of_type(form, 'genre type')
    end

    def note_value_of_type(form, type)
      form.notes.find { |note| note.type == type }&.value
    end

    def form_attributes(form, alt_rep_group)
      {
        altRepGroup: alt_rep_group,
        displayLabel: form.display_label,
        usage: form.status,
        lang: form.language&.code,
        script: form.language&.script&.code
      }.merge(uri_attrs(form)).compact
    end

    def write_attributes_only(is_manuscript, is_collection)
      return unless is_manuscript || is_collection

      attributes = {}
      attributes[:manuscript] = 'yes' if is_manuscript
      attributes[:collection] = 'yes' if is_collection
      xml.typeOfResource(nil, attributes)
    end

    def write_structured(form)
      # The only use case we're supporting for structured forms at the
      # moment is for H2. Short-circuit if that's not what we get.
      return unless resource_type(form).stanford_self_deposit?

      form.structured_values.each do |genre|
        xml.genre genre.value, type: "H2 #{genre.type}"
      end
    end

    def uri_attrs(form)
      return {} if form.nil?

      {
        valueURI: form.uri,
        authorityURI: form.source&.uri,
        authority: form.source&.code
      }.compact
    end
  end
end
