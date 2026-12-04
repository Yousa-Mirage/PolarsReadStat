#' Read SAS, Stata and SPSS files into a Polars DataFrame
#'
#' @description
#' Read data files from SAS (`.sas7bdat`, `.xpt`), Stata (`.dta`) and SPSS
#' (`.sav`, `.zsav`) into a Polars DataFrame, like \pkg{haven} reads them into
#' tibbles. You can read only some columns or a range of rows, and choose
#' whether labelled values come back as their labels or as the stored codes.
#'
#' `read_readstat()` will detect the format from the file extension, while
#' `read_dta()`, `read_sas()`, `read_xpt()` and `read_sav()` read the specified
#'  format.
#'
#' @details
#' ## Column types
#'
#' | Stored in the file | Polars type |
#' |---|---|
#' | Stata `byte` / `int` / `long` | `Int8` / `Int16` / `Int32` |
#' | Stata `float` / `double` | `Float32` / `Float64` |
#' | SAS and SPSS numbers | `Float64` |
#' | Strings, including Stata strLs | `String` |
#' | Dates: SAS date formats, Stata `%td`, SPSS date formats | `Date` |
#' | Stata `%tw`, `%tm`, `%tq`, `%th`, `%ty` | `Date`, the first day of the period |
#' | Datetimes: SAS datetime formats, Stata `%tc`/`%tC`, SPSS `DATETIME` | `Datetime` in UTC |
#' | Times of day: SAS time formats, Stata `%tc` displayed without a date, SPSS `TIME` | `Time` |
#' | SPSS `DTIME` | `Duration` |
#'
#' Datetimes are stored as clock times without a time zone. They are returned
#' in UTC, like \pkg{haven}, so the clock time stays the same whatever R's time
#' zone is. Their unit is milliseconds, or microseconds for SAS. Fractional
#' seconds are kept.
#'
#' In Stata files older than format 113, `long` -2147483648 is a valid value.
#' Polars keeps it, but it becomes `NA` when converted to an R integer vector,
#' because R uses that number for `NA_integer_`.
#'
#' ## Missing values
#'
#' All numeric missing values become null: system missing values, the extended
#' missing values `.a` to `.z` in Stata and `.A` to `.Z` and `._` in SAS, and
#' user-defined missing values and ranges in SPSS. The missing-value codes are
#' not returned.
#'
#' These formats have no missing value for strings and store an empty string
#' instead, so empty strings are read as null by default. Set
#' `empty_string_as_null = FALSE` to keep them as `""`, like \pkg{haven} does.
#' Strings of spaces are data and are always kept.
#'
#' ## Value labels
#'
#' With `value_labels = TRUE`, a column that has value labels becomes a
#' `String` column. Labelled values are replaced by their labels, and values
#' without a label are written out as text (`2` becomes `"2"`), like
#' [haven::as_factor()]. SAS keeps value labels in a separate catalog file
#' (`.sas7bcat`), which isn't read, so SAS columns always keep their codes.
#'
#' ## Deleted SAS rows
#'
#' Rows that SAS marked as deleted are dropped, as SAS itself does. \pkg{haven}
#' returns them.
#'
#' @param path Path to the file.
#' @param col_select Character vector of column names to read, in the order
#'   they should appear. `NULL` (default) reads all columns.
#' @param skip Number of rows to skip before reading.
#' @param n_max Maximum number of rows to read.
#' @param value_labels If `TRUE` (default), labelled values are returned as
#'   their labels; if `FALSE`, the stored codes are kept. See Details.
#' @param empty_string_as_null If `TRUE` (default), empty strings are read as
#'   null; if `FALSE`, they are kept as `""`. See Details.
#' @param threads Number of decoding threads. `NULL` (default) picks one per
#'   physical core.
#' @param format One of `"sas"`, `"xpt"`, `"stata"` or `"spss"`. `NULL`
#'   (default) detects it from the extension.
#' @returns A Polars DataFrame.
#' @export
read_readstat <- function(
  path,
  col_select = NULL,
  skip = 0,
  n_max = Inf,
  value_labels = TRUE,
  empty_string_as_null = TRUE,
  threads = NULL,
  format = NULL
) {
  path <- enc2utf8(normalizePath(path, mustWork = TRUE))
  check_count(skip, "skip")
  check_count(n_max, "n_max", allow_inf = TRUE)
  if (!is.null(col_select) && !is.character(col_select)) {
    stop("`col_select` must be a character vector or NULL.", call. = FALSE)
  }
  if (!is.null(threads)) {
    check_count(threads, "threads")
    threads <- as.integer(threads)
  }

  stream <- nanoarrow::nanoarrow_allocate_array_stream()
  readstat_to_arrow_stream(
    path,
    as.double(skip),
    isTRUE(value_labels),
    isTRUE(empty_string_as_null),
    nanoarrow::nanoarrow_pointer_addr_chr(stream),
    format = format,
    columns = col_select,
    n_max = if (is.infinite(n_max)) NULL else as.double(n_max),
    threads = threads
  )
  polars::as_polars_series(stream)$struct$unnest()
}

#' @rdname read_readstat
#' @export
read_dta <- function(path, ...) read_readstat(path, ..., format = "stata")

#' @rdname read_readstat
#' @export
read_sas <- function(path, ...) read_readstat(path, ..., format = "sas")

#' @rdname read_readstat
#' @export
read_xpt <- function(path, ...) read_readstat(path, ..., format = "xpt")

#' @rdname read_readstat
#' @param ... Passed on to `read_readstat()`.
#' @export
read_sav <- function(path, ...) read_readstat(path, ..., format = "spss")

check_count <- function(x, name, allow_inf = FALSE) {
  ok <- is.numeric(x) &&
    length(x) == 1L &&
    !is.na(x) &&
    x >= 0 &&
    (x == floor(x) || (allow_inf && is.infinite(x)))
  if (!ok) {
    stop(
      sprintf("`%s` must be a single non-negative whole number.", name),
      call. = FALSE
    )
  }
  invisible(x)
}
