# frozen_string_literal: true

require 'json'
require 'tempfile'
require 'google/cloud/bigquery'

# Writes the output of QualtricsExporter#export_all to three BigQuery tables,
# inserting new rows and updating existing ones:
#
#   surveys            - survey_id, survey (JSON)
#   survey_definitions - survey_id, definition (JSON)
#   responses          - survey_id, response_id, response (JSON)
#
# Every table has inserted_at and updated_at (TIMESTAMPs). A matched row is
# updated, and its updated_at updated, only when its JSON has changed. Rows that
# no longer come from Qualtrics are left as they are. Tables are created if
# they don't exist. The dataset must already exist.
#
# Each table is upserted by loading the rows into a staging table, running a
# MERGE into the target, then dropping the staging table. Staging tables expire
# after a day in case a run crashes before dropping one.
#
# Configuration (environment variables):
#   BIG_QUERY_GCP_PROJECT - GCP project ID
#   BIG_QUERY_GCP_DATASET - dataset name
#   BIG_QUERY_GCP_KEY     - service account JSON block
#
# Usage:
#   QualtricsBigQueryWriter.new.write(QualtricsExporter.new.export_all)
class QualtricsBigQueryWriter
  class Error < StandardError; end

  STAGING_EXPIRY = 24 * 60 * 60 # seconds, 1 day

  def initialize
    @bigquery = Google::Cloud::Bigquery.new(
      project_id: ENV.fetch('BIG_QUERY_GCP_PROJECT'),
      credentials: JSON.parse(ENV.fetch('BIG_QUERY_GCP_KEY'))
    )
    dataset_id = ENV.fetch('BIG_QUERY_GCP_DATASET')
    @dataset = @bigquery.dataset(dataset_id) or raise Error, "Dataset #{dataset_id} not found"
  end

  # export_hash is the hash returned by QualtricsExporter#export_all:
  #   { "SV_123" => { survey: {...}, definition: {...}, responses: { "responses" => [...] } } }
  def write(export_hash)
    surveys = []
    definitions = []
    responses = []

    return unless export_hash&.any?

    export_hash.each do |survey_id, export|
      surveys << { 'survey_id' => survey_id, 'survey' => export.fetch(:survey) }
      definitions << { 'survey_id' => survey_id, 'definition' => export.fetch(:definition) }
      export.fetch(:responses).fetch('responses').each do |response|
        responses << {
          'survey_id' => survey_id,
          'response_id' => response.fetch('responseId'),
          'response' => response
        }
      end
    end

    upsert('surveys', %w[survey_id], 'survey', surveys)
    upsert('survey_definitions', %w[survey_id], 'definition', definitions)
    upsert('responses', %w[survey_id response_id], 'response', responses)
  end

  private

  # Loads rows into a staging table and MERGEs them into the real table, matching
  # on key_columns. json_column holds each row's data as a Ruby hash.
  def upsert(table_name, key_columns, json_column, rows)
    return if rows.empty?

    target = ensure_table(table_name, key_columns, json_column)
    staging = create_staging_table(table_name, key_columns, json_column)

    begin
      load_rows(staging, rows, json_column)
      @bigquery.query(merge_sql(target, staging, key_columns, json_column))
    ensure
      staging.delete
    end
  end

  def ensure_table(table_name, key_columns, json_column)
    @dataset.table(table_name) || @dataset.create_table(table_name) do |table|
      table.schema do |schema|
        key_columns.each { |column| schema.string column, mode: :required }
        schema.json json_column
        schema.timestamp 'inserted_at', mode: :required
        schema.timestamp 'updated_at', mode: :required
      end
    end
  end

  # The staging table holds the JSON as a STRING; the MERGE parses it.
  def create_staging_table(table_name, key_columns, json_column)
    name = "#{table_name}_staging_#{Time.now.utc.strftime('%Y%m%d%H%M%S')}"
    columns = key_columns.map { |column| "#{column} STRING NOT NULL" } + ["#{json_column} STRING"]

    @bigquery.query(<<~SQL)
      CREATE TABLE `#{@dataset.project_id}.#{@dataset.dataset_id}.#{name}` (
        #{columns.join(', ')}
      )
      OPTIONS (
        expiration_timestamp = TIMESTAMP_ADD(CURRENT_TIMESTAMP(), INTERVAL #{STAGING_EXPIRY} SECOND)
      )
    SQL

    @dataset.table(name)
  end

  # Writes the rows to a newline-delimited JSON file and runs a load job.
  def load_rows(staging, rows, json_column)
    Tempfile.create(["#{staging.table_id}-", '.ndjson']) do |file|
      rows.each do |row|
        file.puts(JSON.generate(row.merge(json_column => JSON.generate(row.fetch(json_column)))))
      end
      file.flush

      job = staging.load_job(file.path, format: :json)
      job.wait_until_done!
      raise Error, "Load into #{staging.table_id} failed: #{job.error}" if job.failed?
    end
  end

  def merge_sql(target, staging, key_columns, json_column)
    on = key_columns.map { |column| "T.#{column} = S.#{column}" }.join(' AND ')
    insert_columns = (key_columns + [json_column, 'inserted_at', 'updated_at']).join(', ')
    insert_values = (key_columns.map { |column| "S.#{column}" } +
                     ['new_json', 'CURRENT_TIMESTAMP()', 'CURRENT_TIMESTAMP()']).join(', ')

    <<~SQL
      MERGE `#{target.project_id}.#{target.dataset_id}.#{target.table_id}` T
      USING (
        SELECT *, PARSE_JSON(#{json_column}, wide_number_mode => 'round') AS new_json
        FROM `#{staging.project_id}.#{staging.dataset_id}.#{staging.table_id}`
      ) S
      ON #{on}
      WHEN MATCHED AND TO_JSON_STRING(T.#{json_column}) IS DISTINCT FROM TO_JSON_STRING(S.new_json) THEN
        UPDATE SET #{json_column} = S.new_json, updated_at = CURRENT_TIMESTAMP()
      WHEN NOT MATCHED THEN
        INSERT (#{insert_columns}) VALUES (#{insert_values})
    SQL
  end
end
