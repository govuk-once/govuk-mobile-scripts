#!/usr/bin/env ruby
# frozen_string_literal: true

require "net/http"
require "uri"
require "retriable"

module RetryingHttpClient
  TRANSIENT_ERRORS = [
    Net::OpenTimeout,
    Net::ReadTimeout,
    Errno::ECONNRESET,
    Errno::ETIMEDOUT,
    IOError,
  ]

  RETRY_STATUSES = [429, 500, 502, 503, 504].freeze

  def get(uri_str, headers: {})
    uri = URI(uri_str)

    Retriable.retriable(
      tries: 5,
      base_interval: 0.5,
      multiplier: 2.0,
      rand_factor: 0.5,
      on: TRANSIENT_ERRORS + [RuntimeError]
    ) do
      Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https") do |http|
        req = Net::HTTP::Get.new(uri, headers)
        req['Authorization'] = "Bearer #{headers[:token]}"
        res = http.request(req)

        if RETRY_STATUSES.include?(res.code.to_i)
          raise "RetryableStatus: #{res.code}"
        end

        res
      end
    end
  end
end

