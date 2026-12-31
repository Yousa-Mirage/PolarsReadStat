# The fixture files: SAS, SPSS and Stata files too large for the package. They
# are the ones of ferry's tests, attached to a pre-release of ferry on GitHub
# (their README.md says where they come from): `download_fixtures()` fetches
# them, and `setup-fixtures.R` does so before the tests when they're missing.
fixtures_url <- "https://github.com/Yousa-Mirage/ferry/releases/download/test-data-1/test-data.tar.xz"
fixtures_sha256 <- "04c0692a900bcf3a1ea59fa8d61693a4411b4abe2c07aba5f682d3d7332d5425"

# Where the fixtures are: `POLARSREADSTAT_FIXTURES` if set (e.g. a cache shared
# across checkouts), else `tests/testthat/fixtures`.
fixtures_dir <- function() {
  dir <- Sys.getenv("POLARSREADSTAT_FIXTURES")
  if (nzchar(dir)) dir else testthat::test_path("fixtures")
}

# Whether tests fail without the fixtures they need instead of being skipped,
# as on CI, where nobody would notice that they are.
fixtures_required <- function() {
  identical(tolower(Sys.getenv("POLARSREADSTAT_REQUIRE_FIXTURES")), "true")
}

# Download the fixtures into `dest` (`dest/sas`, `dest/spss`, `dest/stata`).
# The files are extracted next to `dest` and moved into place at the end, so
# `dest` is either complete or absent.
download_fixtures <- function(dest, quiet = FALSE) {
  if (dir.exists(dest)) {
    stop("'", dest, "' already exists.", call. = FALSE)
  }
  parent <- dirname(dest)
  dir.create(parent, recursive = TRUE, showWarnings = FALSE)
  staging <- tempfile("fixtures-", tmpdir = parent)
  archive <- paste0(staging, ".tar.xz")
  on.exit(unlink(c(staging, archive), recursive = TRUE), add = TRUE)

  if (!quiet) {
    message("Downloading the test fixtures from ", fixtures_url)
  }
  old <- options(timeout = max(600, getOption("timeout")))
  on.exit(options(old), add = TRUE)
  utils::download.file(fixtures_url, archive, mode = "wb", quiet = quiet)
  if (cli::hash_file_sha256(archive) != fixtures_sha256) {
    stop(
      "The file at ",
      fixtures_url,
      " isn't the one expected.",
      call. = FALSE
    )
  }

  # R's own tar is the same on every system.
  utils::untar(archive, exdir = staging, tar = "internal")
  if (!file.rename(staging, dest)) {
    stop("Can't move the fixtures to '", dest, "'.", call. = FALSE)
  }
  if (!quiet) {
    message("Downloaded the test fixtures to ", dest)
  }
  invisible(dest)
}
