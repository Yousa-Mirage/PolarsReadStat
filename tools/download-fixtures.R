# Download the test fixtures (see tests/testthat/helper-fixtures.R).
#
# Usage, from the package root:
#   Rscript tools/download-fixtures.R
#
# They go to `tests/testthat/fixtures`, or to `POLARSREADSTAT_FIXTURES` if set
# (as on CI, where `R CMD check` runs the tests outside the source tree). The
# tests download them by themselves when they're missing; this script is for
# fetching them ahead of time (e.g. into a CI cache).

source("tests/testthat/helper-fixtures.R")

dest <- Sys.getenv("POLARSREADSTAT_FIXTURES")
if (!nzchar(dest)) {
  dest <- "tests/testthat/fixtures"
}

if (dir.exists(dest)) {
  message("'", dest, "' already exists; delete it to download again.")
} else {
  download_fixtures(dest)
}
