# Download the test fixtures (see tests/testthat/helper-fixtures.R).
#
# Usage, from the package root:
#   Rscript tools/download-fixtures.R [dest]
#
# `dest` defaults to `POLARSREADSTAT_FIXTURES`, else `tests/testthat/fixtures`.
# The tests download them by themselves when they're missing; this script is
# for fetching them ahead of time (e.g. into a CI cache).

source("tests/testthat/helper-fixtures.R")

args <- commandArgs(trailingOnly = TRUE)
dest <- if (length(args) > 0L) {
  args[[1L]]
} else if (nzchar(Sys.getenv("POLARSREADSTAT_FIXTURES"))) {
  Sys.getenv("POLARSREADSTAT_FIXTURES")
} else {
  "tests/testthat/fixtures"
}

if (dir.exists(dest)) {
  message("'", dest, "' already exists; delete it to download again.")
} else {
  download_fixtures(dest)
}
