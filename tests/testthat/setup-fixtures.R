# Download the fixtures before the tests if they're missing. Not on CRAN
# (`NOT_CRAN` unset), nor with `POLARSREADSTAT_DOWNLOAD_FIXTURES=false`: the
# tests that need them are then skipped. Every parallel test process runs
# this, so one downloads while holding a lock directory and the others wait.

local({
  dest <- fixtures_dir()
  wanted <- identical(Sys.getenv("NOT_CRAN"), "true") &&
    !identical(tolower(Sys.getenv("POLARSREADSTAT_DOWNLOAD_FIXTURES")), "false")
  if (dir.exists(dest) || !wanted) {
    return()
  }

  lock <- paste0(dest, ".lock")
  dir.create(dirname(lock), recursive = TRUE, showWarnings = FALSE)
  if (dir.create(lock, showWarnings = FALSE)) {
    on.exit(unlink(lock, recursive = TRUE))
    tryCatch(
      download_fixtures(dest),
      error = function(e) {
        warning(
          "Couldn't download the test fixtures: ",
          conditionMessage(e),
          call. = FALSE
        )
      }
    )
  } else {
    # Another process is downloading; wait for it (at most 10 minutes).
    deadline <- Sys.time() + 600
    while (dir.exists(lock) && Sys.time() < deadline) {
      Sys.sleep(1)
    }
  }
})
