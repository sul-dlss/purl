# frozen_string_literal: true

# Allow cross-origin requests (e.g. IIIF viewers fetching manifests) to everything except the feedback form.
Rails.application.config.middleware.insert_before 0, Rack::Cors do
  allow do
    origins '*'
    resource '*',
             headers: ['Accept'],
             methods: %i[get options],
             max_age: 1.day.to_i,
             if: proc { |env| !env['PATH_INFO'].start_with?('/feedback') }
  end
end
