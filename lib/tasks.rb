#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative "sales_reports_fetcher"
require_relative "big_query_downloads_service"
require_relative "google_play_reports_fetcher"
require_relative "qualtrics_exporter"
require_relative "qualtrics_big_query_writer"

class Tasks
  def update_daily_downloads(start_date:, end_date:)
    bq_downloads_service = BigQueryDownloadsService.new(
      env_params: daily_downloads_big_query_env_params
    )

    existing_downloads = bq_downloads_service.existing_downloads(
      start_date, end_date
    ).to_set


    failures = []

    fetchers.each do |fetcher|
      (start_date..end_date).each do |day|
        iso_date = day.iso8601
        platform = fetcher.downloads_platform

        if existing_downloads.include?([platform, iso_date])
          puts "Existing download count #{platform} #{iso_date}"
          next
        end

        begin
          count = fetcher.fetch_downloads_count(date: iso_date)
          puts "#{count} downloads for #{platform} on #{iso_date}"
          bq_downloads_service.upload_daily_downloads(
            [
              { platform: platform, date: iso_date, count: count }
            ]
          )
          puts "Uploaded #{platform} #{iso_date}: #{count}"
          sleep(2)
        rescue StandardError => e
          failures << "#{platform} #{iso_date}: #{e.class}: #{e.message}"
        end
      end
    end

    if failures.count > 4
      raise "Download sync errors:\n#{failures.join("\n")}"
    elsif failures.count > 0
      warn "Download sync errors:\n#{failures.join("\n")}"
    end
  end

  def qualtrics_export
    begin
      export = QualtricsExporter.new.export_all
      QualtricsBigQueryWriter.new.write(export)
    rescue QualtricsExporter::Error, QualtricsBigQueryWriter::Error => e 
      warn "Qualtrics export failed: #{e.message}"
      exit 1
    end
  end

  private

  def fetchers
    [
      sales_reports_fetcher,
      google_play_reports_fetcher
   ]
  end

  def sales_reports_fetcher
    @sales_reports_fetcher ||= SalesReportsFetcher.new(
      frequency: "DAILY",
      subtype: "SUMMARY",
      type: "SALES",
      env_params: daily_downloads_asc_env_params
    )
  end

  def google_play_reports_fetcher
    @google_play_reports_fetcher ||= GooglePlayReportsFetcher.new(
      env_params: daily_downloads_google_play_env_params
    )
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
