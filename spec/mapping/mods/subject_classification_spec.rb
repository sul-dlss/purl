# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'MODS subject classification <--> cocina mappings' do # rubocop:disable RSpec/DescribeClass
  describe 'Classification with authority' do
    it_behaves_like 'MODS cocina mapping' do
      let(:mods) do
        <<~XML
          <classification authority="lcc">G9801.S12 2015 .Z3</classification>
        XML
      end

      let(:cocina) do
        {
          subject: [
            {
              type: 'classification',
              value: 'G9801.S12 2015 .Z3',
              source: {
                code: 'lcc'
              }
            }
          ]
        }
      end
    end
  end

  describe 'Classification without authority' do
    it_behaves_like 'MODS cocina mapping' do
      let(:mods) do
        <<~XML
          <classification>G9801.S12 2015 .Z3</classification>
        XML
      end

      let(:cocina) do
        {
          subject: [
            {
              type: 'classification',
              value: 'G9801.S12 2015 .Z3'
            }
          ]
        }
      end
    end
  end

  describe 'Classification with edition' do
    it_behaves_like 'MODS cocina mapping' do
      let(:mods) do
        <<~XML
          <classification authority="ddc" edition="11">683</classification>
        XML
      end

      let(:cocina) do
        {
          subject: [
            {
              type: 'classification',
              value: '683',
              source: {
                code: 'ddc',
                version: '11'
              }
            }
          ]
        }
      end
    end
  end

  describe 'Classification with blank edition' do
    it_behaves_like 'MODS cocina mapping' do
      let(:mods) do
        <<~XML
          <classification authority="ddc" edition="">949.6</classification>
        XML
      end

      let(:roundtrip_mods) do
        <<~XML
          <classification authority="ddc">949.6</classification>
        XML
      end

      let(:cocina) do
        {
          subject: [
            {
              type: 'classification',
              value: '949.6',
              source: {
                code: 'ddc'
              }
            }
          ]
        }
      end
    end
  end

  describe 'Classification with display label' do
    it_behaves_like 'MODS cocina mapping' do
      let(:mods) do
        <<~XML
          <classification authority="lcc" displayLabel="Library of Congress classification">ML410.B3</classification>
        XML
      end

      let(:cocina) do
        {
          subject: [
            {
              type: 'classification',
              value: 'ML410.B3',
              displayLabel: 'Library of Congress classification',
              source: {
                code: 'lcc'
              }
            }
          ]
        }
      end
    end
  end

  describe 'Multiple classifications' do
    it_behaves_like 'MODS cocina mapping' do
      let(:mods) do
        <<~XML
          <classification authority="ddc" edition="11">683</classification>
          <classification authority="ddc" edition="12">684</classification>
        XML
      end

      let(:cocina) do
        {
          subject: [
            {
              type: 'classification',
              value: '683',
              source: {
                code: 'ddc',
                version: '11'
              }
            },
            {
              type: 'classification',
              value: '684',
              source: {
                code: 'ddc',
                version: '12'
              }
            }
          ]
        }
      end
    end
  end

  describe 'Multiple classifications, one primary' do
    it_behaves_like 'MODS cocina mapping' do
      let(:mods) do
        <<~XML
          <classification usage="primary" authority="ddc" edition="11">683</classification>
          <classification authority="ddc" edition="12">684</classification>
        XML
      end

      let(:cocina) do
        {
          subject: [
            {
              type: 'classification',
              value: '683',
              status: 'primary',
              source: {
                code: 'ddc',
                version: '11'
              }
            },
            {
              type: 'classification',
              value: '684',
              source: {
                code: 'ddc',
                version: '12'
              }
            }
          ]
        }
      end
    end
  end
end
