# frozen_string_literal: true
#
require_relative "token_generator"
require_relative "retrying_http_client"
require_relative "client_errors"

require 'csv'

class SalesReportsFetcher
  include RetryingHttpClient

  attr_accessor :frequency, :subtype, :type, :env_params

  SALES_REPORTS_API = URI('https://api.appstoreconnect.apple.com/v1/salesReports')
  DOWNLOADS_PLATFORM = "iOS"

  def initialize(frequency:, subtype:, type:, env_params:)
    @frequency = frequency
    @subtype = subtype
    @type = type
    @env_params = env_params
  end

  def downloads_platform
    DOWNLOADS_PLATFORM
  end

  def fetch_downloads_count(date:)
    token = TokenGenerator.new(env_params: env_params).generate
    headers = { token: token }
    params = sales_reports_params(date: date)

    SALES_REPORTS_API.query = URI.encode_www_form(params)
    uri = SALES_REPORTS_API

    res = get(uri, headers: headers)

    case res.code.to_i
    when 200
      gz_data = res.body
      tsv = Zlib::GzipReader.new(StringIO.new(gz_data)).read

      parse_sales_tsv(tsv)
    when 404, 500
      # 500 also indicates report is missing
      raise ClientErrors::MissingReportError, "HTTP code: #{res.code}"
    else
      raise ClientErrors::SalesReportsAPIError, "HTTP code: #{res.code}"
    end
  end

  private

  def parse_sales_tsv(tsv)
    rows = []
    CSV.new(tsv, col_sep: "\t", headers: true).each do |row|
      rows << row.to_h
    end

    govuk_download_rows = rows.select do |row|
      row["Apple Identifier"] == env_params[:app_id] &&
        row["Product Type Identifier"] == "1"
    end

    # dimensions returned for each platform (e.g iPhone + iPad)
    cross_platform_downloads = govuk_download_rows.sum { |r| r['Units'].to_i }
    cross_platform_downloads
  end

  def sales_reports_params(date:)
    {
      'filter[frequency]' => frequency,
      'filter[reportDate]' => date,
      'filter[reportSubType]' => subtype,
      'filter[reportType]' => type,
      'filter[vendorNumber]' => env_params[:vendor_number]
    }
  end
end
