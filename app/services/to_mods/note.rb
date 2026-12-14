# frozen_string_literal: true

module ToMods
  # Maps notes from cocina to MODS XML
  #
  # NOTE: CocinaDisplay::Notes::Note is not used. NoteValue#abstract? matches a different set of
  # display labels (e.g. it doesn't treat "Content advice", "Subject" or "Review" as abstracts), and
  # Note#type and NoteValue#type inherit the type of the main parallel value, whereas MODS needs the
  # type of each note as recorded.
  class Note
    # notes with a displayLabel set to any of these values will produce an `abstract` XML node
    DISPLAY_LABEL_TO_ABSTRACT_TYPE = ['Content advice', 'Subject', 'Abstract', 'Review', 'Summary', 'Scope and content',
                                      'Scope and Content', 'Content Advice'].freeze

    # notes with these types will produce an `abstract` XML node
    NOTE_TYPE_TO_ABSTRACT_TYPE = ['summary', 'abstract', 'scope and content'].freeze

    # @params [Nokogiri::XML::Builder] xml
    # @params [Array<Hash>] notes
    # @params [IdGenerator] id_generator
    def self.write(xml:, notes:, id_generator:)
      new(xml: xml, notes: notes, id_generator: id_generator).write
    end

    def initialize(xml:, notes:, id_generator:)
      @xml = xml
      @notes = Array(notes).map { |note| CocinaDisplay::DescriptiveValue.new(note) }
      @id_generator = id_generator
    end

    def write
      notes.each do |note|
        if note.type == 'part'
          PartWriter.write(xml: xml, part_note: note.cocina)
        elsif note.parallel?
          write_parallel(note)
        else
          write_basic(note)
        end
      end
    end

    # @param [String] data
    # @param [Nokogiri::XML::Builder]
    def self.with_cdata(data, builder)
      tokens = data.split(%r{(</?(?:i|cite)>)})
      tokens.map do |token|
        if /\A<.+>\z/.match? token
          builder.cdata(token)
        else
          builder.text(token)
        end
      end
    end

    private

    attr_reader :xml, :notes, :id_generator

    def tag_name(note)
      type = note.type&.downcase
      return :abstract if DISPLAY_LABEL_TO_ABSTRACT_TYPE.include? note.display_label
      return :abstract if NOTE_TYPE_TO_ABSTRACT_TYPE.include? type

      case type
      when 'table of contents'
        :tableOfContents
      when 'target audience'
        :targetAudience
      else
        :note
      end
    end

    def tag(note, tag_name, attributes)
      type = note.type
      attributes[:type] = type if type && type != 'abstract' && %i[tableOfContents targetAudience].exclude?(tag_name)
      value = if note.structured?
                note.structured_values.map(&:value).join(' -- ')
              else
                note.value
              end
      xml.public_send tag_name, attributes do |builder|
        Note.with_cdata(value, builder) if value
      end
    end

    def write_basic(note)
      tag(note, tag_name(note), note_attributes(note))
    end

    # @param [CocinaDisplay::DescriptiveValue] note
    def write_parallel(note)
      alt_rep_group = id_generator.next_altrepgroup
      note.parallel_values.each do |parallel_note|
        attributes = { altRepGroup: alt_rep_group }.merge(note_attributes(parallel_note))

        tag(parallel_note, tag_name(note), attributes)
      end
    end

    def note_attributes(note)
      {
        lang: note.language&.code,
        script: note.language&.script&.code,
        displayLabel: note.display_label,
        authority: note.source&.code,
        'xlink:href' => note.value_at,
        ID: note.identifiers.find { |identifier| identifier.type == 'anchor' }&.value
      }.compact
    end
  end
end
