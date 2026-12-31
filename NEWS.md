# PolarsReadStat 0.3.0

`polarsreadstat` now reads files with the
[`ferry`](https://ferry.yousa-mirage.com/) package, which its parser has moved
to, and has no Rust code of its own. Reading is faster, and the functions have
new names, which say that they return Polars DataFrames and don't conflict with
those of `haven` and `ferry`.

Breaking changes:

- The functions are renamed, and the old names are gone:

  | Old | New |
  |---|---|
  | `read_readstat()` | `read_data_polars()` |
  | `read_dta()`, `read_stata()` | `read_dta_polars()`, `read_stata_polars()` |
  | `read_sas()`, `read_xpt()` | `read_sas_polars()`, `read_xpt_polars()` |
  | `read_sav()`, `read_por()`, `read_spss()` | `read_sav_polars()`, `read_por_polars()`, `read_spss_polars()` |
  | `read_readstat_metadata()` | `read_metadata()` |

  Their arguments and defaults are the same, but those after `path` must be
  named, such as `col_select = "id"`. If you load `haven` or `ferry`, too,
  the old names still work, but are theirs, which return tibbles.
- `read_metadata()` and `read_dta_metadata()` etc. are the functions of `ferry`.
  They return `ferry_metadata` instead of `readstat_metadata` objects, with the
  same contents. Their arguments after `path` must be named, too.
- Warnings have the classes of `ferry`: `ferry_warning` and
  `ferry_warning_<problem>` instead of `polarsreadstat_warning` and
  `polarsreadstat_warning_<problem>`. `sas_encoding` is now
  `unsupported_encoding`. Errors about a file have the class `ferry_error`.
- Datetimes are always in microseconds; those of Stata and SPSS files were in
  milliseconds.
- Numeric and date columns in which only missing values have labels, such as
  `-99` for "refused", keep their type instead of becoming `String` columns.

Improvements:

- Files with many thousands of columns are read much faster and with less
  memory.
- Errors say what is wrong with a file or an argument, and suggest what to do.
- Times that Polars has no value for, such as times of day over 24 hours, are
  null with a warning; there was none.
- Stata `%tC` datetimes no longer count leap seconds, so they are the clock time.
- Blank rows at the end of a SAS transport file are kept, like haven.
- `n_max = Inf` reads all rows.
- The metadata has the number of rows of SAS transport files that record it
  (version 8).

# PolarsReadStat 0.2.2

- Reads warn when they can't be exact, once per kind of problem, where haven
  errors or reads silently (see "Warnings" in `?read_readstat`):
  - `invalid_text`: text with bytes that aren't valid in the file's encoding,
    read as U+FFFD, counted by column.
  - `sas_encoding`: a SAS file in an encoding that can't be decoded exactly
    (e.g. MacArabic, DOS code pages) or an unknown one, decoded as a similar
    encoding.
  - `column_text_out_of_range`: SAS column names, formats or labels that point
    past the file's column text, read from its last block.
  - `unreadable_catalog_blocks`: blocks of a SAS catalog that can't be read in
    full, so some value labels may be missing.
  - `corrupt_row_length`: compressed SAS rows that record a length longer than
    a row, read as SAS reads them (such files used to fail).
- SAS formats from `.sas7bdat` files end in a period (`$6.`, `DATE.`,
  `BEST12.`) like haven 2.6.1 reports them now.
- Invalid UTF-8 in SPSS strings becomes U+FFFD; the rest of the string is no
  longer dropped.
- A multi-byte character cut off at the end of a string (as writers leave
  one at the field's width) is dropped in every encoding, like haven; it was
  U+FFFD except in SPSS UTF-8 files.
- SAS files in the MacUkrainian encoding are decoded as such, not as MacRoman.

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
