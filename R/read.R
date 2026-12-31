#' Read SAS, Stata and SPSS files into a Polars DataFrame
#'
#' @description
#' Read a SAS, Stata or SPSS data file, or some of its columns and rows, into a
#' Polars DataFrame.
#'
#' `read_data_polars()` detects the format from the file extension. The other
#' functions read one format:
#'
#' * `read_dta_polars()` and `read_stata_polars()`: Stata (`.dta`).
#' * `read_sas_polars()`: SAS (`.sas7bdat`), and `read_xpt_polars()`: SAS
#'   transport files (`.xpt`).
#' * `read_sav_polars()`: SPSS (`.sav`, `.zsav`), and `read_por_polars()`: SPSS
#'   portable files (`.por`). `read_spss_polars()` reads all three.
#'
#' The files are read by the \pkg{ferry} package. To read them into tibbles, use
#' its [ferry::read_data()].
#'
#' @details
#' ## Column types
#'
#' | In the file | In Polars |
#' |---|---|
#' | Stata `byte`, `int`, `long` | `Int8`, `Int16`, `Int32` |
#' | Stata `long` in files older than format 113 | `Int64` |
#' | Stata `float` | `Float32` |
#' | Other numbers | `Float64` |
#' | Strings | `String` |
#' | Dates | `Date` |
#' | Stata weeks, months, quarters, half-years and years | `Date` of the first day |
#' | Datetimes | `Datetime` in UTC |
#' | Times of day | `Time` |
#' | SPSS durations (`DTIME`) | `Duration` |
#'
#' Times are in microseconds. Those that Polars has no value for, such as a time
#' of day of more than 24 hours, are null, with a warning.
#'
#' Polars columns can't have the label of their variable. For labels, display
#' formats and other metadata, use [read_metadata()].
#'
#' ## Value labels
#'
#' By default, labelled values are replaced by their labels, which makes the
#' column a `String` column. Values without a label become text: `2` becomes
#' `"2"`. Use `value_labels = FALSE` to get the stored values instead.
#'
#' Numbers and dates of which only missing values have labels, such as `-99` for
#' "refused", keep their type, as these values are read as null. With
#' `user_na = TRUE`, the user-defined ones of SPSS are kept, so such a column
#' becomes a `String` column, too.
#'
#' SAS stores value labels in a separate file, a format catalog. To use them,
#' pass its path as `catalog_file`.
#'
#' ## Missing values
#'
#' All missing values are read as null, including the special ones of Stata
#' (`.a` to `.z`) and SAS (`.A` to `.Z`, `._`) and the user-defined ones of SPSS.
#' There are two ways to tell them apart:
#'
#' * `missing_codes = TRUE` adds a column `<name>_missing` after each column that
#'   can have such values. It has their codes, such as `".a"`, or `"-99"` in
#'   SPSS.
#' * `user_na = TRUE` keeps the user-defined missing values of SPSS as values.
#'
#' Empty strings are also read as null, as the files have no other missing value
#' for strings, unless they have a value label. Use
#' `empty_string_as_null = FALSE` to keep them.
#'
#' ## Problems with a file
#'
#' If a file is damaged or has invalid text, you get what can be read, with a
#' warning of class `ferry_warning`, or an error of class `ferry_error`. The
#' article [Details and edge
#' cases](https://ferry.yousa-mirage.com/articles/details.html) of \pkg{ferry}
#' lists the warnings, and explains how rarer kinds of data are read.
#'
#' @param path Path to the file.
#' @param ... The arguments after `path` must be named, such as `n_max = 10`.
#'   In `read_data_polars()`, `...` must be empty; the functions for one format
#'   take the other arguments of `read_data_polars()` here.
#' @param col_select A character vector of the names of the columns to read, in
#'   the order you want them. `NULL` (default) reads all columns.
#' @param skip Number of rows to skip before reading.
#' @param n_max Maximum number of rows to read. `NULL` (default) or `Inf` reads
#'   all rows.
#' @param value_labels If `TRUE` (default), replace labelled values by their
#'   labels; if `FALSE`, keep the stored values.
#' @param empty_string_as_null If `TRUE` (default), read empty strings as null,
#'   unless they are replaced by a value label; if `FALSE`, keep them as `""`.
#' @param user_na ***Only for SPSS files.*** If `TRUE`, keep user-defined missing
#'   values as values; if `FALSE` (default), read them as null.
#' @param missing_codes ***Not for SAS transport and SPSS portable files.***
#'   If `TRUE`, add a column with the codes of the missing values after each
#'   column that can have special or user-defined ones; or a character vector of
#'   the names of the columns to do this for. The default is `FALSE`. Can't be
#'   combined with `user_na = TRUE`.
#' @param catalog_file ***Only for SAS files.*** Path to the SAS format catalog
#'   (`.sas7bcat`) that has the value labels of the file. The default, `NULL`,
#'   is to read no value labels.
#' @param encoding ***Only for Stata files.*** The encoding of the file's text,
#'   such as `"GBK"`, `"Shift_JIS"` or `"UTF-8"`. Files from before Stata 14
#'   don't record it, so set this if their text comes out wrong. `NULL`
#'   (default) means Windows-1252 for these files, and UTF-8 for newer ones.
#' @param threads Number of threads to use. `NULL` (default) uses one for each
#'   physical core.
#' @param format The format of the file: `"sas"`, `"xpt"`, `"stata"`, `"spss"`
#'   (`.sav`, `.zsav`) or `"por"`. `NULL` (default) detects it from the file
#'   extension.
#' @returns A Polars DataFrame.
#' @examples
#' path <- system.file("examples", "iris.sav", package = "haven")
#' if (nzchar(path)) {
#'   read_data_polars(path)
#'
#'   read_sav_polars(
#'     path,
#'     col_select = c("Species", "Petal.Width"),
#'     value_labels = FALSE,
#'     n_max = 3
#'   )
#' }
#' @export
read_data_polars <- function(
  path,
  ...,
  col_select = NULL,
  skip = 0,
  n_max = NULL,
  value_labels = TRUE,
  empty_string_as_null = TRUE,
  user_na = FALSE,
  missing_codes = FALSE,
  catalog_file = NULL,
  encoding = NULL,
  threads = NULL,
  format = NULL
) {
  read_impl(
    path,
    ...,
    col_select = col_select,
    skip = skip,
    n_max = n_max,
    value_labels = value_labels,
    empty_string_as_null = empty_string_as_null,
    user_na = user_na,
    missing_codes = missing_codes,
    catalog_file = catalog_file,
    encoding = encoding,
    threads = threads,
    format = format
  )
}

#' @rdname read_data_polars
#' @export
read_dta_polars <- function(path, ...) read_impl(path, ..., format = "stata")

#' @rdname read_data_polars
#' @export
read_sas_polars <- function(path, ...) read_impl(path, ..., format = "sas")

#' @rdname read_data_polars
#' @export
read_xpt_polars <- function(path, ...) read_impl(path, ..., format = "xpt")

#' @rdname read_data_polars
#' @export
read_sav_polars <- function(path, ...) read_impl(path, ..., format = "spss")

#' @rdname read_data_polars
#' @export
read_por_polars <- function(path, ...) read_impl(path, ..., format = "por")

#' @rdname read_data_polars
#' @export
read_stata_polars <- function(path, ...) read_impl(path, ..., format = "stata")

#' @rdname read_data_polars
#' @export
read_spss_polars <- function(path, ...) {
  # `spss_format()` is evaluated by ferry, after it has checked `path`.
  read_impl(path, ..., format = spss_format(path))
}

# Shared body of the exported readers: ferry reads the file, and checks the
# arguments that it calls the same. `call` is the exported function the user
# called, so errors and warnings name it.
read_impl <- function(
  path,
  ...,
  col_select = NULL,
  skip = 0,
  n_max = NULL,
  value_labels = TRUE,
  empty_string_as_null = TRUE,
  user_na = FALSE,
  missing_codes = FALSE,
  catalog_file = NULL,
  encoding = NULL,
  threads = NULL,
  format = NULL,
  call = rlang::caller_env()
) {
  rlang::check_dots_empty(call = call)

  check_col_select(col_select, call = call)
  check_bool(empty_string_as_null, call = call)

  # ferry takes a tidyselect expression: `c("a", "b")` for these names.
  columns <- if (!is.null(col_select)) {
    rlang::call2("c", !!!unname(col_select))
  }

  stream <- ferry::read_data_arrow(
    path,
    col_select = !!columns,
    skip = skip,
    n_max = n_max,
    value_labels = value_labels,
    empty_as_na = empty_string_as_null,
    user_na = user_na,
    missing_codes = missing_codes,
    catalog_file = catalog_file,
    encoding = encoding,
    threads = threads,
    format = format,
    call = call
  )
  polars::as_polars_df(stream)
}

# ferry only suggests nanoarrow, which `ferry::read_data_arrow()` needs.
#' @importFrom ferry read_data_arrow
#' @importFrom nanoarrow nanoarrow_allocate_array_stream
#' @importFrom polars as_polars_df
NULL
