#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative "sales_reports_fetcher"
require_relative "downloads_uploader"

class Tasks
  def update_daily_downloads
    # reports get generated daily for yesterdays downloads,
    # -2 days ensures the report is present
    date = Date.today - 2
    formatted_date = date.strftime('%Y-%m-%d')

    uploader = DownloadsUploader.new(env_params: daily_downloads_gcp_env_params)

    puts "Uploading to BigQuery..."

    uploader.upload_daily_downloads(
      count: fetch_iOS_downloads_count(formatted_date),
      date: formatted_date,
      platform: "iOS"
    )
  end

  private

  def fetch_iOS_downloads_count(formatted_date)
    salesReports = SalesReportsFetcher.new(
      frequency: "DAILY",
      date: formatted_date,
      subtype: "SUMMARY",
      type: "SALES",
      env_params: daily_downloads_asc_env_params
    )

    puts "Fetching sales reports..."
    rows = salesReports.fetch

    # Product Type Identifier 1 == first time downloads
    govuk_download_rows = rows.select do |row|
      row["Apple Identifier"] == daily_downloads_asc_env_params[:app_id] &&
        row["Product Type Identifier"] == "1"
    end

    # dimensions returned for each platform (e.g iPhone + iPad)
    cross_platform_downloads = govuk_download_rows.sum { |r| r['Units'].to_i }
    cross_platform_downloads
  end

  def daily_downloads_asc_env_params
    {
      app_id: ENV.fetch('ASC_APP_ID'),
      vendor_number: ENV.fetch('ASC_VENDOR_NUMBER'),
      issuer_id: ENV.fetch('ASC_REPORTS_ISSUER_ID'),
      key_id: ENV.fetch('ASC_REPORTS_KEY_ID'),
      key: ENV.fetch('ASC_REPORTS_KEY')
    }
  end

  def daily_downloads_gcp_env_params
    {
      gcp_key: ENV.fetch("GCP_DOWNLOADS_KEY")
    }
  end
end
