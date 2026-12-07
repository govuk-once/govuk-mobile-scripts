# frozen_string_literal: true

require "json"
require "google/cloud/bigquery"

class BigQueryDownloadsService
  attr_reader :env_params, :table

  def initialize(env_params:)
    @env_params = env_params
    @table = bigquery_client
      .dataset("app_downloads")
      .table("daily_downloads")
  end

  def upload_daily_downloads(download_rows)
    result = table.insert(download_rows)

    if result.success?
      puts "Inserted downloads"
    else
      result.insert_errors.each do |error_row|
        raise ClientErrors::BigQueryInsertError, error_row
      end
    end
  end

  def existing_downloads(start_date, end_date)
    sql = <<~SQL
    SELECT DISTINCT platform, date
    FROM `#{table.project_id}.#{table.dataset_id}.#{table.table_id}`
    WHERE date BETWEEN @start_date AND @end_date
      AND count IS NOT NULL
    SQL

    rows = bigquery_client.query(
      sql,
      params: { start_date: start_date, end_date: end_date },
      types:  { start_date: :DATE, end_date: :DATE }
    )

    rows.all.map { |row| [row[:platform], row[:date].iso8601] }
  end

  private

  def bigquery_client
    @bigquery_client ||= Google::Cloud::Bigquery.new(
      credentials: JSON.parse(env_params[:gcp_key])
    )
  end
end
