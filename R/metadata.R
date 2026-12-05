#' Read the metadata of a SAS, Stata or SPSS file
#'
#' `read_readstat_metadata()` reads what a file says about its data (variable
#' labels, display formats, value labels, user-defined missing values) without
#' reading the data itself.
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
  file <- check_path(path)
  format <- resolve_format(format, path)
  catalog_file <- check_catalog_file(catalog_file, format)
  encoding <- check_encoding(encoding, format)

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
      cli::cli_abort("Can't read {.file {path}}.", parent = cnd)
    }
  )
}
