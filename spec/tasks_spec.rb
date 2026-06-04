# spec/tasks_spec.rb
# frozen_string_literal: true

require "date"
require "climate_control"
require_relative "../lib/sales_reports_fetcher"
require_relative "../lib/downloads_uploader"
require_relative "../lib/tasks"

RSpec.describe Tasks do

  subject(:tasks) { described_class.new }

  let(:formatted_date) { (Date.today - 2).strftime("%Y-%m-%d") }

  let(:env_vars) do
    {
      "ASC_APP_ID"            => "123456789",
      "ASC_VENDOR_NUMBER"     => "VEND123",
      "ASC_REPORTS_ISSUER_ID" => "issuer-id",
      "ASC_REPORTS_KEY_ID"    => "key-id",
      "ASC_REPORTS_KEY"       => "asc-fake-key",
      "GCP_DOWNLOADS_KEY"     => "gcp-fake-key"

    }
  end

  let(:sales_fetcher_double)   { instance_double(SalesReportsFetcher) }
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
    allow(sales_fetcher_double).to receive(:fetch).and_return(rows)

    allow(DownloadsUploader).to receive(:new)
      .and_return(downloads_uploader_double)
    allow(downloads_uploader_double).to receive(:upload_daily_downloads)

    allow(tasks).to receive(:puts)
  end

  describe "#update_daily_downloads" do
    it "fetches and calls DownloadsUploader with the correct values" do
      ClimateControl.modify(env_vars) do
        tasks.update_daily_downloads(date: formatted_date)
      end

      expect(SalesReportsFetcher).to have_received(:new).with(
        frequency: "DAILY",
        date: formatted_date,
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

      expect(downloads_uploader_double).to have_received(:upload_daily_downloads).with(
        count: 15,
        date:  formatted_date,
        platform: "iOS"
      )
    end
  end
end
