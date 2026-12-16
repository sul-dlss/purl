# frozen_string_literal: true

# Queries metrics from the SDR Metrics API
# https://github.com/sul-dlss/sdr-metrics-api
class MetricsService
  attr_reader :base_url

  def initialize(base_url: Settings.metrics_api_url)
    @base_url = base_url
  end

  def get_metrics(druid)
    get_json("/#{druid}/metrics")
  end

  private

  def get_json(url)
    response = connection.get(url)
    response.body.empty? ? nil : JSON.parse(response.body)
  rescue Faraday::ConnectionFailed, Faraday::TimeoutError => e
    Rails.logger.error("Error querying metrics: #{e}")
    nil
  end

  def connection
    @connection ||= Faraday.new(base_url, request: { open_timeout: 2, timeout: 5 })
  end
end
