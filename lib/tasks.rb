#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative "sales_reports_fetcher"
require_relative "downloads_uploader"
require_relative "google_play_reports_fetcher"

class Tasks
  def update_daily_downloads(date: nil)
    ios_date     = date || (Date.today - 2).strftime('%Y-%m-%d')
    android_date = date || (Date.today - 5).strftime('%Y-%m-%d')

    uploader = DownloadsUploader.new(env_params: daily_downloads_big_query_env_params)

    puts "Uploading to BigQuery..."

    uploader.upload_daily_downloads(
      count: fetch_iOS_downloads_count(ios_date),
      date: ios_date,
      platform: "iOS"
    )

    uploader.upload_daily_downloads(
      count: fetch_android_downloads_count(android_date),
      date: android_date,
      platform: "Android"
    )
  end

  private

  def fetch_iOS_downloads_count(date)
    salesReports = SalesReportsFetcher.new(
      frequency: "DAILY",
      date: date,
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
    puts "#{cross_platform_downloads} downloads for iOS on #{date}"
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

  def fetch_android_downloads_count(date)
    fetcher = GooglePlayReportsFetcher.new(env_params: daily_downloads_google_play_env_params)
    count = fetcher.fetch(date: date)
    puts "#{count} downloads for Android on #{date}"
    count
  end

  def daily_downloads_big_query_env_params
    {
      gcp_key: ENV.fetch("BIG_QUERY_GCP_KEY")
    }
  end

  def daily_downloads_google_play_env_params
    {
      bucket_name: ENV.fetch("GOOGLE_PLAY_BUCKET_NAME"),
      gcp_key:     ENV.fetch("GOOGLE_PLAY_STATS_GCP_KEY")
    }
  end
end
