# spec/downloads_uploader_spec.rb
# spec/downloads_uploader_spec.rb
# frozen_string_literal: true

require "google/cloud/bigquery"
require_relative "../lib/downloads_uploader"

RSpec.describe DownloadsUploader do
  subject(:uploader) do
    described_class.new(
      env_params: { gcp_key: { "key" => "value" }.to_json }
    )
  end

  let(:bigquery_client) { double("BigqueryClient") }
  let(:dataset)         { double("BigqueryDataset") }
  let(:table)           { double("BigqueryTable") }
  let(:insert_result)   { double("InsertResult") }

  let(:count) { 1000 }
  let(:date)  { "2026-06-02" }
  let(:platform) { "iOS" }
  let(:rows) {
    [
      {
        date: date,
        count: count,
        platform: platform
      }
    ]
  }
  let(:insert_ids) { ["downloads-iOS-2026-06-02"] }

  before do
    allow(Google::Cloud::Bigquery).to receive(:new)
      .and_return(bigquery_client)

    allow(bigquery_client).to receive(:dataset)
      .with("app_downloads")
      .and_return(dataset)

    allow(dataset).to receive(:table)
      .with("daily_downloads")
      .and_return(table)

    allow(table).to receive(:insert)
      .and_return(insert_result)
  end

  describe "#upload_daily_downloads" do
    it "inserts a row into BigQuery with the correct data" do
      allow(insert_result).to receive(:success?).and_return(true)
      allow(uploader).to receive(:puts)

      expect(table).to receive(:insert).with(
        [
          {
            date: date,
            count: count,
            platform: platform
          }
        ],
        insert_ids: insert_ids
      ).and_return(insert_result)

      uploader.upload_daily_downloads(download_rows: rows, insert_ids: insert_ids)
    end

    context "when insert succeeds" do
      it "prints a success message" do
        allow(insert_result).to receive(:success?).and_return(true)

        expect(uploader).to receive(:puts).with("Inserted downloads")

        uploader.upload_daily_downloads(download_rows: rows, insert_ids: insert_ids)
      end
    end

    context "when insert fails" do
      let(:error_row) { double("ErrorRow", errors: [{ reason: "invalid", message: "bad data" }]) }

      it "prints warnings for each insert error" do
        allow(insert_result).to receive(:success?).and_return(false)
        allow(insert_result).to receive(:insert_errors).and_return([error_row])

        expect(uploader).to receive(:warn).with("Insert error for #{error_row}")

        uploader.upload_daily_downloads(download_rows: rows, insert_ids: insert_ids)
      end
    end
  end
end
