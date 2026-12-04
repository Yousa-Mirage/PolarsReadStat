fixture <- function(...) {
  path <- file.path(fixtures_dir(), ...)
  skip_if_not(file.exists(path), "fixtures not available")
  path
}

# Work in the fixtures directory for the rest of the calling test, so that
# snapshots show fixture paths relative to it wherever it is.
local_fixtures_dir <- function(env = parent.frame()) {
  withr::local_dir(fixture(), .local_envir = env)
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

# haven's reader for `path`'s format.
haven_reader <- function(path) {
  switch(
    tolower(tools::file_ext(path)),
    dta = haven::read_dta,
    sas7bdat = haven::read_sas,
    xpt = haven::read_xpt,
    sav = haven::read_sav,
    zsav = haven::read_sav,
    por = haven::read_por,
    stop("no haven reader for ", path, call. = FALSE)
  )
}

# Read `path` with haven and strip what polarsreadstat doesn't return:
# variable labels, formats and widths. Labelled values become their codes, or
# with `value_labels = TRUE` their labels as by haven::as_factor(). With
# `user_na = TRUE`, SPSS user-defined missing values are kept; `catalog_file`
# gives a SAS file's value labels and `encoding` a Stata file's encoding.
read_haven <- function(
  path,
  value_labels = FALSE,
  empty_string_as_null = TRUE,
  user_na = FALSE,
  catalog_file = NULL,
  encoding = NULL
) {
  args <- list(path)
  if (user_na) {
    args$user_na <- TRUE
  }
  args$catalog_file <- catalog_file
  args$encoding <- encoding
  df <- do.call(haven_reader(path), args)
  if (value_labels) {
    # Only columns with labels: haven also makes a column with SPSS missing
    # values but no labels "labelled".
    df[] <- lapply(df, function(col) {
      if (is.null(attr(col, "labels", exact = TRUE))) {
        col
      } else {
        as.character(haven::as_factor(col))
      }
    })
  }
  df <- df |>
    haven::zap_labels(user_na = user_na) |>
    haven::zap_label() |>
    zap_haven_meta()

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

# Attributes in which haven keeps formats, widths and other metadata: the
# "haven_meta" object from haven 2.6.0, separate attributes before.
haven_meta_attributes <- c(
  "haven_meta",
  "format.sas",
  "format.spss",
  "format.stata",
  "display_width"
)

# `df` without haven's metadata on its columns and itself, as
# haven::zap_meta() (haven >= 2.6.0) or zap_formats() and zap_widths() do.
zap_haven_meta <- function(df) {
  df[] <- lapply(df, function(col) {
    attributes(col)[haven_meta_attributes] <- NULL
    col
  })
  attr(df, "haven_meta") <- NULL
  df
}

# Display format of column `col` of a data frame haven read, or NA.
haven_format <- function(col) {
  meta <- attr(col, "haven_meta", exact = TRUE)
  if (!is.null(meta)) {
    return(meta@format %||% NA_character_)
  }
  attr(col, "format.stata", exact = TRUE) %||%
    attr(col, "format.sas", exact = TRUE) %||%
    attr(col, "format.spss", exact = TRUE) %||%
    NA_character_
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

# Fixture files (paths relative to the fixtures directory) with an extension
# in `extensions`, less those haven can't read.
haven_fixtures <- function(
  extensions = c("dta", "sas7bdat", "sav", "zsav", "xpt", "por")
) {
  files <- list.files(
    fixture(),
    pattern = paste0("[.](", paste(extensions, collapse = "|"), ")$"),
    recursive = TRUE
  )
  setdiff(files, haven_cannot_read)
}

# Variable names, labels and display formats of `path` as haven reports them,
# in the shape of read_readstat_metadata()'s `variables`.
haven_variables <- function(path) {
  df <- haven_reader(path)(path, n_max = 0)
  label <- vapply(
    df,
    function(col) attr(col, "label", exact = TRUE) %||% NA_character_,
    character(1),
    USE.NAMES = FALSE
  )
  format <- vapply(df, haven_format, character(1), USE.NAMES = FALSE)
  data.frame(name = names(df), label = label, format = format)
}

# Value labels of `path` as haven reports them, in the shape of
# read_readstat_metadata()'s `value_labels`.
haven_value_labels <- function(path) {
  df <- haven_reader(path)(path, n_max = 0)
  rows <- lapply(names(df), function(name) {
    labels <- attr(df[[name]], "labels", exact = TRUE)
    if (is.null(labels)) {
      return(NULL)
    }
    data.frame(
      variable = name,
      value = value_text(labels),
      label = names(labels)
    )
  })
  do.call(
    rbind,
    c(
      list(data.frame(
        variable = character(),
        value = character(),
        label = character()
      )),
      rows
    )
  )
}

# Values as read_readstat_metadata() writes them as text: numbers in full
# (one by one, so they don't share a number of decimals), and Stata's missing
# values, which haven tags, as ".", ".a", ...
value_text <- function(x) {
  if (is.character(x)) {
    return(unname(x))
  }
  x <- unname(unclass(x))
  out <- vapply(x, format, character(1), digits = 15, scientific = FALSE)
  tags <- haven::na_tag(x[is.na(x)])
  out[is.na(x)] <- paste0(".", ifelse(is.na(tags), "", tags))
  out
}

# User-defined missing values of SPSS file `path` as haven reports them, in
# the shape of read_readstat_metadata()'s `variables`.
haven_missing_values <- function(path) {
  df <- haven_reader(path)(path, n_max = 0, user_na = TRUE)
  values <- lapply(df, function(col) {
    values <- attr(col, "na_values", exact = TRUE)
    if (is.null(values)) NULL else value_text(values)
  })
  ranges <- lapply(df, function(col) {
    attr(col, "na_range", exact = TRUE) %||% c(NA_real_, NA_real_)
  })
  out <- data.frame(name = names(df))
  out$missing_values <- vctrs::as_list_of(unname(values), .ptype = character())
  out$missing_range_low <- vapply(
    ranges,
    `[[`,
    numeric(1),
    1,
    USE.NAMES = FALSE
  )
  out$missing_range_high <- vapply(
    ranges,
    `[[`,
    numeric(1),
    2,
    USE.NAMES = FALSE
  )
  out
}

# The variables and value labels tables of read_readstat_metadata(path) as
# data.frames.
read_metadata <- function(path, ...) {
  meta <- read_readstat_metadata(path, ...)
  meta$variables <- as_plain_df(meta$variables)
  meta$value_labels <- as_plain_df(meta$value_labels)
  meta
}

# Old Stata files haven can't parse, each with a newer version of the same file
# that haven reads.
stata_twins <- c(
  "stata1_102" = "stata1_104",
  "stata1_103" = "stata1_104",
  "stata4_102" = "stata4_104",
  "stata4_103" = "stata4_104",
  "stata8_102" = "stata8_104",
  "stata8_103" = "stata8_104",
  "stata-compat-102" = "stata-compat-104",
  "stata-compat-103" = "stata-compat-104",
  "stata-compat-be-103" = "stata-compat-be-104",
  "stata_int_validranges_102" = "stata_int_validranges_104",
  "stata_int_validranges_103" = "stata_int_validranges_104"
)

# Files haven can't read at all. Each has its own test in test-sas.R or
# test-stata.R.
haven_cannot_read <- c(
  file.path("stata", paste0(names(stata_twins), ".dta")),
  "sas/data_pandas/zero_variables.sas7bdat"
)

# Named vector of the Stata period unit ("w", "m", "q", "h" or "y") of each
# column of `path` with a %tw/%tm/%tq/%th/%ty format (also left-aligned).
stata_period_units <- function(path) {
  formats <- vapply(
    haven::read_dta(path, n_max = 0),
    haven_format,
    character(1)
  )
  formats[is.na(formats)] <- ""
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

# Replace every occurrence of the ASCII text `from` in the file at `path` with
# the bytes `to`, of the same length: to write text in encodings haven doesn't
# (e.g. Windows-1252 in a Stata 13 file, as Stata 13 itself did).
patch_file <- function(path, from, to) {
  bytes <- readBin(path, "raw", file.size(path))
  from <- charToRaw(from)
  stopifnot(length(to) == length(from))
  at <- seq_along(from) - 1L
  starts <- Filter(
    function(i) identical(bytes[i + at], from),
    which(bytes == from[[1L]])
  )
  stopifnot(length(starts) > 0L)
  for (i in starts) {
    bytes[i + at] <- to
  }
  writeBin(bytes, path)
}

# Write a Stata 13 (format 117) file whose text is in GBK, as Stata 13 wrote
# it on a Chinese system: the city, its variable label and a value label are
# "北京" (Beijing).
write_gbk_dta <- function(path) {
  df <- data.frame(
    city = "QQQQ",
    num = haven::labelled(c(1L, 2L), c(QQQQ = 1L))
  )
  attr(df$city, "label") <- "QQQQ"
  haven::write_dta(df, path, version = 13)
  patch_file(path, "QQQQ", as.raw(c(0xb1, 0xb1, 0xbe, 0xa9)))
}

# Overwrite the row count in the header of the SPSS file at `path` (-1: the
# writer didn't know it, as when the data is streamed).
set_sav_row_count <- function(path, n) {
  bytes <- readBin(path, "raw", file.size(path))
  bytes[81:84] <- writeBin(as.integer(n), raw(), size = 4, endian = "little")
  writeBin(bytes, path)
}
