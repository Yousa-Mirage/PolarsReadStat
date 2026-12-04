# The fixture files: the test data of polars_readstat_rs
# (https://github.com/jrothbaum/polars_readstat), unchanged, at a pinned
# commit. They aren't committed here; `download_fixtures()` fetches them, and
# `setup-fixtures.R` does so before the tests when they're missing. Base R
# only, so `tools/download-fixtures.R` can source this file too.

fixtures_repo <- "jrothbaum/polars_readstat"
fixtures_commit <- "31edb47cc43ee85dff10dc991ac93c958a4b5560"

# Where the fixtures are: `POLARSREADSTAT_FIXTURES` if set (e.g. a cache shared
# across checkouts), else `tests/testthat/fixtures`.
fixtures_dir <- function() {
  dir <- Sys.getenv("POLARSREADSTAT_FIXTURES")
  if (nzchar(dir)) dir else testthat::test_path("fixtures")
}

# Download the fixtures into `dest` (`dest/sas`, `dest/spss`, `dest/stata`,
# as `crates/polars_readstat_rs/tests/<format>/data` upstream). The files are
# extracted next to `dest` and moved into place at the end, so `dest` is
# either complete or absent.
download_fixtures <- function(dest, quiet = FALSE) {
  if (dir.exists(dest)) {
    stop("'", dest, "' already exists.", call. = FALSE)
  }
  parent <- dirname(dest)
  dir.create(parent, recursive = TRUE, showWarnings = FALSE)
  staging <- tempfile("fixtures-", tmpdir = parent)
  tarball <- paste0(staging, ".tar.gz")
  on.exit(unlink(c(staging, tarball), recursive = TRUE), add = TRUE)

  url <- sprintf(
    "https://codeload.github.com/%s/tar.gz/%s",
    fixtures_repo,
    fixtures_commit
  )
  if (!quiet) {
    message("Downloading the test fixtures from ", url)
  }
  old <- options(timeout = max(600, getOption("timeout")))
  on.exit(options(old), add = TRUE)
  utils::download.file(url, tarball, mode = "wb", quiet = quiet)

  root <- sprintf(
    "%s-%s/crates/polars_readstat_rs/tests/",
    basename(fixtures_repo),
    fixtures_commit
  )
  pattern <- paste0("^\\Q", root, "\\E(sas|spss|stata)/data/.*[^/]$")
  files <- grep(
    pattern,
    untar_internal(tarball, list = TRUE),
    value = TRUE,
    perl = TRUE
  )
  if (length(files) == 0L) {
    stop("No fixture files in ", url, call. = FALSE)
  }
  untar_internal(tarball, files = files, exdir = staging)
  if (!all(file.exists(file.path(staging, files)))) {
    stop("Can't extract the fixtures from ", url, call. = FALSE)
  }

  staging_dest <- file.path(staging, "fixtures")
  dir.create(staging_dest)
  for (format in c("sas", "spss", "stata")) {
    from <- file.path(staging, root, format, "data")
    if (!file.rename(from, file.path(staging_dest, format))) {
      stop("Can't move the ", format, " fixtures into place.", call. = FALSE)
    }
  }
  if (!file.rename(staging_dest, dest)) {
    stop("Can't move the fixtures to '", dest, "'.", call. = FALSE)
  }
  if (!quiet) {
    message("Downloaded ", length(files), " fixture files to ", dest)
  }
  invisible(dest)
}

# utils::untar() with R's own tar: an external one gets the hundreds of file
# names on its command line, which is too long on Windows. Its warning about
# the pax header GitHub adds (the commit id) is dropped.
untar_internal <- function(...) {
  withCallingHandlers(
    utils::untar(..., tar = "internal"),
    warning = function(w) {
      msg <- conditionMessage(w)
      if (grepl("pax global extended headers", msg, fixed = TRUE)) {
        invokeRestart("muffleWarning")
      }
    }
  )
}
