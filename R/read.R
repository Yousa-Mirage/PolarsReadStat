#' Read SAS, Stata and SPSS files into a Polars DataFrame
#'
#' Parsing happens in Rust (via the `polars-readstat-rs` crate) on multiple
#' threads, and the result is handed to Polars through the Arrow C stream
#' interface. Row order always matches the file. Datetimes are returned in UTC,
#' like haven: the files store clock times without a time zone.
#'
#' `read_readstat()` detects the format from the file extension; the other
#' functions fix the format, which is useful for files with non-standard
#' extensions.
#'
#' @param path Path to the file.
#' @param col_select Character vector of column names to read, in the order
#'   they should appear. `NULL` (default) reads all columns. Unselected columns
#'   are never decoded.
#' @param skip Number of rows to skip before reading.
#' @param n_max Maximum number of rows to read.
#' @param value_labels If `TRUE` (default), columns with value labels are
#'   returned as strings holding the labels; if `FALSE`, the raw codes are kept.
#'   Ignored for SAS files, whose labels live in a separate catalog.
#' @param empty_string_as_null If `TRUE` (default), empty strings are read as
#'   null. SAS, Stata and SPSS have no missing value for strings and store an
#'   empty string instead, so null is usually what is meant. If `FALSE`, they
#'   are kept as `""`, like haven does.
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
