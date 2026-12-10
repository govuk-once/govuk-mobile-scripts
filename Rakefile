require_relative "lib/tasks"

desc "Upload daily app downloads, specified by date range in format: 2026-02-01"
task :update_daily_downloads_by_date, [:start_date, :end_date] do |_, args|
  start_date = Date.parse(args[:start_date])
  end_date = Date.parse(args[:end_date])

  Tasks.new.update_daily_downloads(
    start_date: start_date,
    end_date: end_date
  )
end

desc "Upload daily app downloads"
task :update_daily_downloads do
  start_date = Date.today - 19
  end_date = Date.today - 2

  Tasks.new.update_daily_downloads(
    start_date: start_date,
    end_date: end_date
  )
end

desc "Export Qualtrics survey data and write to BigQuery"
task :qualtrics_export do
  Tasks.new.qualtrics_export()
end
