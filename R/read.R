#' Read SAS, Stata and SPSS files into a Polars DataFrame
#'
#' @description
#' Read data files from SAS (`.sas7bdat`, `.xpt`), Stata (`.dta`) and SPSS
#' (`.sav`, `.zsav`, `.por`) into a Polars DataFrame, like \pkg{haven} reads
#' them into tibbles. You can read only some columns or a range of rows, and
#' choose whether labelled values come back as their labels or as the stored
#' codes.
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
#' The files are read by the \pkg{ferry} package: these functions are like its
#' [ferry::read_data()] and `read_dta()` etc., with a Polars DataFrame instead of
#' a tibble as the result.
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
#' zone is. Their unit is microseconds. A Stata `%tc` column is a datetime even
#' when its display format shows only the time of day. Stata's `%tC` datetimes
#' count leap seconds, which are left out, as Stata's `cofC()` does.
#'
#' A `Time` can only be from 0 to 24 hours. Others, which SAS and SPSS files can
#' have, become null, with a warning.
#'
#' In Stata files older than format 113, `long` -2147483648 is a valid value,
#' not a missing one. R uses that number for `NA_integer_`, so these columns
#' are `Int64`, which keeps the value when converted to R.
#'
#' ## Missing values
#'
#' Numeric missing values become null: system missing values, and the
#' special missing values `.a` to `.z` in Stata and `.A` to `.Z` and `._` in
#' SAS.
#'
#' SPSS user-defined missing values (discrete values and ranges, for numbers
#' and strings) also become null by default. Set `user_na = TRUE` to keep them
#' as values, like `haven::read_sav(user_na = TRUE)`; with `value_labels =
#' TRUE`, a kept missing value that has a label becomes its label.
#'
#' Set `missing_codes` to also learn which missing value each null was. Each
#' column it names gets a `String` column `<name>_missing` right after it,
#' holding the code of each special or user-defined missing value: `".a"` in
#' Stata, `".A"` in SAS, and the value itself in SPSS (e.g. `"-99"`). It is
#' null where the value isn't missing or is a system missing value. This is
#' what \pkg{haven} keeps in tagged `NA`s (Stata, SAS) and with `user_na =
#' TRUE` (SPSS). [ferry::read_metadata()] lists each variable's missing
#' values and the labels of their codes (`missing_labels` for Stata and SAS,
#' `value_labels` for SPSS).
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
#' [haven::as_factor()].
#'
#' Numbers and dates of which only missing values have labels, such as `-99` for
#' "refused", keep their type, as these values are read as null. With `user_na =
#' TRUE`, the user-defined ones of SPSS are kept, so such a column becomes a
#' `String` column, too.
#'
#' SAS keeps value labels in a separate format catalog (`.sas7bcat`). Pass it
#' as `catalog_file` to label SAS columns: a column is labelled when the
#' catalog has a format of the same name as the column's display format, as in
#' [haven::read_sas()]. Without a catalog, SAS columns keep their codes.
#'
#' ## Text encoding
#'
#' Text is returned as UTF-8. SAS and SPSS files, and Stata files from Stata 14
#' on (format 118 and later), record their encoding. Older Stata files don't:
#' they hold text in the code page of the system that wrote them, read as
#' Windows-1252 (Latin-1, the code page of Western Windows systems) as in
#' \pkg{haven}, ReadStat and pandas. For a file written elsewhere, e.g. on a
#' Chinese or Japanese system, set `encoding` to its code page (`"GBK"`,
#' `"Big5"`, `"Shift_JIS"`, ...). Some programs write UTF-8 into old formats
#' (e.g. `haven::write_dta(version = 13)`): if accented letters come out as
#' pairs of odd characters, use `encoding = "UTF-8"`. Bytes that aren't valid
#' in the encoding become the replacement character (U+FFFD), with a warning.
#'
#' ## Deleted SAS rows
#'
#' Rows that SAS marked as deleted are dropped, as SAS itself (and
#' \pkg{haven}) does.
#'
#' ## Warnings and errors
#'
#' Where a file is damaged or can't be read exactly, what can be read is
#' returned, with one warning per kind of problem. The warnings and errors are
#' those of \pkg{ferry}: all warnings have the class `ferry_warning`, and one
#' naming the problem, such as `ferry_warning_invalid_text`; errors about a file
#' have the class `ferry_error`. The article
#' [Details and edge cases](https://ferry.yousa-mirage.com/articles/details.html)
#' of \pkg{ferry} lists them. Reading into Polars has one more:
#' `ferry_warning_times_out_of_range`, for times that Polars has no value for.
#'
#' @param path Path to the file.
#' @param ... The arguments after `path` must be named, such as `n_max = 10`.
#'   In `read_data_polars()`, `...` must be empty; the functions for one format
#'   take the other arguments of `read_data_polars()` here.
#' @param col_select Character vector of column names to read, in the order
#'   they should appear. `NULL` (default) reads all columns.
#' @param skip Number of rows to skip before reading.
#' @param n_max Maximum number of rows to read. `NULL` (default) or `Inf`
#'   reads all rows.
#' @param value_labels If `TRUE` (default), labelled values are returned as
#'   their labels; if `FALSE`, the stored codes are kept. See Details.
#' @param empty_string_as_null If `TRUE` (default), empty strings are read as
#'   null; if `FALSE`, they are kept as `""`. See Details.
#' @param user_na ***Only for SPSS files.*** If `TRUE`, SPSS user-defined
#'   missing values are kept as values; if `FALSE` (default), they are read as
#'   null. See Details.
#' @param missing_codes ***Not for SAS transport and SPSS portable files.***
#'   `TRUE` to add a column of missing value codes after each column that can
#'   have special or user-defined missing values (numeric Stata and SAS
#'   columns, SPSS columns with user-defined missing values), a character
#'   vector of column names to add one after those columns only, or `FALSE`
#'   (default) for none. Can't be used with `user_na = TRUE`. See Details.
#' @param catalog_file ***Only for SAS files.*** Path to a SAS format catalog
#'   (`.sas7bcat`) holding the value labels of a SAS data file, or `NULL`
#'   (default). See Details.
#' @param encoding ***Only for Stata files.*** The text encoding of a Stata
#'   file, as a label such as `"latin1"`, `"GBK"` or `"UTF-8"`, or `NULL`
#'   (default) to use the format's: UTF-8 from Stata 14 on, Windows-1252
#'   before. See Details.
#' @param threads Number of decoding threads. `NULL` (default) picks one per
#'   physical core.
#' @param format One of `"sas"`, `"xpt"`, `"stata"`, `"spss"` (`.sav`, `.zsav`)
#'   or `"por"` (SPSS portable). `NULL` (default) detects it from the
#'   extension.
#' @returns A Polars DataFrame.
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
