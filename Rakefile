require_relative "lib/tasks"

desc "Fetch daily app downloads from AppStoreConnect and upload to BigQuery, defaults to -2 days, update_daily_downloads[2026-02-01]"
task :update_daily_downloads, [:date] do |_, args|
  # reports get generated daily for yesterdays downloads,
  # -2 days ensures the report is present
  date = args[:date] || (Date.today - 2).strftime('%Y-%m-%d')
  Tasks.new.update_daily_downloads(date: date)
end
