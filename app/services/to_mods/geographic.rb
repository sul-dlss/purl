# frozen_string_literal: true

module ToMods
  # Maps geo extension from cocina to MODS
  #
  # NOTE: CocinaDisplay's geospatial support (Geospatial::Coordinates, CocinaRecord#coordinates) parses
  # coordinates into normalized points and envelopes for display and indexing. The MODS geo extension
  # needs the coordinate values exactly as recorded, so they are read from the DescriptiveValues instead.
  class Geographic # rubocop:disable Metrics/ClassLength
    ABOUT_URI_PREFIX = 'http://purl.stanford.edu/'

    # @params [Nokogiri::XML::Builder] xml
    # @params [Array<Hash>] geos
    def self.write(xml:, geos:, druid:)
      new(xml: xml, geos: geos, druid: druid).write
    end

    def initialize(xml:, geos:, druid:)
      @xml = xml
      @geos = geos
      @druid = druid
    end

    def write # rubocop:disable Metrics/AbcSize
      return if geos.blank?

      geos.map do |geo|
        attributes = {}
        attributes[:displayLabel] = 'geo'
        xml.extension attributes do
          xml['rdf'].RDF(format_namespace(geo)) do
            xml['rdf'].Description('rdf:about' => about(druid)) do
              add_format(extract_format(geo))
              add_type(resource_type(geo))
              add_content(geo)
            end
          end
        end
      end
    end

    private

    attr_reader :xml, :geos, :druid

    def format_namespace(geo)
      namespace = {
        'xmlns:gml' => 'http://www.opengis.net/gml/3.2/',
        'xmlns:dc' => 'http://purl.org/dc/elements/1.1/'
      }

      namespace['xmlns:gmd'] = 'http://www.isotc211.org/2005/gmd' if first_subject_type(geo)&.include? 'point coordinates'

      namespace
    end

    # @return [Array<CocinaDisplay::DescriptiveValue>]
    def forms(geo)
      Array(geo['form']).map { |form| CocinaDisplay::DescriptiveValue.new(form) }
    end

    # @return [Array<CocinaDisplay::DescriptiveValue>]
    def subjects(geo)
      Array(geo['subject']).map { |subject| CocinaDisplay::DescriptiveValue.new(subject) }
    end

    # @return [CocinaDisplay::DescriptiveValue, nil]
    def first_subject(geo)
      subjects(geo).first
    end

    def resource_type(geo)
      forms(geo).find { |form| form.type == 'type' || (form.type == 'media type' && form.value == 'Image') }&.value
    end

    def extract_format(geo)
      media_type = forms(geo).find { |form| form.type == 'media type' && form.value != 'Image' }&.value
      data_format = forms(geo).find { |form| form.type == 'data format' }&.value

      return "#{media_type}; format=#{data_format}" if data_format && media_type

      media_type
    end

    def about(druid)
      "#{ABOUT_URI_PREFIX}#{druid.delete_prefix('druid:')}"
    end

    def add_format(data)
      xml['dc'].format data if data
    end

    def add_type(type)
      xml['dc'].type type if type
    end

    def add_content(geo)
      case first_subject_type(geo)
      when 'point coordinates'
        add_centerpoint(geo)
      when 'bounding box coordinates'
        add_bounding_box(geo)
        add_coverage(geo)
      end
    end

    def add_centerpoint(geo)
      parts = first_subject(geo).structured_values
      lat = parts.find { |part| part.type&.include?('latitude') }&.value
      long = parts.find { |part| part.type&.include?('longitude') }&.value
      xml['gmd'].centerPoint do
        xml['gml'].Point do
          xml['gml'].pos "#{lat} #{long}"
        end
      end
    end

    def add_bounding_box(geo)
      srs_name = first_subject(geo).standard&.code
      standard_tag = srs_name ? { 'gml:srsName' => srs_name } : {}
      xml['gml'].boundedBy do
        xml['gml'].Envelope(standard_tag) do
          coords = bounding_box_coordinates_for(geo)
          xml['gml'].lowerCorner "#{coords['west']} #{coords['south']}"
          xml['gml'].upperCorner "#{coords['east']} #{coords['north']}"
        end
      end
    end

    # @return [Hash<String, String>] coordinate values keyed by direction (west, south, east, north)
    def bounding_box_coordinates_for(geo)
      first_subject(geo).structured_values.to_h { |direction| [direction.type, direction.value] }
    end

    def add_coverage(geo)
      subjects(geo).select { |subject| subject.type&.include?('coverage') }.each do |data|
        coverage_attributes = {
          'rdf:resource' => data.uri,
          'dc:language' => data.language&.code,
          'dc:title' => data.value
        }.compact
        xml['dc'].coverage coverage_attributes
      end
    end

    def first_subject_type(geo)
      first_subject(geo)&.type
    end
  end
end
