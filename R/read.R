#' Read SAS, Stata and SPSS files into a Polars DataFrame
#'
#' @description
#' Read data files from SAS (`.sas7bdat`, `.xpt`), Stata (`.dta`) and SPSS
#' (`.sav`, `.zsav`, `.por`) into a Polars DataFrame, like \pkg{haven} reads
#' them into tibbles. You can read only some columns or a range of rows, and
#' choose whether labelled values come back as their labels or as the stored
#' codes.
#'
#' `read_readstat()` will detect the format from the file extension, while
#' `read_dta()`, `read_sas()`, `read_xpt()`, `read_sav()` and `read_por()` read
#' the specified format.
#'
#' @details
#' ## Column types
#'
#' | Stored in the file | Polars type |
#' |---|---|
#' | Stata `byte` / `int` / `long` | `Int8` / `Int16` / `Int32` |
#' | Stata `long` in files older than format 113 | `Int64` |
#' | Stata `float` / `double` | `Float32` / `Float64` |
#' | SAS and SPSS numbers | `Float64` |
#' | Strings, including Stata strLs | `String` |
#' | Dates: SAS date formats, Stata `%td`, SPSS date formats | `Date` |
#' | Stata `%tw`, `%tm`, `%tq`, `%th`, `%ty` | `Date`, the first day of the period |
#' | Datetimes: SAS datetime formats, Stata `%tc`/`%tC`, SPSS `DATETIME` | `Datetime` in UTC |
#' | Times of day: SAS time formats, SPSS `TIME` | `Time` |
#' | SPSS `DTIME` | `Duration` |
#'
#' Datetimes are stored as clock times without a time zone. They are returned
#' in UTC, like \pkg{haven}, so the clock time stays the same whatever R's time
#' zone is. Their unit is milliseconds, or microseconds for SAS. Fractional
#' seconds are kept. A Stata `%tc` column is a datetime even when its display
#' format shows only the time of day.
#'
#' In Stata files older than format 113, `long` -2147483648 is a valid value,
#' not a missing one. R uses that number for `NA_integer_`, so these columns
#' are `Int64`, which keeps the value when converted to R.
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
#' @param n_max Maximum number of rows to read. `NULL` (default) reads all
#'   rows.
#' @param value_labels If `TRUE` (default), labelled values are returned as
#'   their labels; if `FALSE`, the stored codes are kept. See Details.
#' @param empty_string_as_null If `TRUE` (default), empty strings are read as
#'   null; if `FALSE`, they are kept as `""`. See Details.
#' @param threads Number of decoding threads. `NULL` (default) picks one per
#'   physical core.
#' @param format One of `"sas"`, `"xpt"`, `"stata"`, `"spss"` (`.sav`, `.zsav`)
#'   or `"por"` (SPSS portable). `NULL` (default) detects it from the
#'   extension.
#' @returns A Polars DataFrame.
#' @export
read_readstat <- function(
  path,
  col_select = NULL,
  skip = 0,
  n_max = NULL,
  value_labels = TRUE,
  empty_string_as_null = TRUE,
  threads = NULL,
  format = NULL
) {
  read_impl(
    path,
    col_select = col_select,
    skip = skip,
    n_max = n_max,
    value_labels = value_labels,
    empty_string_as_null = empty_string_as_null,
    threads = threads,
    format = format
  )
}

#' @rdname read_readstat
#' @param ... Passed on to `read_readstat()`.
#' @export
read_dta <- function(path, ...) read_impl(path, ..., format = "stata")

#' @rdname read_readstat
#' @param ... Passed on to `read_readstat()`.
#' @export
read_sas <- function(path, ...) read_impl(path, ..., format = "sas")

#' @rdname read_readstat
#' @param ... Passed on to `read_readstat()`.
#' @export
read_xpt <- function(path, ...) read_impl(path, ..., format = "xpt")

#' @rdname read_readstat
#' @param ... Passed on to `read_readstat()`.
#' @export
read_sav <- function(path, ...) read_impl(path, ..., format = "spss")

#' @rdname read_readstat
#' @param ... Passed on to `read_readstat()`.
#' @export
read_por <- function(path, ...) read_impl(path, ..., format = "por")

# Shared body of the exported readers. `call` is the exported function the
# user called, so errors name it.
read_impl <- function(
  path,
  col_select = NULL,
  skip = 0,
  n_max = NULL,
  value_labels = TRUE,
  empty_string_as_null = TRUE,
  threads = NULL,
  format = NULL,
  call = rlang::caller_env()
) {
  file <- check_path(path, call = call)

  check_col_select(col_select, call = call)
  check_whole_number(skip, call = call)
  if (!is.null(n_max)) {
    check_whole_number(n_max, call = call)
  }
  check_bool(value_labels, call = call)
  check_bool(empty_string_as_null, call = call)
  if (!is.null(threads)) {
    check_whole_number(threads, min = 1, call = call)
  }
  format <- resolve_format(format, path, call = call)

  stream <- nanoarrow::nanoarrow_allocate_array_stream()
  rlang::try_fetch(
    {
      readstat_to_arrow_stream(
        nanoarrow::nanoarrow_pointer_addr_chr(stream),
        file,
        as.double(skip),
        value_labels,
        empty_string_as_null,
        format,
        columns = col_select,
        n_max = if (is.null(n_max)) NULL else as.double(n_max),
        threads = if (is.null(threads)) NULL else as.double(threads)
      )
      polars::as_polars_series(stream)$struct$unnest()
    },
    error = function(cnd) {
      cli::cli_abort("Can't read {.file {path}}.", parent = cnd, call = call)
    }
  )
}
