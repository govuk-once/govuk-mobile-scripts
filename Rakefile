require_relative "lib/tasks"

desc "Fetch daily app downloads, can specify by date, date range or neither, format: 2026-02-01"
task :update_daily_downloads, [:start_date, :end_date] do |_, args|
  start_date = args[:start_date] ? Date.parse(args[:start_date]) : nil
  end_date   = args[:end_date] ? Date.parse(args[:end_date]) : start_date

  if start_date
      (start_date..end_date).each do |date|
        Tasks.new.update_daily_downloads(date: date.strftime('%Y-%m-%d'))
        sleep(3) # avoid API throttling
      end
  else
    Tasks.new.update_daily_downloads
  end
end
