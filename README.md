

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
[Polars](https://github.com/pola-rs/r-polars) DataFrames, typically
**more than 10 times faster** than
[`haven`](https://haven.tidyverse.org) reads them into tibbles.

The files are read by [`ferry`](https://ferry.yousa-mirage.com/), which
parses them in Rust, on several threads, and is tested against `haven`
on over 1,200 data files. If you want tibbles, use `ferry` itself.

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

- **Accurate**: reads the same values as `haven`, apart from a few
  [deliberate differences](#differences-from-haven).
- **Extremely fast**: typically [20 to 60 times faster](#benchmark) than
  `haven`.
- **Various formats**: SAS (`.sas7bdat`, transport `.xpt` v5/v8), Stata
  (`.dta` formats 102 to 119) and SPSS (`.sav`, compressed `.zsav`,
  portable `.por`).
- **Partial reading**: read only the columns and rows you need.
- **Proper types**: dates, datetimes, times and durations come as the
  right Polars types.
- **Value labels** become text, or keep their codes. SAS format catalogs
  are supported.
- **Missing values** of every kind are handled properly, and their
  original values can be kept.
- **Metadata** can be read without the data: labels, display formats,
  missing values and more.

## Installation

### Install from R-universe or R-multiverse

Install `polarsreadstat` from
[R-universe](https://yousa-mirage.r-universe.dev) or
[R-multiverse](https://community.r-multiverse.org), which have binaries
of it, `ferry` and `polars` for Windows, macOS and Ubuntu:

``` r
install.packages(
  "polarsreadstat",
  repos = c(
    "https://yousa-mirage.r-universe.dev",
    "https://community.r-multiverse.org"
  )
)
```

### Install from source

Install the development version from GitHub with
[pak](https://pak.r-lib.org/), which needs to know where `ferry` and
`polars` are:

``` r
pak::repo_add(
  yousa_mirage = "https://yousa-mirage.r-universe.dev",
  multiverse = "https://community.r-multiverse.org"
)
pak::pak("Yousa-Mirage/PolarsReadStat")
```

`polarsreadstat` has no compiled code, but `ferry` and `polars` are
written in Rust: where there are no binaries of them, they need the
[Rust toolchain](https://rustup.rs).

## Usage

`read_data_polars()` picks the reader from the file extension
automatically; `read_dta_polars()`, `read_sas_polars()`,
`read_xpt_polars()`, `read_sav_polars()` and `read_por_polars()` read
one format whatever the extension. As in `haven`, `read_stata_polars()`
is `read_dta_polars()`, and `read_spss_polars()` reads `.sav`, `.zsav`
and `.por` files automatically.

As their names end in `_polars`, you can load `haven` or `ferry` as well
without conflicts.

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

The result is a Polars DataFrame, with all its methods:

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

You can also use it with `dplyr` verbs, through
[`tidypolars`](https://tidypolars.etiennebacher.com):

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

Or read them as null and add a column `<name>_missing` with the code of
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

### Lazy queries

There are no `scan_*()` functions, as r-polars has no interface for them
yet ([r-polars#1402](https://github.com/pola-rs/r-polars/issues/1402)):
they would have to read the whole file first. Choose the columns and
rows in the reader instead, and call `$lazy()` on the result:

``` r
lf <- read_dta_polars("data.dta", col_select = c("id", "income"))$lazy()
lf$filter(pl$col("income") > 0)$collect()
```

## Differences from `haven`

`polarsreadstat` reads the same values as `haven`. These differences are
on purpose:

|  | `haven` | `polarsreadstat` |
|----|----|----|
| Result | tibble | Polars DataFrame |
| Stata integers | double | `Int8`, `Int16` or `Int32` |
| Labelled values | `labelled` vectors (codes + labels) | labels as text, or codes (`value_labels = FALSE`) |
| Special missing values | tagged `NA`s | null, and a column of codes with `missing_codes` |
| Variable labels and display formats | attributes of the columns | in `read_metadata()` |
| Stata `%tw`, `%tm`, `%tq`, `%th`, `%ty` | period counts | dates (start of the period) |
| Stata `%tC` datetimes | off by the leap seconds they count | the clock time |
| SPSS `DTIME` durations | `hms` | `Duration` |
| Times of day over 24 hours | kept | null, with a warning |
| Empty strings | `""` | null, or their value label (`empty_string_as_null = FALSE` keeps `""`) |

The other differences, in rarer kinds of data and damaged files, are
[those of
`ferry`](https://ferry.yousa-mirage.com/#differences-from-haven). See
also its article [Details and edge
cases](https://ferry.yousa-mirage.com/articles/details.html).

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

`polarsreadstat` is 17 to 86 times faster than `haven` at reading a
whole file, and 6 to 67 times faster at reading 3 of its columns.

`randhrs1992_2022v1` is a real survey with thousands of labelled
variables; the other files were written by `haven`. See
[`bench/`](https://github.com/Yousa-Mirage/PolarsReadStat/tree/main/bench)
for what is in them and how they were timed.

Text takes more memory in Polars than in R, 16 bytes for each value
instead of 8: reading `randhrs1992_2022v1` takes up to 12 GB, and 7 GB
with `haven`. If that is too much, select the columns you need with
`col_select`, or use `value_labels = FALSE`.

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
