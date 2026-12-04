fixture <- function(...) {
  path <- test_path("fixtures", ...)
  skip_if_not(file.exists(path), "fixtures not available")
  path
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

# The opposite of expect_equal(): the two (data frames) must differ.
expect_not_equal <- function(object, expected, ...) {
  act <- quasi_label(rlang::enquo(object), arg = "object")
  exp <- quasi_label(rlang::enquo(expected), arg = "expected")
  equal <- isTRUE(all.equal(as_plain_df(act$val), as_plain_df(exp$val), ...))
  expect(!equal, sprintf("%s is equal to %s.", act$lab, exp$lab))
  invisible(act$val)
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

# Read `path` with polarsreadstat. Value-label codes are kept by default, as
# haven does.
read_ours <- function(path, value_labels = FALSE, ...) {
  as_plain_df(read_readstat(path, value_labels = value_labels, ...))
}

# Read `path` with haven and strip what polarsreadstat doesn't return:
# variable labels, formats and widths. Labelled values become their codes, or
# with `value_labels = TRUE` their labels as by haven::as_factor().
read_haven <- function(
  path,
  value_labels = FALSE,
  empty_string_as_null = TRUE
) {
  reader <- switch(
    tolower(tools::file_ext(path)),
    dta = haven::read_dta,
    sas7bdat = haven::read_sas,
    xpt = haven::read_xpt,
    sav = haven::read_sav,
    zsav = haven::read_sav,
    por = haven::read_por,
    stop("no haven reader for ", path, call. = FALSE)
  )

  df <- reader(path)
  if (value_labels) {
    df <- haven::as_factor(df)
    df[] <- lapply(df, function(col) {
      if (is.factor(col)) as.character(col) else col
    })
  }
  df <- df |>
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

# Polars data type of each column of Polars DataFrame `df`, e.g. c(x = "Int64").
dtypes <- function(df) {
  vapply(df$schema, format, character(1))
}

# Rows `i` of `df`, renumbered from 1 like a freshly read data.frame.
slice_rows <- function(df, i) {
  df <- df[i, , drop = FALSE]
  rownames(df) <- NULL
  df
}

# Old Stata files haven can't parse, each with a newer version of the same file
# that haven reads.
stata_twins <- c(
  "stata1_102" = "stata1_104",
  "stata1_103" = "stata1_104",
  "stata4_102" = "stata4_104",
  "stata4_103" = "stata4_104",
  "stata4_105" = "stata4_108",
  "stata8_102" = "stata8_104",
  "stata8_103" = "stata8_104",
  "stata-compat-102" = "stata-compat-104",
  "stata-compat-103" = "stata-compat-104",
  "stata-compat-105" = "stata-compat-108",
  "stata-compat-be-103" = "stata-compat-be-104",
  "stata_int_validranges_102" = "stata_int_validranges_104",
  "stata_int_validranges_103" = "stata_int_validranges_104"
)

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
