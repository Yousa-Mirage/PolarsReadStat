# polarsreadstat 0.0.0.9000

First development version.

* `read_readstat()`, with `read_dta()`, `read_sas()`, `read_xpt()`,
  `read_sav()`, `read_por()` and haven's aliases `read_stata()` and
  `read_spss()`, reads SAS (`.sas7bdat`, `.xpt`), Stata
  (`.dta`, formats 102 to 119) and SPSS (`.sav`, `.zsav`, `.por`) files into
  Polars DataFrames, decoding on several threads. Columns (`col_select`) and
  rows (`skip`, `n_max`) can be read selectively.

* Value labels are returned as text (`value_labels = TRUE`) or as the stored
  codes. SAS value labels are read from a format catalog (`catalog_file`).

* SPSS user-defined missing values are read as null, or kept with
  `user_na = TRUE`.

* Stata files from before Stata 14, which don't record their text encoding,
  can be read in any code page with `encoding`.

* `read_readstat_metadata()`, with a counterpart for each reader
  (`read_dta_metadata()`, `read_sav_metadata()`, ...), reads a file's
  metadata without its data: a data frame of the variables (labels, display
  formats, types, SPSS display settings), and each variable's value labels and
  SPSS user-defined missing values, as `haven` holds them in its `labels`,
  `na_values` and `na_range` attributes.
