# frozen_string_literal: true

# Renders a success flash as a toast and other flash messages as alerts
class FlashMessageComponent < ViewComponent::Base
  ALERT_CLASSES = { notice: 'alert-info', error: 'alert-danger', alert: 'alert-warning' }.freeze

  def initialize(flash:)
    @flash = flash
    super()
  end

  def render?
    !@flash.empty?
  end

  def success
    @flash[:success]
  end

  def each_alert
    ALERT_CLASSES.each do |level, alert_class|
      yield @flash[level], alert_class if @flash[level]
    end
  end
end
