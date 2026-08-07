# spec/tasks_spec.rb
# frozen_string_literal: true

require "date"
require "climate_control"
require_relative "../lib/sales_reports_fetcher"
require_relative "../lib/downloads_uploader"
require_relative "../lib/google_play_reports_fetcher"
require_relative "../lib/tasks"

RSpec.describe Tasks do

  subject(:tasks) { described_class.new }

  let(:ios_default_date)     { (Date.today - 2).strftime("%Y-%m-%d") }
  let(:android_default_date) { (Date.today - 8).strftime("%Y-%m-%d") }
  let(:explicit_date)        { "2026-01-15" }

  let(:env_vars) do
    {
      "ASC_APP_ID"                => "123456789",
      "ASC_VENDOR_NUMBER"         => "VEND123",
      "ASC_REPORTS_ISSUER_ID"     => "issuer-id",
      "ASC_REPORTS_KEY_ID"        => "key-id",
      "ASC_REPORTS_KEY"           => "asc-fake-key",
      "BIG_QUERY_GCP_KEY"         => "gcp-fake-key",
      "GOOGLE_PLAY_BUCKET_NAME"   => "pubsite_prod_rev_12345678",
      "GOOGLE_PLAY_STATS_GCP_KEY" => "gcp-play-fake-key"

    }
  end

  let(:sales_fetcher_double)      { instance_double(SalesReportsFetcher) }
  let(:gp_fetcher_double)         { instance_double(GooglePlayReportsFetcher) }
  let(:downloads_uploader_double) { instance_double(DownloadsUploader) }

  let(:rows) do
    [
      {
        "Apple Identifier"        => "123456789",
        "Product Type Identifier" => "1",
        "Units"                   => "10"
      },
      {
        "Apple Identifier"        => "123456789",
        "Product Type Identifier" => "1",
        "Units"                   => "5"
      }
    ]
  end

  before do
    allow(SalesReportsFetcher).to receive(:new)
      .and_return(sales_fetcher_double)
    allow(sales_fetcher_double).to receive(:fetch_downloads_count).and_return(15)

    allow(GooglePlayReportsFetcher).to receive(:new)
      .and_return(gp_fetcher_double)
    allow(gp_fetcher_double).to receive(:fetch_downloads_count).and_return(77)

    allow(DownloadsUploader).to receive(:new)
      .and_return(downloads_uploader_double)
    allow(downloads_uploader_double).to receive(:upload_daily_downloads)

    allow(tasks).to receive(:puts)
  end

  describe "#update_daily_downloads" do
    context "when no date is supplied" do
      it "uses today-2 for iOS and today-5 for Android" do
        ClimateControl.modify(env_vars) do
          tasks.update_daily_downloads
        end

        expect(downloads_uploader_double).to have_received(:upload_daily_downloads).with(
          download_rows: [
            {
              count: 15,
              date:  ios_default_date,
              platform: "iOS"
            },
            {
              count: 77,
              date:  android_default_date,
              platform: "Android"
            }
          ],
          insert_ids: [
            "downloads-iOS-#{ios_default_date}", "downloads-Android-#{android_default_date}"
          ]
        )
      end
    end

    context "when an explicit date is supplied" do
      it "uses that date for both platforms" do
        ClimateControl.modify(env_vars) do
          tasks.update_daily_downloads(date: explicit_date)
        end

        expect(SalesReportsFetcher).to have_received(:new).with(
          frequency: "DAILY",
          subtype: "SUMMARY",
          type: "SALES",
          env_params: {
            app_id:        env_vars["ASC_APP_ID"],
            vendor_number: env_vars["ASC_VENDOR_NUMBER"],
            issuer_id:     env_vars["ASC_REPORTS_ISSUER_ID"],
            key_id:        env_vars["ASC_REPORTS_KEY_ID"],
            key:           env_vars["ASC_REPORTS_KEY"]
          }
        )

        expect(GooglePlayReportsFetcher).to have_received(:new).with(
          env_params: {
            bucket_name: env_vars["GOOGLE_PLAY_BUCKET_NAME"],
            gcp_key:     env_vars["GOOGLE_PLAY_STATS_GCP_KEY"]
          }
        )

        expect(downloads_uploader_double).to have_received(:upload_daily_downloads).with(
          download_rows: [
            {
              count: 15,
              date:  explicit_date,
              platform: "iOS"
            },
            {
              count: 77,
              date:  explicit_date,
              platform: "Android"
            }
          ],
          insert_ids: [
            "downloads-iOS-#{explicit_date}", "downloads-Android-#{explicit_date}"
          ]
        )
      end
    end
  end
end
