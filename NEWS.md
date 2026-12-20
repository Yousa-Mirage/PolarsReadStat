# PolarsReadStat (development version)

- SAS formats from `.sas7bdat` files end in a period (`$6.`, `DATE.`,
  `BEST12.`) like haven 2.6.1 reports them now.
- Compressed `.sas7bdat` files with a corrupt row length can now be read: the
  row is decoded as SAS does, instead of the read failing, with a warning
  (class `polarsreadstat_warning_corrupt_row_length`) naming the rows. All
  read warnings have the class `polarsreadstat_warning`.
- Invalid UTF-8 in SPSS strings becomes U+FFFD; the rest of the string is no
  longer dropped.
- New warnings when a read can't be exact (see "Warnings" in
  `?read_readstat`): text with bytes that aren't valid in the file's encoding
  (read as U+FFFD), SAS files in an encoding that can't be decoded exactly or
  an unknown one, SAS column names, formats or labels past the file's column
  text, and SAS catalog blocks that can't be read in full.
- SAS files in the MacUkrainian encoding are decoded as such, not as MacRoman.
- A multi-byte character cut off at the end of a string (as writers leave
  one at the field's width) is dropped in every encoding, like haven; it was
  U+FFFD except in SPSS UTF-8 files.

# PolarsReadStat 0.2.1

Add a logo.

The logo of `polarsreadstat` is inspired by the logos of `haven` and
[`tidypolars`](https://github.com/etiennebacher/tidypolars) and was made with
[`hexSticker`](https://github.com/GuangchuangYu/hexSticker).

# PolarsReadStat 0.2.0

- Load `polars` package when loading `polarsreadstat` package now.
- `read_readstat_metadata()` returns the labels of Stata and SAS special
  missing values in `missing_labels`, keyed by their codes (`".a"`, `".A"`).
- New `missing_codes` argument of the data readers: adds a `<name>_missing`
  column with the code of each special or user-defined missing value.

# PolarsReadStat 0.1.0

Initial release.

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
    - `read_spss()` (`read_sav()` for `.sav` and `.zsav`, `read_por()` for
      `.por`)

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
    - `read_spss_metadata()` (`read_sav_metadata()` for `.sav` and `.zsav`,
      `read_por_metadata()` for `.por`)
