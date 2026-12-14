# frozen_string_literal: true

module ToMods
  # Maps roles from cocina to MODS XML
  class RoleWriter
    SELF_DEPOSIT_CONTRIBUTOR_TYPES = 'Stanford self-deposit contributor types'

    # @params [Nokogiri::XML::Builder] xml
    # @params [Hash] role a cocina DescriptiveValue
    def self.write(xml:, role:)
      new(xml: xml, role: role).write
    end

    def initialize(xml:, role:)
      @xml = xml
      @role = CocinaDisplay::Contributors::Role.new(role)
    end

    def write # rubocop:disable Metrics/AbcSize
      xml.role do
        attributes = {
          valueURI: role.uri,
          authority: role.source&.code,
          authorityURI: role.source&.uri
        }.compact
        # Role#value is the text as recorded; Role#to_s would fall back to a label decoded from the MARC relator code.
        if role.value
          attributes[:type] = 'text'
          value = role.source&.value == SELF_DEPOSIT_CONTRIBUTOR_TYPES ? role.value.downcase : role.value
          xml.roleTerm value, attributes
        end
        if role.code
          attributes[:type] = 'code'
          xml.roleTerm role.code, attributes
        end
      end
    end

    private

    attr_reader :xml, :role
  end
end
