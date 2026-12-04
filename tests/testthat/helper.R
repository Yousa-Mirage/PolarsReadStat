fixture <- function(...) test_path("fixtures", ...)

skip_if_no_fixture <- function(path) {
  skip_if_not(file.exists(path), "fixtures not available")
}

# Compare data frames as plain data.frames, so Polars DataFrames, tibbles and
# data.frames holding the same data are equal.
expect_equal <- function(object, expected, ...) {
  testthat::expect_equal(
    as_plain_df(object),
    as_plain_df(expected),
    ...
  )
}

as_plain_df <- function(x) {
  if (polars::is_polars_df(x)) {
    x <- as.data.frame(x)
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
# as polarsreadstat reads them by default.
read_haven <- function(path, empty_string_as_null = TRUE) {
  reader <- switch(
    tolower(tools::file_ext(path)),
    dta = haven::read_dta,
    sas7bdat = haven::read_sas,
    xpt = haven::read_xpt,
    sav = haven::read_sav,
    zsav = haven::read_sav,
    stop("no haven reader for ", path, call. = FALSE)
  )
  df <- reader(path) |>
    haven::zap_labels() |>
    haven::zap_label() |>
    haven::zap_formats() |>
    haven::zap_widths()

  if (empty_string_as_null) {
    df[] <- lapply(df, function(col) {
      if (is.character(col)) {
        col[!nzchar(col, keepNA = TRUE) & !is.na(col)] <- NA
      }
      col
    })
  }
  attr(df, "notes") <- NULL
  attr(df, "label") <- NULL
  as.data.frame(df)
}

# Named vector of the Stata period unit ("w", "m", "q", "h" or "y") of each
# column of `path` with a %tw/%tm/%tq/%th/%ty format (also left-aligned).
stata_period_units <- function(path) {
  formats <- vapply(
    haven::read_dta(path, n_max = 0),
    function(col) attr(col, "format.stata") %||% "",
    character(1)
  )
  units <- sub("^%-?t([wmqhy]).*$", "\\1", formats)
  units[units != formats]
}

# First day of Stata period `x` (periods since 1960) as a Date, as Stata's
# dofw()/dofm()/dofq()/dofh() do; %ty holds the year itself. Stata years have
# 52 weeks, starting on 1 January.
stata_period_start <- function(x, unit) {
  first_of_month <- function(year, month) {
    month <- rep_len(month, length(year))
    out <- rep(as.Date(NA), length(year))
    ok <- !is.na(year)
    out[ok] <- as.Date(sprintf("%04d-%02d-01", year[ok], month[ok]))
    out
  }
  switch(
    unit,
    w = first_of_month(1960 + x %/% 52, 1) + 7 * (x %% 52),
    m = first_of_month(1960 + x %/% 12, 1 + x %% 12),
    q = first_of_month(1960 + x %/% 4, 1 + 3 * (x %% 4)),
    h = first_of_month(1960 + x %/% 2, 1 + 6 * (x %% 2)),
    y = first_of_month(x, 1)
  )
}
