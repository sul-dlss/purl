# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FeedbackFormComponent, type: :component do
  before do
    render_inline(described_class.new(reporting_from: 'https://purl.stanford.edu/bc123df4567', modal:))
  end

  context 'when in the modal dialog' do
    let(:modal) { true }

    it 'renders the form with a button to close the dialog' do
      expect(page).to have_text 'Reporting from https://purl.stanford.edu/bc123df4567'
      expect(page).to have_field 'url', type: :hidden, with: 'https://purl.stanford.edu/bc123df4567'
      expect(page).to have_field 'Name'
      expect(page).to have_field 'Email'
      expect(page).to have_field 'Message'
      expect(page).to have_css '.modal-footer button[commandfor="feedback-dialog"][command="close"]', text: 'Close'
      expect(page).to have_button 'Submit'
    end
  end

  context 'when on its own page' do
    let(:modal) { false }

    it 'renders the form without a close button' do
      expect(page).to have_no_button 'Close'
      expect(page).to have_button 'Submit'
    end
  end
end
