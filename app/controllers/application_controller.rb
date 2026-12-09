# frozen_string_literal: true

class ApplicationController < ActionController::Base
  protect_from_forgery with: :exception

  rescue_from Purl::DruidNotValid, with: :invalid_druid
  rescue_from PurlVersion::ObjectNotReady, with: :object_not_ready

  private

  def invalid_druid
    render '/errors/invalid', status: :not_found
  end

  def object_not_ready
    render '/errors/unavailable', formats: [:html], status: :not_found
  end
end
