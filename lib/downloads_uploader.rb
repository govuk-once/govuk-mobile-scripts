#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "google/cloud/bigquery"

class DownloadsUploader
  attr_accessor :env_params

  def initialize(env_params:)
    @env_params = env_params
  end

  def upload_daily_downloads(download_rows:, insert_ids:)
    dataset = bigquery_client.dataset("app_downloads")
    table   = dataset.table("daily_downloads")

    result = table.insert(download_rows, insert_ids: insert_ids)

    if result.success?
      puts "Inserted downloads"
    else
      result.insert_errors.each do |error_row|
        warn "Insert error for #{error_row}"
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
