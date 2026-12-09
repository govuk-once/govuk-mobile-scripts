# frozen_string_literal: true

require_relative '../lib/qualtrics_big_query_writer'

RSpec.describe QualtricsBigQueryWriter do
  subject(:writer) { described_class.new }

  let(:env) do
    {
      'BIG_QUERY_GCP_PROJECT' => 'my-project',
      'BIG_QUERY_GCP_DATASET' => 'my-dataset',
      'BIG_QUERY_GCP_KEY' => '{}'
    }
  end

  let(:bigquery) { instance_double(Google::Cloud::Bigquery::Project) }
  let(:dataset) do
    instance_double(Google::Cloud::Bigquery::Dataset, project_id: 'my-project', dataset_id: 'my-dataset')
  end
  let(:updater) { instance_double(Google::Cloud::Bigquery::Table::Updater) }
  let(:schema) { instance_double(Google::Cloud::Bigquery::Schema, string: nil, json: nil, timestamp: nil) }
  let(:load_job) { instance_double(Google::Cloud::Bigquery::LoadJob, wait_until_done!: nil, failed?: false) }

  let(:tables) { {} }
  let(:queries) { [] }
  let(:loaded) { {} }

  let(:survey_one) { { 'id' => 'SV_1', 'name' => 'One' } }
  let(:survey_two) { { 'id' => 'SV_2', 'name' => 'Two' } }
  let(:response_one) { { 'responseId' => 'R_1', 'values' => { 'QID1' => 1 } } }
  let(:response_two) { { 'responseId' => 'R_2', 'values' => { 'QID1' => 2 } } }
  let(:export_hash) do
    {
      'SV_1' => {
        survey: survey_one,
        definition: { 'SurveyID' => 'SV_1' },
        responses: { 'responses' => [response_one, response_two] }
      },
      'SV_2' => {
        survey: survey_two,
        definition: { 'SurveyID' => 'SV_2' },
        responses: { 'responses' => [] }
      }
    }
  end

  def staging(table_name)
    "#{table_name}_staging_20261209060000"
  end

  def table_double(name)
    table = instance_double(Google::Cloud::Bigquery::Table,
                            table_id: name, project_id: 'my-project', dataset_id: 'my-dataset', delete: true)
    allow(table).to receive(:load_job) do |path, **|
      loaded[name] = File.readlines(path).map { |line| JSON.parse(line) }
      load_job
    end
    table
  end

  def merge_for(table_name)
    queries.find { |sql| sql.start_with?("MERGE `my-project.my-dataset.#{table_name}` T") }
  end

  def env_without_big_query
    ENV.to_h.reject { |key, _| key.start_with?('BIG_QUERY_GCP_') }
  end

  before do
    stub_const('ENV', env_without_big_query.merge(env))

    allow(Time).to receive(:now).and_return(Time.utc(2026, 12, 9, 6, 0, 0))

    allow(Google::Cloud::Bigquery).to receive(:new).and_return(bigquery)
    allow(bigquery).to receive(:dataset).with('my-dataset').and_return(dataset)

    allow(dataset).to receive(:table) { |name| tables[name] }
    allow(dataset).to receive(:create_table) do |name, &block|
      block.call(updater)
      tables[name] = table_double(name)
    end
    allow(updater).to receive(:schema) { |&block| block.call(schema) }

    allow(bigquery).to receive(:query) do |sql|
      queries << sql
      created = sql[/CREATE TABLE `[^`]*\.([^.`]+)`/, 1]
      tables[created] = table_double(created) if created
      []
    end
  end

  describe '#initialize' do
    it 'connects with the project and keyfile from the environment' do
      writer

      expect(Google::Cloud::Bigquery).to have_received(:new)
        .with(project_id: 'my-project', credentials: {})
    end

    it "raises Error when the dataset doesn't exist" do
      allow(bigquery).to receive(:dataset).with('my-dataset').and_return(nil)

      expect { writer }.to raise_error(QualtricsBigQueryWriter::Error, 'Dataset my-dataset not found')
    end

    it 'raises KeyError when BIG_QUERY_GCP_PROJECT is missing' do
      stub_const('ENV',
                 env_without_big_query.merge('BIG_QUERY_GCP_DATASET' => 'my-dataset', 'BIG_QUERY_GCP_KEY' => '{}'))
      expect { described_class.new }.to raise_error(KeyError, /BIG_QUERY_GCP_PROJECT/)
    end

    it 'raises KeyError when BIG_QUERY_GCP_DATASET is missing' do
      stub_const('ENV',
                 env_without_big_query.merge('BIG_QUERY_GCP_PROJECT' => 'my-project', 'BIG_QUERY_GCP_KEY' => '{}'))
      expect { described_class.new }.to raise_error(KeyError, /BIG_QUERY_GCP_DATASET/)
    end

    it 'raises KeyError when BIG_QUERY_GCP_KEY is missing' do
      stub_const('ENV',
                 env_without_big_query.merge('BIG_QUERY_GCP_PROJECT' => 'my-project',
                                             'BIG_QUERY_GCP_DATASET' => 'my-dataset'))
      expect { described_class.new }.to raise_error(KeyError, /BIG_QUERY_GCP_KEY/)
    end
  end

  describe '#write' do
    it 'does nothing when there are no surveys' do
      writer.write({})

      expect(queries).to be_empty
      expect(dataset).not_to have_received(:create_table)
    end

    context "when the target tables don't exist" do
      before { writer.write(export_hash) }

      it 'creates all three tables' do
        expect(dataset).to have_received(:create_table).with('surveys')
        expect(dataset).to have_received(:create_table).with('survey_definitions')
        expect(dataset).to have_received(:create_table).with('responses')
      end

      it 'gives them key, JSON and timestamp columns' do
        expect(schema).to have_received(:string).with('survey_id', mode: :required).exactly(3).times
        expect(schema).to have_received(:string).with('response_id', mode: :required).once
        expect(schema).to have_received(:json).with('survey')
        expect(schema).to have_received(:json).with('definition')
        expect(schema).to have_received(:json).with('response')
        expect(schema).to have_received(:timestamp).with('inserted_at', mode: :required).exactly(3).times
        expect(schema).to have_received(:timestamp).with('updated_at', mode: :required).exactly(3).times
      end
    end

    context 'when the target tables exist' do
      before do
        %w[surveys survey_definitions responses].each { |name| tables[name] = table_double(name) }
        writer.write(export_hash)
      end

      it "doesn't create them" do
        expect(dataset).not_to have_received(:create_table)
      end

      it 'still merges into them' do
        expect(merge_for('surveys')).not_to be_nil
        expect(merge_for('survey_definitions')).not_to be_nil
        expect(merge_for('responses')).not_to be_nil
      end
    end

    context 'with surveys and responses' do
      before { writer.write(export_hash) }

      it 'creates a staging table per target, with a one-day expiry' do
        create = queries.find { |sql| sql.include?("CREATE TABLE `my-project.my-dataset.#{staging('responses')}`") }

        expect(create).to include('survey_id STRING NOT NULL, response_id STRING NOT NULL, response STRING')
        expect(create).to include("INTERVAL #{QualtricsBigQueryWriter::STAGING_EXPIRY} SECOND")
        expect(queries.grep(/\ACREATE TABLE/).size).to eq(3)
      end

      it "loads each table's rows as NDJSON, with the JSON column as a string" do
        expect(tables[staging('surveys')]).to have_received(:load_job).with(kind_of(String), format: :json)
        expect(loaded[staging('surveys')]).to eq([
                                                   { 'survey_id' => 'SV_1', 'survey' => JSON.generate(survey_one) },
                                                   { 'survey_id' => 'SV_2', 'survey' => JSON.generate(survey_two) }
                                                 ])
        expect(loaded[staging('survey_definitions')]).to eq([
                                                              { 'survey_id' => 'SV_1',
                                                                'definition' => JSON.generate({ 'SurveyID' => 'SV_1' }) },
                                                              { 'survey_id' => 'SV_2',
                                                                'definition' => JSON.generate({ 'SurveyID' => 'SV_2' }) }
                                                            ])
        expect(loaded[staging('responses')]).to eq([
                                                     { 'survey_id' => 'SV_1', 'response_id' => 'R_1',
                                                       'response' => JSON.generate(response_one) },
                                                     { 'survey_id' => 'SV_1', 'response_id' => 'R_2',
                                                       'response' => JSON.generate(response_two) }
                                                   ])
      end

      it 'merges from the staging table on the key columns' do
        sql = merge_for('responses')

        expect(sql).to include("FROM `my-project.my-dataset.#{staging('responses')}`")
        expect(sql).to include("PARSE_JSON(response, wide_number_mode => 'round') AS new_json")
        expect(sql).to include('ON T.survey_id = S.survey_id AND T.response_id = S.response_id')
        expect(merge_for('surveys')).to include("ON T.survey_id = S.survey_id\n")
      end

      it 'updates matched rows only when their JSON has changed' do
        expect(merge_for('responses')).to include(
          "WHEN MATCHED AND TO_JSON_STRING(T.response) IS DISTINCT FROM TO_JSON_STRING(S.new_json) THEN\n" \
          '  UPDATE SET response = S.new_json, updated_at = CURRENT_TIMESTAMP()'
        )
      end

      it 'inserts new rows with both timestamps' do
        expect(merge_for('responses')).to include(
          'INSERT (survey_id, response_id, response, inserted_at, updated_at) ' \
          'VALUES (S.survey_id, S.response_id, new_json, CURRENT_TIMESTAMP(), CURRENT_TIMESTAMP())'
        )
      end

      it 'writes surveys, then definitions, then responses' do
        targets = queries.map { |sql| sql[/\A(CREATE TABLE|MERGE) `my-project\.my-dataset\.([^`]+)`/, 2] }

        expect(targets).to eq([
                                staging('surveys'), 'surveys',
                                staging('survey_definitions'), 'survey_definitions',
                                staging('responses'), 'responses'
                              ])
      end

      it 'drops every staging table' do
        %w[surveys survey_definitions responses].each do |name|
          expect(tables[staging(name)]).to have_received(:delete)
        end
      end
    end

    it 'skips the responses table when no survey has responses' do
      writer.write(export_hash.slice('SV_2'))

      expect(dataset).not_to have_received(:create_table).with('responses')
      expect(merge_for('responses')).to be_nil
      expect(merge_for('surveys')).not_to be_nil
    end

    context 'when a load job fails' do
      before do
        allow(load_job).to receive(:failed?).and_return(true)
        allow(load_job).to receive(:error).and_return({ 'message' => 'bad row' })
      end

      it 'raises Error, skips the MERGE and drops the staging table' do
        expect { writer.write(export_hash) }
          .to raise_error(QualtricsBigQueryWriter::Error, /Load into #{staging('surveys')} failed: .*bad row/)
        expect(merge_for('surveys')).to be_nil
        expect(tables[staging('surveys')]).to have_received(:delete)
      end

      it "doesn't go on to the other tables" do
        expect { writer.write(export_hash) }.to raise_error(QualtricsBigQueryWriter::Error)
        expect(tables).not_to have_key(staging('survey_definitions'))
      end
    end

    context 'when a MERGE fails' do
      before do
        allow(bigquery).to receive(:query) do |sql|
          queries << sql
          raise Google::Cloud::InvalidArgumentError, 'invalidQuery' if sql.start_with?('MERGE')

          created = sql[/CREATE TABLE `[^`]*\.([^.`]+)`/, 1]
          tables[created] = table_double(created) if created
          []
        end
      end

      it 'drops the staging table and re-raises the error' do
        expect { writer.write(export_hash) }.to raise_error(Google::Cloud::InvalidArgumentError)
        expect(tables[staging('surveys')]).to have_received(:delete)
      end
    end
  end
end
