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
  # A lock older than any download (download_fixtures() gives up after 10
  # minutes) was left by a killed process: remove it, so the download runs.
  max_age <- 15 * 60
  lock_age <- difftime(Sys.time(), file.mtime(lock), units = "secs")
  if (isTRUE(lock_age > max_age)) {
    unlink(lock, recursive = TRUE)
  }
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
    # Another process is downloading; wait for it, at most until its lock
    # would be stale.
    deadline <- file.mtime(lock) + max_age
    while (dir.exists(lock) && isTRUE(Sys.time() < deadline)) {
      Sys.sleep(1)
    }
  }
})
