## spec/sales_reports_fetcher_spec.rb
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
  let(:env_params)  { { vendor_number: "123456", app_id: "987654321" } }
  let(:dummy_token) { "dummy.jwt.token" }

  subject(:fetcher) do
    described_class.new(
      frequency: frequency,
      subtype:   subtype,
      type:      type,
      env_params: env_params
    )
  end

  let(:token_generator_double) { instance_double("TokenGenerator", generate: dummy_token) }

  before do
    allow(TokenGenerator).to receive(:new)
      .with(env_params: env_params)
      .and_return(token_generator_double)
  end

  describe "#fetch_downloads_count" do
    context "when the response is successful with matching rows" do
      let(:tsv_body) do
        <<~TSV
          Provider\tSKU\tUnits\tApple Identifier\tProduct Type Identifier
          MyVendor\tapp.sku\t3\t#{env_params[:app_id]}\t1
          MyVendor\tapp.sku\t2\t#{env_params[:app_id]}\t1
          MyVendor\tother.sku\t10\tsome-other-id\t1
          MyVendor\tapp.sku\t5\t#{env_params[:app_id]}\t7
        TSV
      end

      let(:response) do
        instance_double(
          Net::HTTPSuccess,
          body: gzipped(tsv_body)
        )
      end

      it "sets correct query params on the sales reports URL and uses the token header" do
        captured_uri     = nil
        captured_headers = nil

        allow(fetcher).to receive(:get).and_wrap_original do |m, uri, headers|
          captured_uri     = uri
          captured_headers = headers
          response
        end

        fetcher.fetch_downloads_count(date: date)

        expect(TokenGenerator).to have_received(:new).with(env_params: env_params)
        expect(token_generator_double).to have_received(:generate)

        expect(captured_headers).to eq(headers: { token: dummy_token })

        query = URI.decode_www_form(captured_uri.query).to_h
        expect(query).to include(
          "filter[frequency]"     => frequency,
          "filter[reportDate]"    => date,
          "filter[reportSubType]" => subtype,
          "filter[reportType]"    => type,
          "filter[vendorNumber]"  => env_params[:vendor_number]
        )
      end

      it "returns summed downloads for matching app and product type 1" do
        allow(fetcher).to receive(:get).and_return(response)

        downloads = fetcher.fetch_downloads_count(date: date)

        expect(downloads).to eq(5)
      end
    end

    context "when there are no matching rows" do
      let(:tsv_body) do
        <<~TSV
          Provider\tSKU\tUnits\tApple Identifier\tProduct Type Identifier
          MyVendor\tapp.sku\t3\tsome-other-id\t1
          MyVendor\tapp.sku\t2\t#{env_params[:app_id]}\t7
        TSV
      end

      let(:response) do
        instance_double(
          Net::HTTPSuccess,
          body: gzipped(tsv_body)
        )
      end

      it "returns 0" do
        allow(fetcher).to receive(:get).and_return(response)

        downloads = fetcher.fetch_downloads_count(date: date)

        expect(downloads).to eq(0)
      end
    end
  end

  def gzipped(body)
    io = StringIO.new
    Zlib::GzipWriter.wrap(io) { |gz| gz.write(body) }
    io.string
  end
end
