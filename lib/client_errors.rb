module ClientErrors
  class MissingReportError < StandardError; end
  class SalesReportsAPIError < StandardError; end
  class BigQueryInsertError < StandardError; end
end
