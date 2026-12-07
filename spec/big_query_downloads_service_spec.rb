# frozen_string_literal: true

require "google/cloud/bigquery"
require_relative "../lib/big_query_downloads_service"
require_relative "../lib/client_errors.rb"

RSpec.describe BigQueryDownloadsService do
  subject(:sut) do
    described_class.new(
      env_params: { gcp_key: { "key" => "value" }.to_json }
    )
  end

  let(:bigquery_client) { double("BigqueryClient") }
  let(:dataset)         { double("BigqueryDataset") }
  let(:table)           { double("BigqueryTable") }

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

  before do
    allow(Google::Cloud::Bigquery).to receive(:new)
      .and_return(bigquery_client)

    allow(bigquery_client).to receive(:dataset)
      .with("app_downloads")
      .and_return(dataset)

    allow(dataset).to receive(:table)
      .with("daily_downloads")
      .and_return(table)
  end

  describe "#upload_daily_downloads" do
    let(:insert_result)   { double("InsertResult") }

    before do
      allow(table).to receive(:insert)
        .and_return(insert_result)
    end

    it "inserts a row into BigQuery with the correct data" do
      allow(insert_result).to receive(:success?).and_return(true)
      allow(sut).to receive(:puts)

      expect(table).to receive(:insert).with(
        [
          {
            date: date,
            count: count,
            platform: platform
          }
        ]
      ).and_return(insert_result)

      sut.upload_daily_downloads(rows)
    end

    context "when insert succeeds" do
      it "prints a success message" do
        allow(insert_result).to receive(:success?).and_return(true)

        expect(sut).to receive(:puts).with("Inserted downloads")

        sut.upload_daily_downloads(download_rows: rows)
      end
    end

    context "when insert fails" do
      let(:error_row) { double("ErrorRow", errors: [{ reason: "invalid", message: "bad data" }]) }

      it "raises an error" do
        allow(insert_result).to receive(:success?).and_return(false)
        allow(insert_result).to receive(:insert_errors).and_return([error_row])

        expect { sut.upload_daily_downloads(rows) }
          .to raise_error(ClientErrors::BigQueryInsertError)
      end
    end
  end

  describe "#existing_downloads" do
    it "returns existing downloads" do
      start_date = Date.new(2026, 11, 1)
      end_date   = Date.new(2026, 11, 30)

      query_result = double("query result", all: [
        { platform: "iOS", date: Date.new(2026, 11, 24) }
      ])

      allow(bigquery_client).to receive(:query).with(
        a_string_including("SELECT DISTINCT platform, date"),
        params: { start_date: start_date, end_date: end_date },
        types:  { start_date: :DATE, end_date: :DATE }
      ).and_return(query_result)

      expect(sut.existing_downloads(start_date, end_date))
        .to eq([["iOS", "2026-11-24"]])
    end
  end
end
