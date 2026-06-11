#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "google/cloud/bigquery"

class DownloadsUploader
  attr_accessor :env_params

  def initialize(env_params:)
    @env_params = env_params
  end

  def upload_daily_downloads(count:, date:, platform:)
    dataset = bigquery_client.dataset("app_downloads")
    table   = dataset.table("daily_downloads")

    bq_rows = [{
      insert_id: "downloads-#{platform}-#{date}",
      json: {
        date: date,
        count: count,
        platform: platform
      }
    }]

    result = table.insert(bq_rows)
    if result.success?
      puts "Inserted downloads for #{platform}"
    else
      result.insert_errors.each do |error_row|
        warn "Insert error for #{platform}: #{error_row.errors}"
      end
    end
  end

  private

  def bigquery_client
    @bigquery_client ||= Google::Cloud::Bigquery.new(
      credentials: JSON.parse(env_params[:gcp_key])
    )
  end
end
