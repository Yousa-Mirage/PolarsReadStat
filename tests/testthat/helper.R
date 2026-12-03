fixture <- function(...) test_path("fixtures", ...)

skip_if_no_fixture <- function(path) {
  skip_if_not(file.exists(path), "fixtures not available")
}

# Compare data frames as plain data.frames, so Polars DataFrames, tibbles and
# data.frames holding the same data are equal.
expect_equal <- function(object, expected, ...) {
  testthat::expect_equal(as_plain_df(object), as_plain_df(expected), ...)
}

as_plain_df <- function(x) {
  if (polars::is_polars_df(x)) {
    # Datetimes without a time zone would become local-time POSIXct; read the
    # wall-clock time as UTC, like haven does.
    x <- as.data.frame(x$with_columns(polars::cs$datetime()$dt$replace_time_zone("UTC")))
  }
  if (is.data.frame(x)) {
    x <- as.data.frame(x)
    rownames(x) <- NULL
  }
  x
}

# Read `path` with polarsreadstat, keeping value-label codes (as haven does).
read_ours <- function(path, ...) {
  as_plain_df(read_readstat(path, value_labels = FALSE, ...))
}

# Read `path` with haven and strip what polarsreadstat doesn't return:
# value labels, variable labels, formats and widths. Empty strings become NA,
# since polarsreadstat reads them as null.
read_haven <- function(path) {
  reader <- switch(
    tolower(tools::file_ext(path)),
    dta = haven::read_dta,
    sas7bdat = haven::read_sas,
    xpt = haven::read_xpt,
    sav = ,
    zsav = haven::read_sav,
    stop("no haven reader for ", path, call. = FALSE)
  )
  df <- haven::zap_widths(haven::zap_formats(haven::zap_label(haven::zap_labels(reader(path)))))
  df[] <- lapply(df, function(col) {
    if (is.character(col)) {
      col[!nzchar(col, keepNA = TRUE) & !is.na(col)] <- NA
    }
    col
  })
  as.data.frame(df)
}
