# frozen_string_literal: true

require 'rails_helper'

RSpec.describe MetricsService do
  subject(:metrics) { described_class.new.get_metrics(druid) }

  let(:druid) { 'bb157hs6068' }
  let(:url) { "https://sdr-metrics-api-prod.stanford.edu/#{druid}/metrics" }

  context 'when the API responds' do
    before do
      stub_request(:get, url).to_return(status: 200, body: '{"unique_views": 1}')
    end

    it 'returns the parsed metrics' do
      expect(metrics).to eq('unique_views' => 1)
    end
  end

  context 'when the connection fails' do
    before do
      stub_request(:get, url).to_raise(Faraday::ConnectionFailed.new('connection refused'))
    end

    it { is_expected.to be_nil }
  end

  context 'when the request times out' do
    before do
      stub_request(:get, url).to_timeout
    end

    it { is_expected.to be_nil }
  end
end
