#' Read the metadata of a SAS, Stata or SPSS file
#'
#' `read_readstat_metadata()` reads what a file says about its data (variable
#' labels, display formats, value labels, user-defined missing values) without
#' reading the data itself, with [ferry::read_metadata()].
#'
#' `read_readstat_metadata()` will detect the format from the file extension,
#' while `read_dta_metadata()`, `read_sas_metadata()`, `read_xpt_metadata()`,
#' `read_sav_metadata()` and `read_por_metadata()` read the specified format.
#'
#' @inheritParams read_readstat
#' @param catalog_file ***Only for SAS files.*** Path to a SAS format catalog
#'   (`.sas7bcat`) holding the value labels of a SAS data file, or `NULL`
#'   (default). With it, `value_labels` lists the labels of the columns whose
#'   display format the catalog defines.
#' @param encoding ***Only for Stata files.*** The text encoding of a Stata file,
#'   or `NULL` (default), as for [read_readstat()].
#' @returns A `readstat_metadata` object, which is also a `ferry_metadata` one: a
#'   list with
#'
#'   * `format`: the file format, as for the `format` argument.
#'   * `n_rows`: the number of rows [read_readstat()] returns (for SAS, rows
#'     marked as deleted aren't counted), or `NA` if the file doesn't record it
#'     (SPSS portable and some SAS transport files). For SPSS files whose header
#'     doesn't record it, the rows are counted, which reads the whole file.
#'   * `label`: the label of the whole dataset, or `NA`.
#'   * `encoding`: the character encoding the file's text is read in (for
#'     Stata, `encoding` or the format's default), or `NA` if unknown (SAS
#'     transport and SPSS portable files).
#'   * `variables`: a data frame with one row per variable, named after it:
#'     `name`, `label`, display `format`, `type` (`"numeric"` or
#'     `"character"`), and for SPSS `measure`, `display_width` and
#'     `alignment`. Values a file doesn't have are `NA`.
#'   * `value_labels`: a named list with an element per variable that has value
#'     labels: its labelled values, named by their labels, like the `"labels"`
#'     attribute of \pkg{haven}. Values are numbers for numeric variables and
#'     strings for character ones.
#'   * `missing_labels`: a named list with an element per Stata or SAS variable
#'     whose missing values have labels: their codes (`"."`, and `".a"` to
#'     `".z"` in Stata, `".A"` to `".Z"` and `"._"` in SAS), named by their
#'     labels. \pkg{haven} keeps these in `"labels"` too, on tagged `NA`s.
#'   * `na_values`, `na_range`: named lists with an element per SPSS variable
#'     that has user-defined missing values: its discrete missing values, and
#'     its missing range as `c(low, high)` (`-Inf` and `Inf` for `LO` and
#'     `HI`), like the attributes of the same names in \pkg{haven}.
#' @examples
#' path <- system.file("examples", "iris.sav", package = "haven")
#' if (nzchar(path)) {
#'   meta <- read_readstat_metadata(path)
#'   meta
#'   meta$variables["Species", "label"]
#'   meta$value_labels$Species
#' }
#' @export
read_readstat_metadata <- function(
  path,
  format = NULL,
  catalog_file = NULL,
  encoding = NULL
) {
  metadata_impl(
    path,
    format = format,
    catalog_file = catalog_file,
    encoding = encoding
  )
}

#' @rdname read_readstat_metadata
#' @param ... Passed on to `read_readstat_metadata()`.
#' @export
read_dta_metadata <- function(path, ...) {
  metadata_impl(path, ..., format = "stata")
}

#' @rdname read_readstat_metadata
#' @param ... Passed on to `read_readstat_metadata()`.
#' @export
read_sas_metadata <- function(path, ...) {
  metadata_impl(path, ..., format = "sas")
}

#' @rdname read_readstat_metadata
#' @param ... Passed on to `read_readstat_metadata()`.
#' @export
read_xpt_metadata <- function(path, ...) {
  metadata_impl(path, ..., format = "xpt")
}

#' @rdname read_readstat_metadata
#' @param ... Passed on to `read_readstat_metadata()`.
#' @export
read_sav_metadata <- function(path, ...) {
  metadata_impl(path, ..., format = "spss")
}

#' @rdname read_readstat_metadata
#' @param ... Passed on to `read_readstat_metadata()`.
#' @export
read_por_metadata <- function(path, ...) {
  metadata_impl(path, ..., format = "por")
}

#' @rdname read_readstat_metadata
#' @param ... Passed on to `read_readstat_metadata()`.
#' @export
read_stata_metadata <- function(path, ...) {
  metadata_impl(path, ..., format = "stata")
}

#' @rdname read_readstat_metadata
#' @param ... Passed on to `read_readstat_metadata()`.
#' @export
read_spss_metadata <- function(path, ...) {
  # As in `read_spss()`.
  metadata_impl(path, ..., format = spss_format(path, "_metadata"))
}

# Shared body of the exported metadata readers. `call` is the exported function
# the user called. `ferry::read_metadata()` can't be told it, so its errors and
# warnings are raised again as coming from there.
metadata_impl <- function(
  path,
  format = NULL,
  catalog_file = NULL,
  encoding = NULL,
  call = rlang::caller_env()
) {
  signal_from_call <- function(cnd) {
    cnd$call <- rlang::error_call(call)
    rlang::cnd_signal(cnd)
  }
  meta <- rlang::try_fetch(
    ferry::read_metadata(
      path,
      format = format,
      catalog_file = catalog_file,
      encoding = encoding
    ),
    error = signal_from_call,
    ferry_warning = function(cnd) {
      signal_from_call(cnd)
      rlang::cnd_muffle(cnd)
    }
  )
  # The class this package had before it used ferry. ferry's print method
  # still applies.
  class(meta) <- c("readstat_metadata", class(meta))
  meta
}
