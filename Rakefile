require_relative "lib/tasks"

desc "Fetch daily app downloads from AppStoreConnect and Google Play and upload to BigQuery, update_daily_downloads[2026-02-01]"
task :update_daily_downloads, [:date] do |_, args|
  Tasks.new.update_daily_downloads(date: args[:date])
end
