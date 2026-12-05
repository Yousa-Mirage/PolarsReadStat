#' Read the metadata of a SAS, Stata or SPSS file
#'
#' `read_readstat_metadata()` reads what a file says about its data (variable
#' labels, display formats, value labels, user-defined missing values) without
#' reading the data itself.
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
#' @returns A list with:
#'
#'   * `format`: the file format, as for the `format` argument.
#'   * `n_rows`: the number of rows [read_readstat()] returns (for SAS, rows
#'     marked as deleted aren't counted), or `NA` if the file doesn't record it
#'     (SAS transport and SPSS portable files). For SPSS files whose header
#'     doesn't record it, the rows are counted, which reads the whole file.
#'   * `label`: the label of the whole dataset, or `NA`.
#'   * `encoding`: the character encoding the file's text is read in (for
#'     Stata, `encoding` or the format's default), or `NA` if unknown (SAS
#'     transport and SPSS portable files).
#'   * `variables`: a Polars DataFrame with one row per variable: `name`,
#'     `label`, display `format`, and for SPSS the user-defined missing values
#'     (`missing_values`, `missing_range_low`, `missing_range_high`), `measure`,
#'     `display_width` and `alignment`. Values a file doesn't have are null.
#'   * `value_labels`: a Polars DataFrame with one row per labelled value:
#'     `variable`, `value` (as text; Stata's missing values as `"."`, `".a"`,
#'     ...) and `label`.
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
  check_path(path)
  metadata_impl(path, ..., format = spss_format(path, suffix = "_metadata"))
}

# Shared body of the exported metadata readers. `call` is the exported
# function the user called, so errors name it.
metadata_impl <- function(
  path,
  format = NULL,
  catalog_file = NULL,
  encoding = NULL,
  call = rlang::caller_env()
) {
  file <- check_path(path, call = call)
  format <- resolve_format(format, path, suffix = "_metadata", call = call)
  catalog_file <- check_catalog_file(catalog_file, format, call = call)
  encoding <- check_encoding(encoding, format, call = call)

  variables <- nanoarrow::nanoarrow_allocate_array_stream()
  value_labels <- nanoarrow::nanoarrow_allocate_array_stream()

  rlang::try_fetch(
    {
      fields <- readstat_metadata(
        file,
        format,
        nanoarrow::nanoarrow_pointer_addr_chr(variables),
        nanoarrow::nanoarrow_pointer_addr_chr(value_labels),
        catalog_file,
        encoding
      )
      c(
        list(format = format),
        fields,
        list(
          variables = polars::as_polars_series(variables)$struct$unnest(),
          value_labels = polars::as_polars_series(value_labels)$struct$unnest()
        )
      )
    },
    error = function(cnd) {
      cli::cli_abort("Can't read {.file {path}}.", parent = cnd, call = call)
    }
  )
}
