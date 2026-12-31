

<!-- README.md is generated from README.qmd. Please edit that file -->

# PolarsReadStat <img src="man/figures/logo.png" align="right" height="150" alt="polarsreadstat logo" />

<div align="center">

<!-- badges: start -->

[![GitHub
Stars](https://img.shields.io/github/stars/Yousa-Mirage/PolarsReadStat?style=social)](https://github.com/Yousa-Mirage/PolarsReadStat)
[![R-CMD-check](https://github.com/Yousa-Mirage/PolarsReadStat/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/Yousa-Mirage/PolarsReadStat/actions/workflows/R-CMD-check.yaml)
[![R-universe
version](https://yousa-mirage.r-universe.dev/polarsreadstat/badges/version)](https://yousa-mirage.r-universe.dev/polarsreadstat)
[![License:
MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

<!-- badges: end -->

</div>

`polarsreadstat` reads SAS, Stata and SPSS data files into
[Polars](https://github.com/pola-rs/r-polars) DataFrames, like
[`haven`](https://haven.tidyverse.org) reads them into tibbles. The
files are read by [`ferry`](https://ferry.yousa-mirage.com/), the
package to use if you want tibbles.

``` r
library(polarsreadstat)
#> Loading required package: polars

path <- system.file("examples", "iris.sav", package = "haven")
read_data_polars(path)
#> shape: (150, 5)
#> ┌──────────────┬─────────────┬──────────────┬─────────────┬───────────┐
#> │ Sepal.Length ┆ Sepal.Width ┆ Petal.Length ┆ Petal.Width ┆ Species   │
#> │ ---          ┆ ---         ┆ ---          ┆ ---         ┆ ---       │
#> │ f64          ┆ f64         ┆ f64          ┆ f64         ┆ str       │
#> ╞══════════════╪═════════════╪══════════════╪═════════════╪═══════════╡
#> │ 5.1          ┆ 3.5         ┆ 1.4          ┆ 0.2         ┆ setosa    │
#> │ 4.9          ┆ 3.0         ┆ 1.4          ┆ 0.2         ┆ setosa    │
#> │ 4.7          ┆ 3.2         ┆ 1.3          ┆ 0.2         ┆ setosa    │
#> │ 4.6          ┆ 3.1         ┆ 1.5          ┆ 0.2         ┆ setosa    │
#> │ 5.0          ┆ 3.6         ┆ 1.4          ┆ 0.2         ┆ setosa    │
#> │ …            ┆ …           ┆ …            ┆ …           ┆ …         │
#> │ 6.7          ┆ 3.0         ┆ 5.2          ┆ 2.3         ┆ virginica │
#> │ 6.3          ┆ 2.5         ┆ 5.0          ┆ 1.9         ┆ virginica │
#> │ 6.5          ┆ 3.0         ┆ 5.2          ┆ 2.0         ┆ virginica │
#> │ 6.2          ┆ 3.4         ┆ 5.4          ┆ 2.3         ┆ virginica │
#> │ 5.9          ┆ 3.0         ┆ 5.1          ┆ 1.8         ┆ virginica │
#> └──────────────┴─────────────┴──────────────┴─────────────┴───────────┘
```

## Features

- **Formats**: SAS (`.sas7bdat`, transport `.xpt` v5/v8), Stata (`.dta`
  formats 102 to 119) and SPSS (`.sav`, compressed `.zsav`, portable
  `.por`).
- **Reading only what you need**: a subset of columns (`col_select`) or
  a range of rows (`skip`, `n_max`).
- **Proper types**: dates, datetimes and times become Polars `Date`,
  `Datetime` (UTC) and `Time`, including Stata’s weekly to yearly
  periods and SPSS durations; Stata `byte`/`int`/`long` keep their
  integer widths.
- **Value labels** become text (`value_labels = TRUE`, the default) or
  keep their codes. Numbers of which only missing values have labels
  stay numbers. SAS value labels are read from a format catalog
  (`catalog_file`).
- **Missing values**: system and extended missing values (`.a`–`.z`) are
  null; SPSS user-defined missing values are null or kept (`user_na`). A
  column of codes tells which missing value each null was
  (`missing_codes`).
- **Text encodings**: SAS and SPSS files declare theirs; old Stata files
  (before Stata 14) can be read in any code page (`encoding`).
- **Metadata** without reading the data: variable labels, display
  formats, value labels, user-defined missing values, SPSS measures
  (`read_metadata()`).

## Installation

`polarsreadstat` is distributed through
[R-universe](https://yousa-mirage.r-universe.dev) and
[R-multiverse](https://community.r-multiverse.org), like `polars`.
R-universe and R-multiverse have binaries for Windows, macOS and Ubuntu.

``` r
install.packages(
  "polarsreadstat",
  repos = c(
    "https://yousa-mirage.r-universe.dev",
    "https://community.r-multiverse.org"
  )
)
```

You can also install from source with [pak](https://pak.r-lib.org/):

``` r
pak::pak("Yousa-Mirage/polarsreadstat")
```

`polarsreadstat` itself has no compiled code, but
[`ferry`](https://ferry.yousa-mirage.com/) and `polars`, which it needs,
are written in Rust: installing them from source requires a Rust
toolchain.

## Usage

`read_data_polars()` picks the reader from the file extension;
`read_dta_polars()`, `read_sas_polars()`, `read_xpt_polars()`,
`read_sav_polars()` and `read_por_polars()` read one format whatever the
extension. `read_stata_polars()` is the same as `read_dta_polars()`, and
`read_spss_polars()` reads `.sav`, `.zsav` and `.por` files. All names
end in `_polars`, so you can load `haven` or `ferry` too without
conflicts.

``` r
read_spss_polars(path)
#> shape: (150, 5)
#> ┌──────────────┬─────────────┬──────────────┬─────────────┬───────────┐
#> │ Sepal.Length ┆ Sepal.Width ┆ Petal.Length ┆ Petal.Width ┆ Species   │
#> │ ---          ┆ ---         ┆ ---          ┆ ---         ┆ ---       │
#> │ f64          ┆ f64         ┆ f64          ┆ f64         ┆ str       │
#> ╞══════════════╪═════════════╪══════════════╪═════════════╪═══════════╡
#> │ 5.1          ┆ 3.5         ┆ 1.4          ┆ 0.2         ┆ setosa    │
#> │ 4.9          ┆ 3.0         ┆ 1.4          ┆ 0.2         ┆ setosa    │
#> │ 4.7          ┆ 3.2         ┆ 1.3          ┆ 0.2         ┆ setosa    │
#> │ 4.6          ┆ 3.1         ┆ 1.5          ┆ 0.2         ┆ setosa    │
#> │ 5.0          ┆ 3.6         ┆ 1.4          ┆ 0.2         ┆ setosa    │
#> │ …            ┆ …           ┆ …            ┆ …           ┆ …         │
#> │ 6.7          ┆ 3.0         ┆ 5.2          ┆ 2.3         ┆ virginica │
#> │ 6.3          ┆ 2.5         ┆ 5.0          ┆ 1.9         ┆ virginica │
#> │ 6.5          ┆ 3.0         ┆ 5.2          ┆ 2.0         ┆ virginica │
#> │ 6.2          ┆ 3.4         ┆ 5.4          ┆ 2.3         ┆ virginica │
#> │ 5.9          ┆ 3.0         ┆ 5.1          ┆ 1.8         ┆ virginica │
#> └──────────────┴─────────────┴──────────────┴─────────────┴───────────┘
```

Labelled values come back as their labels. Set `value_labels = FALSE` to
keep the codes, and use `col_select`, `skip` and `n_max` to read part of
a file:

``` r
read_sav_polars(
  path,
  col_select = c("Species", "Petal.Width"),
  value_labels = FALSE,
  skip = 50,
  n_max = 3
)
#> shape: (3, 2)
#> ┌─────────┬─────────────┐
#> │ Species ┆ Petal.Width │
#> │ ---     ┆ ---         │
#> │ f64     ┆ f64         │
#> ╞═════════╪═════════════╡
#> │ 2.0     ┆ 1.4         │
#> │ 2.0     ┆ 1.5         │
#> │ 2.0     ┆ 1.5         │
#> └─────────┴─────────────┘
```

The result is a Polars DataFrame, so the whole Polars API applies:

``` r
read_data_polars(path)$group_by(
  "Species",
  .maintain_order = TRUE
)$agg(
  pl$col("Petal.Width")$mean()
)
#> shape: (3, 2)
#> ┌────────────┬─────────────┐
#> │ Species    ┆ Petal.Width │
#> │ ---        ┆ ---         │
#> │ str        ┆ f64         │
#> ╞════════════╪═════════════╡
#> │ setosa     ┆ 0.246       │
#> │ versicolor ┆ 1.326       │
#> │ virginica  ┆ 2.026       │
#> └────────────┴─────────────┘
```

[`tidypolars`](https://tidypolars.etiennebacher.com) provides a
dplyr-like interface to Polars and it works with `polarsreadstat`:

``` r
library(dplyr)
library(tidypolars)

read_data_polars(path) |>
  group_by(Species, maintain_order = TRUE) |>
  summarize(mean_petal_width = mean(Petal.Width))
#> shape: (3, 2)
#> ┌────────────┬──────────────────┐
#> │ Species    ┆ mean_petal_width │
#> │ ---        ┆ ---              │
#> │ str        ┆ f64              │
#> ╞════════════╪══════════════════╡
#> │ setosa     ┆ 0.246            │
#> │ versicolor ┆ 1.326            │
#> │ virginica  ┆ 2.026            │
#> └────────────┴──────────────────┘
```

Use `as.data.frame()` (or `tibble::as_tibble()`) to get an R data frame.

### Read Metadata

`read_metadata()` reads what the file says about its variables without
reading the data. Each reader has a metadata counterpart:
`read_dta_metadata()`, `read_sav_metadata()`, `read_spss_metadata()` and
so on. These are the functions of
[`ferry`](https://ferry.yousa-mirage.com/reference/read_metadata.html).

``` r
meta <- read_metadata(path)
meta
#> <ferry_metadata> SPSS file
#> Rows: 150
#> Encoding: UTF-8
#> Variables: 5, 1 with value labels, 0 with user-defined missing values
#> 
#>  name         type    format label
#>  Sepal.Length numeric F8.2   <NA> 
#>  Sepal.Width  numeric F8.2   <NA> 
#>  Petal.Length numeric F8.2   <NA> 
#>  Petal.Width  numeric F8.2   <NA> 
#>  Species      numeric F8.0   <NA>
```

`meta$variables` is a data frame with a row per variable, named after
it. Value labels and SPSS user-defined missing values are in named
lists:

``` r
meta$variables["Species", c("format", "measure")]
#>         format measure
#> Species   F8.0 nominal
meta$value_labels$Species
#>     setosa versicolor  virginica 
#>          1          2          3
```

### Format-specific options

For SAS, value labels live in a separate format catalog and you can
specify it with `catalog_file` to read.

``` r
read_sas_polars("data.sas7bdat", catalog_file = "formats.sas7bcat")
```

For SPSS, you can keep user-defined missing values (e.g. 99 = “refused”)
as values with `user_na = TRUE`.

``` r
read_sav_polars("survey.sav", user_na = TRUE)
```

Or keep them null and add a column `<name>_missing` with the code of
each missing value: the value itself in SPSS, `".a"` to `".z"` for
Stata’s special missing values and `".A"` to `".Z"` or `"._"` for SAS’s.

``` r
read_dta_polars("survey.dta", missing_codes = TRUE)
```

For Stata, files from before Stata 14 don’t record their text encoding
and are read as Windows-1252 by default, the same as in `haven`. For
files written elsewhere, e.g. on a Chinese system, you can specify it
with `encoding`.

``` r
read_dta_polars("old_chinese.dta", encoding = "GBK")
```

### Why there are no `scan_*()` functions

The Python package
[polars_readstat](https://github.com/jrothbaum/polars_readstat) has lazy
`scan_*()` functions. They are built on Python Polars’ IO plugins. But
`r-polars` has no such interface because Polars’ IO plugins rely on
Python callbacks, so one is unlikely to come (see
[r-polars#1402](https://github.com/pola-rs/r-polars/issues/1402)).

Without it, a `scan_*()` function in `polarsreadstat` could only read
the whole file and wrap it in a LazyFrame, which would look lazy while
giving none of the savings. Instead, the readers take the pushdown as
arguments: choose the columns with `col_select` and the rows with `skip`
and `n_max`, then call `$lazy()` on the result if you want a lazy query:

``` r
lf <- read_dta_polars("data.dta", col_select = c("id", "income"))$lazy()
lf$filter(pl$col("income") > 0)$collect()
```

## Differences from `haven`

`polarsreadstat` aims to read the same data as `haven`, and the tests
confirm this. The test files are 572 SAS, Stata and SPSS files, from
[polars_readstat](https://github.com/jrothbaum/polars_readstat/tree/master/crates/polars_readstat_rs/tests),
written by many programs and versions, from Stata 104 to 119 and from
32-bit SAS to compressed SPSS files.

After converting both into R data frames, 563 files read the identical
values column by column as `haven`. The other 9 differ only in the ways
listed below, and their tests check that the rest of the file still
matches. And the metadata of all files is the same too.

Where `polarsreadstat` and `haven` differ, it is on purpose:

|  | `haven` | `polarsreadstat` |
|----|----|----|
| Result | tibble | Polars DataFrame |
| Labelled values | `labelled` vectors (codes + labels) | labels as text, or codes |
| Stata `%tw`, `%tm`, `%tq`, `%th`, `%ty` | period counts | dates (start of the period) |
| SAS `MONNAME` formats | day counts | dates |
| Stata formats 102 and 103 | error | read |
| Stata `%tC` | off by the leap seconds | clock time |
| SAS files with no variables | error | empty DataFrame |
| Times of day over 24 hours | kept | null, with a warning |
| Empty strings | `""` | null (`empty_string_as_null = FALSE` keeps `""`) |

## Benchmark

Mean time of 3 runs in seconds to read whole files, as the first read of
an R session (loading the package isn’t timed), on Apple M5, with R
version 4.6.2 (2026-10-29), `polarsreadstat` 0.3.0, `ferry` 0.1.1,
`polars` 2.2.0 and `haven` 2.6.1:

| File | Size (MB) | Rows × columns | haven (s) | polarsreadstat (s) | Speedup |
|:---|---:|---:|---:|---:|---:|
| randhrs1992_2022v1.sav | 1026 | 45,234 × 19,880 | 66.40 | 4.01 | 17× |
| clinical.sas7bdat | 452 | 600,000 × 10 | 1.29 | 0.03 | 48× |
| clinical.xpt | 446 | 600,000 × 10 | 1.45 | 0.03 | 58× |
| clinical-binary.sas7bdat | 61 | 600,000 × 10 | 1.26 | 0.03 | 43× |
| clinical-char.sas7bdat | 57 | 600,000 × 10 | 1.28 | 0.03 | 43× |
| mixed.dta | 179 | 2,000,000 × 18 | 2.76 | 0.04 | 64× |
| mixed.sas7bdat | 260 | 2,000,000 × 18 | 2.70 | 0.06 | 43× |
| mixed.sav | 287 | 2,000,000 × 18 | 2.86 | 0.07 | 39× |
| mixed.xpt | 257 | 2,000,000 × 18 | 3.37 | 0.04 | 86× |
| mixed.zsav | 169 | 2,000,000 × 18 | 3.11 | 0.16 | 20× |
| strings.dta | 549 | 1,000,000 × 4 | 1.34 | 0.07 | 20× |
| strings.sas7bdat | 558 | 1,000,000 × 4 | 1.39 | 0.06 | 23× |
| strings.sav | 538 | 1,000,000 × 4 | 2.64 | 0.09 | 30× |
| wide.dta | 297 | 20,000 × 2,000 | 2.09 | 0.06 | 33× |
| wide.sas7bdat | 313 | 20,000 × 2,000 | 2.06 | 0.07 | 29× |
| wide.sav | 333 | 20,000 × 2,000 | 2.14 | 0.10 | 21× |

`polarsreadstat` is 17 to 86 times faster than `haven` at reading a file
into a DataFrame, and 6 to 67 times faster at reading 3 of its columns.
If you want an R data frame, read the file with
[`ferry`](https://ferry.yousa-mirage.com/): that is faster than
converting a Polars DataFrame.

`randhrs1992_2022v1` is a real survey with thousands of labelled
variables; the other files were written by `haven`. `mixed` is typical
survey data (numbers, integer codes, short strings, a date, a labelled
column); `wide` has 2,000 columns; `strings` has 3 long text columns;
`clinical` is like laboratory data of clinical trials, with short text
in wide columns. See [`bench/`](bench/) for how they were made and
timed.

A file with many labelled columns takes more memory than in R, as Polars
needs 16 bytes for each text value and R 8: up to 12 GB for
`randhrs1992_2022v1`, where `haven` needs 7 GB. If that is too much,
select the columns you need with `col_select`, or use
`value_labels = FALSE`.

## Acknowledgements

- [`ferry`](https://github.com/Yousa-Mirage/ferry) reads the files. Its
  parsers come from [Jon Rothbaum](https://github.com/jrothbaum)’s
  [`polars-readstat-rs`
  crate](https://crates.io/crates/polars-readstat-rs), a pure-Rust
  reimplementation of `ReadStat`, whose test files `polarsreadstat` uses
  too.
- [`ReadStat`](https://github.com/WizardMac/ReadStat) by Evan Miller,
  the C library behind `haven`, `pandas` and `pyreadstat`, documents
  these file formats.
- [`haven`](https://haven.tidyverse.org) defines the standard behavior
  of reading these files in R, and is what `polarsreadstat` is tested
  against.
- [`r-polars`](https://github.com/pola-rs/r-polars) and
  [`nanoarrow`](https://arrow.apache.org/nanoarrow/) receive the data.

The logo of `polarsreadstat` is inspired by the logos of `haven` and
[`tidypolars`](https://github.com/etiennebacher/tidypolars) and was made
with [`hexSticker`](https://github.com/GuangchuangYu/hexSticker).

## License

MIT.
