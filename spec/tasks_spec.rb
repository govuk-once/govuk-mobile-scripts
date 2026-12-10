# spec/tasks_spec.rb
# frozen_string_literal: true

require "date"
require "climate_control"
require_relative "../lib/sales_reports_fetcher"
require_relative "../lib/big_query_downloads_service"
require_relative "../lib/google_play_reports_fetcher"
require_relative "../lib/tasks"
require_relative "../lib/qualtrics_big_query_writer"
require_relative "../lib/qualtrics_exporter"

RSpec.describe Tasks do

  subject(:tasks) { described_class.new }

  let(:start_date) { Date.today - 2 }
  let(:end_date) { Date.today }
  let(:env_vars) do
    {
      "ASC_APP_ID"                => "123456789",
      "ASC_VENDOR_NUMBER"         => "VEND123",
      "ASC_REPORTS_ISSUER_ID"     => "issuer-id",
      "ASC_REPORTS_KEY_ID"        => "key-id",
      "ASC_REPORTS_KEY"           => "asc-fake-key",
      "BIG_QUERY_GCP_KEY"         => "gcp-fake-key",
      "GOOGLE_PLAY_BUCKET_NAME"   => "pubsite_prod_rev_12345678",
      "GOOGLE_PLAY_STATS_GCP_KEY" => "gcp-play-fake-key",
      "QUALTRICS_API_TOKEN"       => "qualtrics-fake-token",
      "QUALTRICS_DATACENTER"      => "qualtrics-fake-datacenter",
      "QUALTRICS_ORGANISATION"    => "qualtrics-fake-organisation",
      "BIG_QUERY_GCP_PROJECT"     => "gcp-fake-project",
      "BIG_QUERY_GCP_DATASET"     => "gcp-fake-dataset"
    }
  end

  let(:sales_fetcher_double) { instance_double(SalesReportsFetcher) }
  let(:gp_fetcher_double) { instance_double(GooglePlayReportsFetcher) }
  let(:downloads_service_double) { instance_double(BigQueryDownloadsService) }
  let(:existing_downloads) do
    [
      ["iOS", (start_date).iso8601],
      ["Android", (start_date).iso8601]
    ]
  end
  let(:sales_fetcher_double) { instance_double(SalesReportsFetcher) }
  let(:qualtrics_big_query_writer) { instance_double(QualtricsBigQueryWriter) }
  let(:qualtrics_exporter) { instance_double(QualtricsExporter) }

  before do
    allow(SalesReportsFetcher).to receive(:new)
      .and_return(sales_fetcher_double)
    allow(GooglePlayReportsFetcher).to receive(:new)
      .and_return(gp_fetcher_double)
    allow(sales_fetcher_double).to receive(:downloads_platform)
      .and_return("iOS")
    allow(gp_fetcher_double).to receive(:downloads_platform)
      .and_return("Android")
    allow(BigQueryDownloadsService).to receive(:new)
      .and_return(downloads_service_double)
    allow(QualtricsBigQueryWriter).to receive(:new)
      .and_return(qualtrics_big_query_writer)
    allow(QualtricsExporter).to receive(:new)
      .and_return(qualtrics_exporter)

    allow(tasks).to receive(:puts)
    allow(tasks).to receive(:warn)
  end

  describe "#update_daily_downloads" do
    context "when there are existing rows" do
      before do
        allow(downloads_service_double).to receive(:upload_daily_downloads)
        allow(downloads_service_double).to receive(:existing_downloads)
          .and_return(existing_downloads)
        allow(sales_fetcher_double).to receive(:fetch_downloads_count)
          .with(date: (start_date + 1).iso8601)
          .and_return(211)
        allow(sales_fetcher_double).to receive(:fetch_downloads_count)
          .with(date: end_date.iso8601)
          .and_return(300)
        allow(gp_fetcher_double).to receive(:fetch_downloads_count)
          .with(date: (start_date + 1).iso8601)
          .and_return(249)
        allow(gp_fetcher_double).to receive(:fetch_downloads_count)
          .with(date: end_date.iso8601)
          .and_return(130)
      end

      it "uploads new downloads and skips existing" do
        ClimateControl.modify(env_vars) do
          tasks.update_daily_downloads(
            start_date: start_date,
            end_date: end_date
          )
        end

        expect(downloads_service_double).to have_received(:upload_daily_downloads).exactly(4).times
        expect(downloads_service_double).to have_received(:upload_daily_downloads).once.with(
          [
            {
              count: 211,
              date:  (start_date + 1).iso8601,
              platform: "iOS"
            }
          ]
        )
        expect(downloads_service_double).to have_received(:upload_daily_downloads).once.with(
          [
            {
              count: 300,
              date:  end_date.iso8601,
              platform: "iOS"
            }
          ]
        )
        expect(downloads_service_double).to have_received(:upload_daily_downloads).once.with(
          [
            {
              count: 249,
              date:  (start_date + 1).iso8601,
              platform: "Android"
            }
          ]
        )
        expect(downloads_service_double).to have_received(:upload_daily_downloads).once.with(
          [
            {
              count: 130,
              date:  end_date.iso8601,
              platform: "Android"
            }
          ]
        )
      end
    end

    context "when there are errors" do
      before do
        allow(downloads_service_double).to receive(:upload_daily_downloads)
        allow(downloads_service_double).to receive(:existing_downloads)
          .and_return(existing_downloads)
        allow(sales_fetcher_double).to receive(:fetch_downloads_count)
          .with(date: (start_date + 1).iso8601)
          .and_return(211)
        allow(sales_fetcher_double).to receive(:fetch_downloads_count)
          .with(date: end_date.iso8601)
          .and_raise(ClientErrors::MissingReportError)
        allow(gp_fetcher_double).to receive(:fetch_downloads_count)
          .with(date: (start_date + 1).iso8601)
          .and_return(249)
        allow(gp_fetcher_double).to receive(:fetch_downloads_count)
          .with(date: end_date.iso8601)
          .and_raise(ClientErrors::MissingReportError)
      end

      it "uploads new downloads and skips existing" do
        ClimateControl.modify(env_vars) do
          tasks.update_daily_downloads(
            start_date: start_date,
            end_date: end_date
          )
        end

        expect(downloads_service_double).to have_received(:upload_daily_downloads).exactly(2).times
        expect(downloads_service_double).to have_received(:upload_daily_downloads).once.with(
          [
            {
              count: 211,
              date:  (start_date + 1).iso8601,
              platform: "iOS"
            }
          ]
        )
        expect(downloads_service_double).to have_received(:upload_daily_downloads).once.with(
          [
            {
              count: 249,
              date:  (start_date + 1).iso8601,
              platform: "Android"
            }
          ]
        )
      end
    end

    context "when there are errors" do
      before do
        allow(downloads_service_double).to receive(:upload_daily_downloads)
        allow(downloads_service_double).to receive(:existing_downloads)
          .and_return([])
        allow(sales_fetcher_double).to receive(:fetch_downloads_count)
          .with(date: (start_date).iso8601)
          .and_raise(ClientErrors::MissingReportError)
        allow(sales_fetcher_double).to receive(:fetch_downloads_count)
          .with(date: (start_date + 1).iso8601)
          .and_return(211)
        allow(sales_fetcher_double).to receive(:fetch_downloads_count)
          .with(date: end_date.iso8601)
          .and_raise(ClientErrors::MissingReportError)
        allow(gp_fetcher_double).to receive(:fetch_downloads_count)
          .with(date: (start_date).iso8601)
          .and_raise(ClientErrors::MissingReportError)
        allow(gp_fetcher_double).to receive(:fetch_downloads_count)
          .with(date: (start_date + 1).iso8601)
          .and_raise(ClientErrors::MissingReportError)
        allow(gp_fetcher_double).to receive(:fetch_downloads_count)
          .with(date: end_date.iso8601)
          .and_raise(ClientErrors::MissingReportError)
      end

      it "uploads successful downloads and raises errors if over 4" do
        ClimateControl.modify(env_vars) do
          expect { tasks.update_daily_downloads(
            start_date: start_date,
            end_date: end_date
          ) }.to raise_error(/Download sync errors/)
        end

        expect(downloads_service_double).to have_received(:upload_daily_downloads).exactly(1).times
        expect(downloads_service_double).to have_received(:upload_daily_downloads).once.with(
          [
            {
              count: 211,
              date:  (start_date + 1).iso8601,
              platform: "iOS"
            }
          ]
        )
      end
    end
  end

  describe "#qualtrics_export" do
    context "when there are no errors" do
      before do
        allow(qualtrics_big_query_writer).to receive(:write)
        allow(qualtrics_exporter).to receive(:export_all)
      end

      it "exports the survey data" do
        ClimateControl.modify(env_vars) do
          tasks.qualtrics_export()
        end

        expect(qualtrics_exporter).to have_received(:export_all).once
        expect(qualtrics_big_query_writer).to have_received(:write).once
      end
    end

    context "when the exporter raises an error" do
      before do
        allow(qualtrics_big_query_writer).to receive(:write)
        allow(qualtrics_exporter).to receive(:export_all)
          .and_raise(QualtricsExporter::Error, "Response export ES_123 failed")
      end

      it "warns and exits with status 1 without writing to BigQuery" do
        ClimateControl.modify(env_vars) do
          expect { tasks.qualtrics_export }
            .to raise_error(SystemExit) { |error| expect(error.status).to eq(1) }
        end

        expect(tasks).to have_received(:warn)
          .with("Qualtrics export failed: Response export ES_123 failed")
        expect(qualtrics_big_query_writer).not_to have_received(:write)
      end
    end

    context "when the writer cannot be created" do
      before do
        allow(qualtrics_exporter).to receive(:export_all).and_return({})
        allow(QualtricsBigQueryWriter).to receive(:new)
          .and_raise(QualtricsBigQueryWriter::Error, "Dataset gcp-fake-dataset not found")
      end

      it "warns and exits with status 1" do
        ClimateControl.modify(env_vars) do
          expect { tasks.qualtrics_export }
            .to raise_error(SystemExit) { |error| expect(error.status).to eq(1) }
        end

        expect(tasks).to have_received(:warn)
          .with("Qualtrics export failed: Dataset gcp-fake-dataset not found")
      end
    end

    context "when the writer raises an error" do
      before do
        allow(qualtrics_exporter).to receive(:export_all).and_return({})
        allow(qualtrics_big_query_writer).to receive(:write)
          .and_raise(QualtricsBigQueryWriter::Error, "Load into surveys_staging failed")
      end

      it "warns and exits with status 1" do
        ClimateControl.modify(env_vars) do
          expect { tasks.qualtrics_export }
            .to raise_error(SystemExit) { |error| expect(error.status).to eq(1) }
        end

        expect(qualtrics_exporter).to have_received(:export_all).once
        expect(tasks).to have_received(:warn)
          .with("Qualtrics export failed: Load into surveys_staging failed")
      end
    end

    context "when an unexpected error is raised" do
      before do
        allow(qualtrics_big_query_writer).to receive(:write)
        allow(qualtrics_exporter).to receive(:export_all)
          .and_raise(KeyError, "key not found")
      end

      it "lets the error propagate" do
        ClimateControl.modify(env_vars) do
          expect { tasks.qualtrics_export }.to raise_error(KeyError, "key not found")
        end

        expect(tasks).not_to have_received(:warn)
        expect(qualtrics_big_query_writer).not_to have_received(:write)
      end
    end
  end
end
