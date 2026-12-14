# frozen_string_literal: true

# Generates the public MODS for a PurlVersion from its cocina.
# Adds the collections the object is a member of, the access conditions, and the DOI.
class PublicModsService
  MODS_NS = 'http://www.loc.gov/mods/v3'

  # @param [PurlVersion] purl_version
  # @return [Nokogiri::XML::Document]
  def self.generate(purl_version)
    new(purl_version).generate
  end

  def initialize(purl_version)
    @purl_version = purl_version
  end

  def generate
    add_collection_references
    add_access_conditions
    add_doi
    doc.xpath('//comment()').remove

    Nokogiri::XML(doc.to_xml, &:noblanks).tap { |new_doc| new_doc.encoding = 'UTF-8' }
  end

  private

  attr_reader :purl_version

  delegate :cocina, :cocina_display, to: :purl_version

  def doc
    @doc ||= ToMods::Description.transform(cocina['description'], cocina['externalIdentifier'],
                                           identification: cocina['identification'])
  end

  # Replaces any collection relatedItems in the description with the collections the object is a member of
  def add_collection_references
    return if purl_version.containing_collections.empty?

    doc.xpath('/mods:mods/mods:relatedItem[@type="host"][mods:typeOfResource[@collection="yes"]]', 'mods' => MODS_NS).remove

    purl_version.containing_purl_collections.map(&:last).each do |collection_version|
      doc.root << collection_related_item(collection_version)
    end
  end

  def collection_related_item(collection_version)
    doc.create_element('relatedItem', type: 'host', xmlns: MODS_NS) do |related_item|
      related_item << doc.create_element('titleInfo', xmlns: MODS_NS) do |title_info|
        title_info << doc.create_element('title', collection_version.display_title, xmlns: MODS_NS)
      end
      related_item << doc.create_element('location', xmlns: MODS_NS) do |location|
        location << doc.create_element('url', collection_version.cocina_display.purl_url, xmlns: MODS_NS)
      end
      related_item << doc.create_element('typeOfResource', collection: 'yes', xmlns: MODS_NS)
    end
  end

  # Replaces any accessConditions in the description with those derived from the cocina access.
  # These are consumed by the Searchworks item view via the mods_display gem.
  def add_access_conditions
    doc.xpath('//mods:accessCondition', 'mods' => MODS_NS).remove

    add_access_condition(cocina_display.use_and_reproduction, type: 'useAndReproduction')
    add_access_condition(cocina_display.copyright, type: 'copyright')
    add_access_condition(cocina_display.license_description, type: 'license', 'xlink:href' => cocina_display.license)
  end

  def add_access_condition(text, **attributes)
    return if text.blank?

    doc.root << doc.create_element('accessCondition', text, **attributes, xmlns: MODS_NS)
  end

  # Export DOI into the public MODS to allow it to be displayed
  def add_doi
    doi = cocina.dig('identification', 'doi')
    return unless doi

    doi_node = doc.at_xpath('/mods:mods/mods:identifier[@type="doi"]', 'mods' => MODS_NS)
    if doi_node
      doi_node['displayLabel'] = 'DOI'
      doi_node.content = "https://doi.org/#{doi_node.content}" unless doi_node.content.start_with?('https')
    else
      doc.root << doc.create_element('identifier', "https://doi.org/#{doi}", type: 'doi', displayLabel: 'DOI', xmlns: MODS_NS)
    end
  end
end
