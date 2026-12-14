# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PublicModsService do
  subject(:doc) { described_class.generate(purl_version) }

  let(:purl_version) do
    PurlVersion.new(id: 'bc123df4567', version_id: 1,
                    resource_retriever: instance_double(VersionedResourceRetriever, cocina_body: cocina.to_json))
  end
  let(:cocina) do
    {
      type: 'https://cocina.sul.stanford.edu/models/book',
      externalIdentifier: 'druid:bc123df4567',
      access:,
      description:,
      identification:,
      structural: { isMemberOf: containing_purl_collections.map { |purl, _| "druid:#{purl.druid}" } }
    }
  end
  let(:access) { {} }
  let(:identification) { { sourceId: 'sul:123' } }
  let(:description) do
    { title: [{ value: 'stuff' }], purl: 'https://purl.stanford.edu/bc123df4567' }
  end
  let(:containing_purl_collections) { [] }

  before do
    allow(purl_version).to receive(:containing_purl_collections).and_return(containing_purl_collections)
  end

  it 'generates MODS from the cocina description' do
    expect(doc.encoding).to eq 'UTF-8'
    expect(doc.at_xpath('/xmlns:mods/xmlns:titleInfo/xmlns:title').text).to eq 'stuff'
    expect(doc.at_xpath('/xmlns:mods/xmlns:location/xmlns:url').text).to eq 'https://purl.stanford.edu/bc123df4567'
  end

  context 'when it is a member of a collection' do
    let(:containing_purl_collections) do
      collection_version = instance_double(PurlVersion,
                                           display_title: 'The complete works of Henry George',
                                           cocina_display: CocinaDisplay::CocinaRecord.new(
                                             'description' => { 'purl' => 'https://purl.stanford.edu/zb871zd0767' }
                                           ))
      [[Purl.new(id: 'zb871zd0767'), collection_version]]
    end
    let(:description) do
      { title: [{ value: 'Slides, IA, Geodesic Domes [1 of 2]' }],
        purl: 'https://purl.stanford.edu/bc123df4567',
        relatedResource: [{ title: [{ value: 'Buckminster Fuller papers, 1920-1983' }],
                            form: [{ value: 'collection', source: { value: 'MODS resource types' } }], type: 'part of' }] }
    end

    it 'replaces the collection relatedItems from the description with the containing collections' do
      expect(doc.at_xpath('//xmlns:relatedItem')).to be_equivalent_to Nokogiri::XML(<<~XML).root
        <relatedItem xmlns="http://www.loc.gov/mods/v3" type="host">
          <titleInfo>
            <title>The complete works of Henry George</title>
          </titleInfo>
          <location>
            <url>https://purl.stanford.edu/zb871zd0767</url>
          </location>
          <typeOfResource collection="yes"/>
        </relatedItem>
      XML
    end
  end

  context 'when it is not a member of a collection' do
    let(:description) do
      { title: [{ value: 'Slides, IA, Geodesic Domes [1 of 2]' }],
        purl: 'https://purl.stanford.edu/bc123df4567',
        relatedResource: [{ title: [{ value: 'Buckminster Fuller papers, 1920-1983' }],
                            form: [{ value: 'collection', source: { value: 'MODS resource types' } }], type: 'part of' }] }
    end

    it 'keeps the collection relatedItem from the description' do
      expect(doc.xpath('//xmlns:relatedItem/xmlns:titleInfo/xmlns:title').map(&:text)).to eq ['Buckminster Fuller papers, 1920-1983']
    end
  end

  context 'when it is a constituent of a virtual object' do
    let(:description) do
      { title: [{ value: 'stuff' }],
        purl: 'https://purl.stanford.edu/bc123df4567',
        relatedResource: [{ title: [{ value: 'Test DRO' }], type: 'part of',
                            purl: 'https://purl.stanford.edu/hj097bm8879', displayLabel: 'Appears in' }] }
    end

    it 'writes the relationship from the public cocina' do
      related_item = doc.at_xpath('//xmlns:relatedItem[@type="host" and @displayLabel="Appears in"]')
      expect(related_item.at_xpath('xmlns:titleInfo/xmlns:title').text).to eq 'Test DRO'
      expect(related_item.at_xpath('xmlns:location/xmlns:url').text).to eq 'https://purl.stanford.edu/hj097bm8879'
    end
  end

  context 'with access conditions' do
    let(:access) do
      {
        copyright: 'Property rights reside with the repository. Copyright © Stanford University. All Rights Reserved.',
        useAndReproductionStatement: 'Image from the Glen McLaughlin Map Collection yada ...',
        license: 'https://creativecommons.org/licenses/by-nc/3.0/legalcode'
      }
    end
    let(:description) do
      { title: [{ value: 'stuff' }],
        purl: 'https://purl.stanford.edu/bc123df4567',
        access: { note: [{ value: 'Available to Stanford researchers only.', type: 'access restriction' }] } }
    end

    it 'replaces the accessConditions from the description with those from the cocina access' do
      expect(doc.xpath('//xmlns:accessCondition')).to be_equivalent_to Nokogiri::XML(<<~XML).root.element_children
        <mods xmlns="http://www.loc.gov/mods/v3" xmlns:xlink="http://www.w3.org/1999/xlink">
          <accessCondition type="useAndReproduction">Image from the Glen McLaughlin Map Collection yada ...</accessCondition>
          <accessCondition type="copyright">Property rights reside with the repository. Copyright © Stanford University. All Rights Reserved.</accessCondition>
          <accessCondition type="license" xlink:href="https://creativecommons.org/licenses/by-nc/3.0/legalcode">This work is licensed under a Creative Commons Attribution Non Commercial 3.0 Unported license (CC BY-NC).</accessCondition>
        </mods>
      XML
    end
  end

  context 'with a DOI in the identification' do
    let(:identification) { { doi: '10.80343/bc123df4567', sourceId: 'sul:123' } }

    context 'when the description has the DOI identifier' do
      let(:description) do
        { title: [{ value: 'Best Thesis Ever' }],
          purl: 'https://purl.stanford.edu/bc123df4567',
          identifier: [{ value: '10.80343/bc123df4567', type: 'DOI', source: { code: 'doi' } }] }
      end

      it 'labels the identifier and makes it a URL' do
        expect(doc.xpath('//xmlns:identifier[@type="doi"]').to_xml).to eq(
          '<identifier type="doi" displayLabel="DOI">https://doi.org/10.80343/bc123df4567</identifier>'
        )
      end
    end

    context 'when the description does not have the DOI identifier' do
      it 'adds the identifier' do
        expect(doc.xpath('//xmlns:identifier[@type="doi"]').to_xml).to eq(
          '<identifier type="doi" displayLabel="DOI">https://doi.org/10.80343/bc123df4567</identifier>'
        )
      end
    end
  end

  context 'with digital serials data' do
    let(:identification) do
      { catalogLinks: [{ catalog: 'folio', catalogRecordId: 'a1234', partLabel: 'May 2025', sortKey: '2025.05', refresh: true }],
        sourceId: 'sul:123' }
    end
    let(:description) do
      { title: [{ structuredValue: [{ value: 'stuff', type: 'main title' }] }], purl: 'https://purl.stanford.edu/bc123df4567' }
    end

    it 'adds the part label to titleInfo' do
      expect(doc.at_xpath('//xmlns:titleInfo/xmlns:title').text).to eq 'stuff'
      expect(doc.at_xpath('//xmlns:titleInfo/xmlns:partNumber').text).to eq 'May 2025'
    end
  end
end
