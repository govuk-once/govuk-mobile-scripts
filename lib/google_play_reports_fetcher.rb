#!/usr/bin/env ruby
# frozen_string_literal: true

require_relative "client_errors"

require "json"
require "date"
require "csv"
require "google/cloud/storage"

class GooglePlayReportsFetcher
  attr_accessor :env_params

  DOWNLOADS_PLATFORM = "Android"

  def initialize(env_params:)
    @env_params = env_params
  end

  def downloads_platform
    DOWNLOADS_PLATFORM
  end

  def fetch_downloads_count(date:)
    file = bucket.file(gcs_blob_name(date))
    unless file
      raise ClientErrors::MissingReportError
    end

    io = file.download
    rows = parse_installs_csv(io)

    row = rows.find { |r| r["Date"] == date }
    unless row
      raise ClientErrors::MissingReportError
    end

    row["Daily Device Installs"].to_i
  end

  private

  PACKAGE_NAME = "uk.gov.govuk"

  def gcs_blob_name(date)
    year_month = Date.strptime(date, "%Y-%m-%d").strftime("%Y%m")
    "stats/installs/installs_#{PACKAGE_NAME}_#{year_month}_overview.csv"
  end

  def parse_installs_csv(io)
    raw = io.read.force_encoding("UTF-16LE").encode("UTF-8").delete("﻿")
    rows = []
    CSV.new(raw, headers: true).each { |row| rows << row.to_h }
    rows
  end

  def bucket
    @bucket ||= storage_client.bucket(env_params[:bucket_name])
  end

  def storage_client
    @storage_client ||= Google::Cloud::Storage.new(
      credentials: JSON.parse(env_params[:gcp_key])
    )
  end
end
