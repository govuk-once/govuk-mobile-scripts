# frozen_string_literal: true

require_relative '../lib/qualtrics_exporter'

RSpec.describe QualtricsExporter do
  subject(:exporter) { described_class.new }

  let(:env) do
    {
      'QUALTRICS_API_TOKEN' => 'token-123',
      'QUALTRICS_ORGANISATION' => 'testing',
      'QUALTRICS_DATACENTER' => 'iad1'
    }
  end

  let(:http) { instance_double(Net::HTTP) }
  let(:routes) { {} }
  let(:requests) { [] }
  let(:sleeps) { [] }

  def build_response(status, body = {})
    response = Net::HTTPResponse::CODE_TO_OBJ.fetch(status.to_s).new('1.1', status.to_s, '')
    allow(response).to receive(:body).and_return(body.is_a?(String) ? body : JSON.generate(body))
    response
  end

  def stub_api(method, path, *responses)
    routes["#{method} /API/v3#{path}"] = responses
  end

  def env_without_qualtrics
    ENV.to_h.reject { |key, _| key.start_with?('QUALTRICS_') }
  end

  before do
    stub_const('ENV', env_without_qualtrics.merge(env))

    allow(Net::HTTP).to receive(:start).and_yield(http)
    allow(http).to receive(:request) do |request|
      requests << request
      key = "#{request.method} #{request.path}"
      queue = routes.fetch(key) { raise "Unexpected request: #{key}" }
      queue.size > 1 ? queue.shift : queue.first
    end

    allow(exporter).to receive(:sleep) { |seconds| sleeps << seconds }
  end

  describe '#initialize' do
    it 'raises KeyError when QUALTRICS_ORGANISATION is missing' do
      stub_const('ENV',
                 env_without_qualtrics.merge('QUALTRICS_API_TOKEN' => 'token-123', 'QUALTRICS_DATACENTER' => 'iad1'))
      expect { described_class.new }.to raise_error(KeyError, /QUALTRICS_ORGANISATION/)
    end

    it 'raises KeyError when QUALTRICS_API_TOKEN is missing' do
      stub_const('ENV',
                 env_without_qualtrics.merge('QUALTRICS_ORGANISATION' => 'testing', 'QUALTRICS_DATACENTER' => 'iad1'))
      expect { described_class.new }.to raise_error(KeyError, /QUALTRICS_API_TOKEN/)
    end

    it 'raises KeyError when QUALTRICS_DATACENTER is missing' do
      stub_const('ENV',
                 env_without_qualtrics.merge('QUALTRICS_ORGANISATION' => 'testing',
                                             'QUALTRICS_API_TOKEN' => 'token-123'))
      expect { described_class.new }.to raise_error(KeyError, /QUALTRICS_DATACENTER/)
    end
  end

  describe '#list_surveys' do
    it 'returns the surveys from a single page' do
      stub_api('GET', '/surveys',
               build_response(200, { 'result' => { 'elements' => [{ 'id' => 'SV_1' }], 'nextPage' => nil } }))

      expect(exporter.list_surveys).to eq([{ 'id' => 'SV_1' }])
    end

    it 'follows nextPage links until there are no more pages' do
      stub_api('GET', '/surveys',
               build_response(200, { 'result' => {
                                'elements' => [{ 'id' => 'SV_1' }],
                                'nextPage' => 'https://iad1.qualtrics.com/API/v3/surveys?offset=1'
                              } }))
      stub_api('GET', '/surveys?offset=1',
               build_response(200, { 'result' => { 'elements' => [{ 'id' => 'SV_2' }], 'nextPage' => nil } }))

      expect(exporter.list_surveys).to eq([{ 'id' => 'SV_1' }, { 'id' => 'SV_2' }])
    end

    it 'connects to the datacenter over SSL and sends the API token' do
      stub_api('GET', '/surveys', build_response(200, { 'result' => { 'elements' => [], 'nextPage' => nil } }))

      exporter.list_surveys

      expect(Net::HTTP).to have_received(:start).with('testing.iad1.qualtrics.com', 443, use_ssl: true)
      expect(requests.first['X-API-TOKEN']).to eq('token-123')
      expect(requests.first['Accept']).to eq('application/json')
    end
  end

  describe '#survey_definition' do
    it 'returns the result of GET /survey-definitions/{id}' do
      stub_api('GET', '/survey-definitions/SV_1',
               build_response(200, { 'result' => { 'SurveyID' => 'SV_1', 'Questions' => {} } }))

      expect(exporter.survey_definition('SV_1')).to eq({ 'SurveyID' => 'SV_1', 'Questions' => {} })
    end
  end

  describe '#export_responses' do
    let(:export_path) { '/surveys/SV_1/export-responses' }
    let(:file_body) { { 'responses' => [{ 'responseId' => 'R_1', 'values' => { 'QID1' => 1 } }] } }

    before do
      stub_api('POST', export_path, build_response(200, { 'result' => { 'progressId' => 'ES_1' } }))
      stub_api('GET', "#{export_path}/F_1/file", build_response(200, file_body))
    end

    context 'when the export completes' do
      before do
        stub_api('GET', "#{export_path}/ES_1",
                 build_response(200, { 'result' => { 'status' => 'inProgress' } }),
                 build_response(200, { 'result' => { 'status' => 'complete', 'fileId' => 'F_1' } }))
      end

      it 'returns the parsed export file' do
        expect(exporter.export_responses('SV_1')).to eq(file_body)
      end

      it 'requests an uncompressed JSON export' do
        exporter.export_responses('SV_1')

        post = requests.find { |request| request.method == 'POST' }
        expect(post['Content-Type']).to eq('application/json')
        expect(JSON.parse(post.body)).to eq({ 'format' => 'json', 'compress' => false })
      end

      it 'waits between progress checks' do
        exporter.export_responses('SV_1')

        expect(sleeps).to eq([QualtricsExporter::EXPORT_POLL_INTERVAL])
      end
    end

    it 'raises Error when the export fails' do
      stub_api('GET', "#{export_path}/ES_1", build_response(200, { 'result' => { 'status' => 'failed' } }))

      expect { exporter.export_responses('SV_1') }
        .to raise_error(QualtricsExporter::Error, 'Response export ES_1 failed')
    end

    it "raises Error when the export doesn't complete within EXPORT_TIMEOUT" do
      stub_api('GET', "#{export_path}/ES_1", build_response(200, { 'result' => { 'status' => 'inProgress' } }))
      allow(Process).to receive(:clock_gettime).and_call_original
      allow(Process).to receive(:clock_gettime).with(Process::CLOCK_MONOTONIC)
                                               .and_return(0, 0, QualtricsExporter::EXPORT_TIMEOUT + 1)

      expect { exporter.export_responses('SV_1') }
        .to raise_error(QualtricsExporter::Error, 'Response export ES_1 timed out after 300 seconds')
      expect(requests.count { |request| request.path == "/API/v3#{export_path}/ES_1" }).to eq(2)
    end
  end

  describe '#export_all' do
    before do
      stub_api('GET', '/surveys',
               build_response(200, { 'result' => {
                                'elements' => [{ 'id' => 'SV_1', 'name' => 'One' },
                                               { 'id' => 'SV_2', 'name' => 'Two' }],
                                'nextPage' => nil
                              } }))

      %w[SV_1 SV_2].each_with_index do |id, index|
        export_path = "/surveys/#{id}/export-responses"
        stub_api('GET', "/survey-definitions/#{id}", build_response(200, { 'result' => { 'SurveyID' => id } }))
        stub_api('POST', export_path, build_response(200, { 'result' => { 'progressId' => "ES_#{index}" } }))
        stub_api('GET', "#{export_path}/ES_#{index}",
                 build_response(200, { 'result' => { 'status' => 'complete', 'fileId' => "F_#{index}" } }))
        stub_api('GET', "#{export_path}/F_#{index}/file",
                 build_response(200, { 'responses' => [{ 'responseId' => "R_#{index}" }] }))
      end
    end

    it "returns each survey's metadata, definition and responses, keyed by survey ID" do
      expect(exporter.export_all).to eq(
        'SV_1' => {
          survey: { 'id' => 'SV_1', 'name' => 'One' },
          definition: { 'SurveyID' => 'SV_1' },
          responses: { 'responses' => [{ 'responseId' => 'R_0' }] }
        },
        'SV_2' => {
          survey: { 'id' => 'SV_2', 'name' => 'Two' },
          definition: { 'SurveyID' => 'SV_2' },
          responses: { 'responses' => [{ 'responseId' => 'R_1' }] }
        }
      )
    end
  end

  describe 'retries' do
    let(:path) { '/survey-definitions/SV_1' }
    let(:success) { build_response(200, { 'result' => { 'SurveyID' => 'SV_1' } }) }

    it 'retries a 429 and returns the next successful response' do
      stub_api('GET', path, build_response(429, 'Too Many Requests'), success)

      expect(exporter.survey_definition('SV_1')).to eq({ 'SurveyID' => 'SV_1' })
      expect(sleeps).to eq([2])
    end

    QualtricsExporter::RETRYABLE_STATUSES.each do |status|
      it "retries HTTP #{status}" do
        stub_api('GET', path, build_response(status, 'error'), success)

        expect(exporter.survey_definition('SV_1')).to eq({ 'SurveyID' => 'SV_1' })
      end
    end

    it 'backs off exponentially and raises Error once MAX_RETRIES is used up' do
      stub_api('GET', path, build_response(503, 'Service Unavailable'))

      expect { exporter.survey_definition('SV_1') }
        .to raise_error(QualtricsExporter::Error, /failed with HTTP 503: Service Unavailable/)
      expect(requests.size).to eq(QualtricsExporter::MAX_RETRIES + 1)
      expect(sleeps).to eq([2, 4, 8, 16, 32])
    end

    it 'raises Error without retrying a non-retryable status' do
      stub_api('GET', path, build_response(404, 'Not Found'))

      expect { exporter.survey_definition('SV_1') }.to raise_error(
        QualtricsExporter::Error,
        'GET https://testing.iad1.qualtrics.com/API/v3/survey-definitions/SV_1 failed with HTTP 404: Not Found'
      )
      expect(requests.size).to eq(1)
      expect(sleeps).to be_empty
    end
  end
end
