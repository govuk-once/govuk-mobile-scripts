# frozen_string_literal: true

require 'json'
require 'net/http'
require 'uri'
require 'dotenv/load'

# Exports every survey that is visible to the API token. This includes: the survey definition and all
# of its responses - in JSON format.
#
# Configuration (environment variables):
#   QUALTRICS_API_TOKEN    - API token (sent as the X-API-TOKEN header)
#   QUALTRICS_DATACENTER   - datacenter ID
#   QUALTRICS_ORGANISATION - organisation ID
#
# Usage:
#   QualtricsExporter.new.export_all
#   # => { "SV_123" => { survey: {...}, definition: {...}, responses: {...} }, ... }
class QualtricsExporter
  class Error < StandardError; end

  MAX_RETRIES = 5
  RETRYABLE_STATUSES = [429, 500, 502, 503, 504].freeze
  EXPORT_POLL_INTERVAL = 2 # seconds
  EXPORT_TIMEOUT = 300 # seconds, 5 minute timeout for each export file

  def initialize
    @api_token = ENV.fetch('QUALTRICS_API_TOKEN')
    @base_url = "https://#{ENV.fetch('QUALTRICS_ORGANISATION')}.#{ENV.fetch('QUALTRICS_DATACENTER')}.qualtrics.com/API/v3"
  end

  # Returns a hash keyed by survey ID.
  def export_all
    list_surveys.each_with_object({}) do |survey, result|
      survey_id = survey.fetch('id')
      result[survey_id] = {
        survey: survey,
        definition: survey_definition(survey_id),
        responses: export_responses(survey_id)
      }
    end
  end

  # GET /surveys, follows nextPage links until every page has been read.
  def list_surveys
    surveys = []
    url = "#{@base_url}/surveys"
    while url
      result = get_json(url).fetch('result')
      surveys.concat(result.fetch('elements'))
      url = result['nextPage']
    end
    surveys
  end

  # GET /survey-definitions/{surveyId}
  def survey_definition(survey_id)
    get_json("#{@base_url}/survey-definitions/#{survey_id}").fetch('result')
  end

  # Starts a JSON response export, waits for it to finish, then downloads and
  # parses the file. Sends compress: false so the file is plain JSON, not a ZIP.
  def export_responses(survey_id)
    export_url = "#{@base_url}/surveys/#{survey_id}/export-responses"

    progress_id = post_json(export_url, { format: 'json', compress: false })
                  .dig('result', 'progressId')

    file_id = wait_for_export(export_url, progress_id)

    JSON.parse(request(:get, "#{export_url}/#{file_id}/file").body)
  end

  private

  # Polls the export's progress until it is complete, then returns its fileId.
  # Raises Error if it hasn't completed within EXPORT_TIMEOUT seconds.
  def wait_for_export(export_url, progress_id)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + EXPORT_TIMEOUT

    loop do
      result = get_json("#{export_url}/#{progress_id}").fetch('result')
      case result.fetch('status')
      when 'complete' then return result.fetch('fileId')
      when 'failed' then raise Error, "Response export #{progress_id} failed"
      end

      if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline
        raise Error, "Response export #{progress_id} timed out after #{EXPORT_TIMEOUT} seconds"
      end

      sleep EXPORT_POLL_INTERVAL
    end
  end

  def get_json(url)
    JSON.parse(request(:get, url).body)
  end

  def post_json(url, payload)
    JSON.parse(request(:post, url, payload).body)
  end

  # Sends the request, retrying 429 and 5xx responses with exponential backoff.
  # Raises Error on any other failure, or once the retries run out.
  def request(method, url, payload = nil)
    uri = URI(url)
    attempts = 0

    loop do
      attempts += 1
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true) do |http|
        http.request(build_request(method, uri, payload))
      end

      return response if response.is_a?(Net::HTTPSuccess)

      status = response.code.to_i
      if RETRYABLE_STATUSES.include?(status) && attempts <= MAX_RETRIES
        sleep(2**attempts)
        next
      end

      raise Error, "#{method.upcase} #{url} failed with HTTP #{status}: #{response.body}"
    end
  end

  def build_request(method, uri, payload)
    req = case method
          when :get then Net::HTTP::Get.new(uri)
          when :post then Net::HTTP::Post.new(uri)
          end
    req['X-API-TOKEN'] = @api_token
    req['Accept'] = 'application/json'
    if payload
      req['Content-Type'] = 'application/json'
      req.body = JSON.generate(payload)
    end
    req
  end
end
