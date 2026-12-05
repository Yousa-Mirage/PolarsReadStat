# polarsreadstat 0.0.0.9000

First development version.

- **Multi-threaded data readers** : read SAS (`.sas7bdat`, `.xpt`), Stata
  (`.dta`, formats 102–119), and SPSS (`.sav`, `.zsav`, `.por`) files into
  Polars DataFrames. Supports selective column loading (`col_select`) and row
  slicing (`skip`, `n_max`).
  - The general function `read_readstat()`
  - Format-specific wrappers:
    - `read_dta()`
    - `read_sas()`
    - `read_xpt()`
    - `read_sav()`
    - `read_por()`
  - Haven-compatible aliases:
    - `read_stata()` (alias for `read_dta()`)
    - `read_spss()` (alias for `read_sav()`, `read_por()`, and `read_zsav()`)

- **Metadata readers** : extract metadata without reading row data, returning
  a variable summary data frame (labels, display formats, types, and SPSS
  display settings) along with value labels and SPSS user-defined missing
  values formatted to match `haven`'s `labels`, `na_values`, and `na_range`
  attributes.
  - The general function `read_readstat_metadata()`
  - Format-specific wrappers:
    - `read_dta_metadata()`
    - `read_sas_metadata()`
    - `read_xpt_metadata()`
    - `read_sav_metadata()`
    - `read_por_metadata()`
  - Haven-compatible aliases:
    - `read_stata_metadata()` (alias for `read_dta_metadata()`)
    - `read_spss_metadata()` (alias for `read_sav_metadata()`,
      `read_por_metadata()`, and `read_zsav_metadata()`)
