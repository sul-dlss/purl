# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FlashMessageComponent, type: :component do
  before do
    render_inline(described_class.new(flash:))
  end

  context 'with a success message' do
    let(:flash) { ActionDispatch::Flash::FlashHash.new(success: 'Thank you! Your feedback has been sent.') }

    it 'renders a toast' do
      expect(page).to have_css '.toast[role="status"]', text: 'Thank you! Your feedback has been sent.'
      expect(page).to have_no_css '.alert'
    end
  end

  context 'with an error message' do
    let(:flash) { ActionDispatch::Flash::FlashHash.new(error: 'You must pass the reCAPTCHA challenge') }

    it 'renders an alert' do
      expect(page).to have_css '.alert.alert-danger', text: 'You must pass the reCAPTCHA challenge'
      expect(page).to have_no_css '.toast'
    end
  end
end
