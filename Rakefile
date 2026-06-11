require_relative "lib/tasks"

desc "Fetch daily app downloads from AppStoreConnect and Google Play and upload to BigQuery, update_daily_downloads[2026-02-01]"
task :update_daily_downloads, [:date] do |_, args|
  Tasks.new.update_daily_downloads(date: args[:date])
end

desc "\'\', same task for date range, update_daily_downloads[2026-02-01 2026-03-01]"
task :update_daily_downloads_for_range, [:start_date, :end_date] do |_, args|
  start_date = Date.parse(args[:start_date])
  end_date   = Date.parse(args[:end_date])

  (start_date..end_date).each do |date|
    sleep(3) # avoid API throttling
    Tasks.new.update_daily_downloads(date: date.strftime('%Y-%m-%d'))
  end
end
