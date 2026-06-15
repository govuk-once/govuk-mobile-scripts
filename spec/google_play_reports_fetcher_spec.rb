# spec/google_play_reports_fetcher_spec.rb
# frozen_string_literal: true

require "json"
require "google/cloud/storage"
require_relative "../lib/google_play_reports_fetcher"

RSpec.describe GooglePlayReportsFetcher do
  let(:env_params) do
    {
      bucket_name: "pubsite_prod_rev_12345678",
      gcp_key:     { "type" => "service_account" }.to_json
    }
  end
  let(:date) { "2026-06-05" }

  subject(:fetcher) { described_class.new(env_params: env_params) }

  let(:storage_double) { instance_double(Google::Cloud::Storage::Project) }
  let(:bucket_double)  { instance_double(Google::Cloud::Storage::Bucket) }
  let(:file_double)    { instance_double(Google::Cloud::Storage::File) }

  before do
    allow(Google::Cloud::Storage).to receive(:new)
      .with(credentials: JSON.parse(env_params[:gcp_key]))
      .and_return(storage_double)
    allow(storage_double).to receive(:bucket)
      .with(env_params[:bucket_name])
      .and_return(bucket_double)
  end

  def utf16_csv(content)
    StringIO.new("\xFF\xFE".b + content.encode("UTF-16LE").b)
  end

  describe "#fetch_downloads_count" do
    context "when the file exists and contains the target date" do
      let(:csv_content) do
        utf16_csv(
          "Date,Daily Device Installs,Other Column\n" \
          "2026-06-04,42,foo\n" \
          "2026-06-05,99,bar\n"
        )
      end

      before do
        allow(bucket_double).to receive(:file)
          .with("stats/installs/installs_uk.gov.govuk_202606_overview.csv")
          .and_return(file_double)
        allow(file_double).to receive(:download).and_return(csv_content)
      end

      it "returns the integer count for the requested date" do
        expect(fetcher.fetch_downloads_count(date: date)).to eq(99)
      end
    end

    context "when the file does not exist in GCS" do
      before do
        allow(bucket_double).to receive(:file).and_return(nil)
      end

      it "warns and exits with status 1" do
        expect(fetcher).to receive(:warn).with("Google Play installs file not found for #{date}")
        expect { fetcher.fetch_downloads_count(date: date) }.to raise_error(SystemExit) do |e|
          expect(e.status).to eq(1)
        end
      end
    end

    context "when the CSV exists but does not contain the target date" do
      let(:csv_content) do
        utf16_csv("Date,Daily Device Installs\n2026-06-03,10\n")
      end

      before do
        allow(bucket_double).to receive(:file).and_return(file_double)
        allow(file_double).to receive(:download).and_return(csv_content)
      end

      it "warns and exits with status 1" do
        expect(fetcher).to receive(:warn).with("No Google Play data found for date #{date}")
        expect { fetcher.fetch_downloads_count(date: date) }.to raise_error(SystemExit) do |e|
          expect(e.status).to eq(1)
        end
      end
    end
  end
end
