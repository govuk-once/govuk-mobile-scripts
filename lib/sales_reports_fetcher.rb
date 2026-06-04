#!/usr/bin/env ruby
# frozen_string_literal: true
#
require_relative "token_generator"

require 'net/http'
require 'csv'

class SalesReportsFetcher
  attr_accessor :frequency, :date, :subtype, :type, :env_params

  SALES_REPORTS_API = URI('https://api.appstoreconnect.apple.com/v1/salesReports')

  def initialize(frequency:, date:, subtype:, type:, env_params:)
    @frequency = frequency
    @date = date
    @subtype = subtype
    @type = type
    @env_params = env_params
  end

  def fetch
    token = TokenGenerator.new(env_params: env_params).generate
    SALES_REPORTS_API.query = URI.encode_www_form(sales_reports_params)
    uri = SALES_REPORTS_API
    req = Net::HTTP::Get.new(uri)
    req['Authorization'] = "Bearer #{token}"

    https = Net::HTTP.new(uri.host, uri.port)
    https.use_ssl = true
    res = https.request(req)

    unless res.is_a?(Net::HTTPSuccess)
      warn "Request failed: #{res.code} #{res.body}"
      exit 1
    end

    gz_data = res.body
    tsv = Zlib::GzipReader.new(StringIO.new(gz_data)).read

    parse_sales_tsv(tsv)
  end

  private

  def parse_sales_tsv(tsv)
    rows = []
    CSV.new(tsv, col_sep: "\t", headers: true).each do |row|
      rows << row.to_h
    end
    rows
  end

  def sales_reports_params
    {
      'filter[frequency]' => frequency,
      'filter[reportDate]' => date,
      'filter[reportSubType]' => subtype,
      'filter[reportType]' => type,
      'filter[vendorNumber]' => env_params[:vendor_number]
    }
  end
end
