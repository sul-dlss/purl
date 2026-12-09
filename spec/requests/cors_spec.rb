# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'CORS headers' do
  let(:origin) { { 'Origin' => 'https://example.com' } }

  it 'allows any origin on PURL pages' do
    get '/bb157hs6068', headers: origin
    expect(response.headers['Access-Control-Allow-Origin']).to eq '*'
  end

  it 'allows any origin on IIIF manifest redirects' do
    get '/bc000df0000/iiif/manifest.json', headers: origin
    expect(response.headers['Access-Control-Allow-Origin']).to eq '*'
  end

  it 'responds to preflight requests' do
    options '/bb157hs6068/iiif/manifest',
            headers: origin.merge('Access-Control-Request-Method' => 'GET', 'Access-Control-Request-Headers' => 'Accept')
    expect(response).to be_successful
    expect(response.headers['Access-Control-Allow-Origin']).to eq '*'
    expect(response.headers['Access-Control-Allow-Headers']).to include 'Accept'
    expect(response.headers['Access-Control-Max-Age']).to eq '86400'
  end

  it 'does not allow cross-origin requests to the feedback form' do
    get '/feedback', headers: origin
    expect(response.headers).not_to have_key 'Access-Control-Allow-Origin'
  end
end
