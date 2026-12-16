# frozen_string_literal: true

# The feedback form, rendered either in the header's modal dialog or as a standalone page
class FeedbackFormComponent < ViewComponent::Base
  # @param [String] reporting_from the URL of the page the feedback is about
  # @param [Boolean] modal whether the form is rendered inside the modal dialog
  def initialize(reporting_from:, modal:)
    @reporting_from = reporting_from
    @modal = modal
    super()
  end

  attr_reader :reporting_from

  def modal?
    @modal
  end
end
