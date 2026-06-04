# spec/sales_report_fetcher_spec.rb
# frozen_string_literal: true

require "net/http"
require "zlib"
require "stringio"
require "csv"
require_relative "../lib/sales_reports_fetcher"

RSpec.describe SalesReportsFetcher do
  let(:frequency)   { "DAILY" }
  let(:date)        { "2024-01-01" }
  let(:subtype)     { "SUMMARY" }
  let(:type)        { "SALES" }
  let(:env_params)  { { vendor_number: "123456" } }
  let(:dummy_token) { "dummy.jwt.token" }

  subject(:fetcher) do
    described_class.new(
      frequency: frequency,
      date: date,
      subtype: subtype,
      type: type,
      env_params: env_params
    )
  end

  before do
    http_double = instance_double(Net::HTTP)
    token_generator_double = instance_double("TokenGenerator", generate: dummy_token)
    allow(TokenGenerator).to receive(:new)
      .with(env_params: env_params)
      .and_return(token_generator_double)

    allow(Net::HTTP).to receive(:new)
      .with("api.appstoreconnect.apple.com", 443)
      .and_return(http_double)

    allow(http_double).to receive(:use_ssl=).with(true)
    allow(http_double).to receive(:request).and_return(response)
  end

  describe "#fetch" do
    context "when the response is successful" do
      let(:response) do
        tsv_body = <<~TSV
          Provider\tSKU\tUnits
          MyVendor\tapp.sku\t10
          MyVendor\tanother.sku\t5
        TSV

        io = StringIO.new
        Zlib::GzipWriter.wrap(io) { |gz| gz.write(tsv_body) }
        instance_double(
          Net::HTTPSuccess,
          is_a?: true,
          code: "200",
          body: io.string
        )
      end

      it "sets correct query params on the sales reports URL" do
        captured_uri = nil

        allow(Net::HTTP::Get).to receive(:new).and_wrap_original do |m, uri|
          captured_uri = uri
          m.call(uri)
        end

        fetcher.fetch

        query = URI.decode_www_form(captured_uri.query).to_h
        expect(query).to include(
          "filter[frequency]"    => frequency,
          "filter[reportDate]"   => date,
          "filter[reportSubType]" => subtype,
          "filter[reportType]"   => type,
          "filter[vendorNumber]" => env_params[:vendor_number]
        )
      end

      it "returns parsed rows from gzipped TSV" do
        rows = fetcher.fetch

        expect(rows).to eq(
          [
            { "Provider" => "MyVendor", "SKU" => "app.sku", "Units" => "10" },
            { "Provider" => "MyVendor", "SKU" => "another.sku", "Units" => "5" }
          ]
        )
      end
    end

    context "when the response is not successful" do
      let(:response) do
        instance_double(
          Net::HTTPUnauthorized,
          is_a?: false,
          code: "401",
          body: "Unauthorized"
        )
      end

      it "warns and exits with status 1" do
        expect(fetcher).to receive(:warn).with("Request failed: 401 Unauthorized")

        expect { fetcher.fetch }.to raise_error(SystemExit) do |e|
          expect(e.status).to eq(1)
        end
      end
    end
  end
end
