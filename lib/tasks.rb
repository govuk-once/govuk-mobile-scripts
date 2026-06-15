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

    puts "Uploading iOS to BigQuery..."

    download_rows = [
      {
        date: ios_date,
        count: fetch_iOS_downloads_count(ios_date),
        platform: "iOS",
      },
      {
        date: android_date,
        count: fetch_android_downloads_count(android_date),
        platform: "Android",
      }
    ]
    insert_ids = ["downloads-iOS-#{ios_date}", "downloads-Android-#{android_date}"]

    uploader.upload_daily_downloads(
      download_rows: download_rows,
      insert_ids: insert_ids
    )
  end

  private

  def fetch_iOS_downloads_count(date)
    salesReports = SalesReportsFetcher.new(
      frequency: "DAILY",
      subtype: "SUMMARY",
      type: "SALES",
      env_params: daily_downloads_asc_env_params
    )

    puts "Fetching sales reports..."
    count = salesReports.fetch_downloads_count(date: date)
    puts "#{count} downloads for iOS on #{date}"
    count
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
    puts "Fetching Google Play reports..."
    count = fetcher.fetch_downloads_count(date: date)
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
