

<!-- README.md is generated from README.qmd. Please edit that file -->

# polarsreadstat

<!-- badges: start -->

[![R-CMD-check](https://github.com/Yousa-Mirage/r-polars-readstat/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/Yousa-Mirage/r-polars-readstat/actions/workflows/R-CMD-check.yaml)
[![Lint](https://github.com/Yousa-Mirage/r-polars-readstat/actions/workflows/lint.yaml/badge.svg)](https://github.com/Yousa-Mirage/r-polars-readstat/actions/workflows/lint.yaml)
<!-- badges: end -->

polarsreadstat reads SAS, Stata and SPSS data files into
[Polars](https://github.com/pola-rs/r-polars) DataFrames, the way
[haven](https://haven.tidyverse.org) reads them into tibbles. Files are
parsed by a multi-threaded Rust reader and handed to Polars through the
Arrow C stream interface without a copy into R, so reading is typically
**tens of times faster than haven** (see [Benchmark](#benchmark)).

## Features

- **Formats**: SAS (`.sas7bdat`, transport `.xpt` v5/v8), Stata (`.dta`
  formats 102 to 119) and SPSS (`.sav`, compressed `.zsav`, portable
  `.por`).
- **Reading only what you need**: a subset of columns (`col_select`) or
  a range of rows (`skip`, `n_max`), decoded on all cores (`threads`).
- **Proper types**: dates, datetimes and times become Polars `Date`,
  `Datetime` (UTC) and `Time`, including Stata’s weekly to yearly
  periods and SPSS durations; Stata `byte`/`int`/`long` keep their
  integer widths.
- **Value labels** become text (`value_labels = TRUE`, the default) or
  keep their codes. SAS value labels are read from a format catalog
  (`catalog_file`).
- **Missing values**: system and extended missing values (`.a`–`.z`) are
  null; SPSS user-defined missing values are null or kept (`user_na`).
- **Text encodings**: SAS and SPSS files declare theirs; old Stata files
  (before Stata 14) can be read in any code page (`encoding`).
- **Metadata** without reading the data: variable labels, display
  formats, value labels, user-defined missing values, SPSS measures
  (`read_readstat_metadata()`).
- **Safe on bad input**: corrupt or truncated files raise R errors
  instead of crashing R.

## Installation

polarsreadstat is distributed through
[R-universe](https://yousa-mirage.r-universe.dev), like
[polars](https://community.r-multiverse.org/polars), which it depends
on:

``` r
install.packages(
  "polarsreadstat",
  repos = c(
    "https://yousa-mirage.r-universe.dev",
    "https://community.r-multiverse.org",
    "https://cloud.r-project.org"
  )
)
```

R-universe has binaries for Windows, macOS and Linux. Installing from
source (e.g. `pak::pak("Yousa-Mirage/r-polars-readstat")`) needs a Rust
toolchain: see [rustup.rs](https://rustup.rs).

## Usage

`read_readstat()` picks the reader from the file extension;
`read_dta()`, `read_sas()`, `read_xpt()`, `read_sav()` and `read_por()`
read one format whatever the extension. As in haven, `read_stata()` is
`read_dta()`, and `read_spss()` reads `.sav`, `.zsav` and `.por` files.

``` r
library(polarsreadstat)

path <- system.file("examples", "iris.sav", package = "haven")
read_readstat(path)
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
read_sav(path, col_select = c("Species", "Petal.Width"), value_labels = FALSE, skip = 50, n_max = 3)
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
library(polars)

read_readstat(path)$group_by("Species")$agg(pl$col("Petal.Width")$mean())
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

Use `as.data.frame()` (or `tibble::as_tibble()`) to get an R data frame.

### Metadata

`read_readstat_metadata()` reads what the file says about its variables
without reading the data. Each reader has a metadata counterpart:
`read_dta_metadata()`, `read_sav_metadata()`, `read_spss_metadata()` and
so on.

``` r
meta <- read_readstat_metadata(path)
meta[c("format", "n_rows", "label", "encoding")] |> str()
#> List of 4
#>  $ format  : chr "spss"
#>  $ n_rows  : num 150
#>  $ label   : chr NA
#>  $ encoding: chr "UTF-8"
meta$variables$select("name", "format", "measure")
#> shape: (5, 3)
#> ┌──────────────┬────────┬─────────┐
#> │ name         ┆ format ┆ measure │
#> │ ---          ┆ ---    ┆ ---     │
#> │ str          ┆ str    ┆ str     │
#> ╞══════════════╪════════╪═════════╡
#> │ Sepal.Length ┆ F8.2   ┆ Scale   │
#> │ Sepal.Width  ┆ F8.2   ┆ Scale   │
#> │ Petal.Length ┆ F8.2   ┆ Scale   │
#> │ Petal.Width  ┆ F8.2   ┆ Scale   │
#> │ Species      ┆ F8.0   ┆ Nominal │
#> └──────────────┴────────┴─────────┘
meta$value_labels
#> shape: (3, 3)
#> ┌──────────┬───────┬────────────┐
#> │ variable ┆ value ┆ label      │
#> │ ---      ┆ ---   ┆ ---        │
#> │ str      ┆ str   ┆ str        │
#> ╞══════════╪═══════╪════════════╡
#> │ Species  ┆ 1     ┆ setosa     │
#> │ Species  ┆ 2     ┆ versicolor │
#> │ Species  ┆ 3     ┆ virginica  │
#> └──────────┴───────┴────────────┘
```

### Format-specific options

``` r
# SAS: value labels live in a separate format catalog.
read_sas("data.sas7bdat", catalog_file = "formats.sas7bcat")

# SPSS: keep user-defined missing values (e.g. 99 = "refused") as values.
read_sav("survey.sav", user_na = TRUE)

# Stata 13 and older don't record their encoding; Windows-1252 is assumed.
read_dta("old_chinese.dta", encoding = "GBK")
```

## Differences from haven

polarsreadstat aims to read the same data as haven. Where they differ,
it is on purpose:

|  | haven | polarsreadstat |
|----|----|----|
| Result | tibble | Polars DataFrame |
| Labelled values | `labelled` vectors (codes + labels) | labels as text, or codes |
| Variable labels, formats | attributes | `read_readstat_metadata()` |
| Stata `%tw`, `%tm`, `%tq`, `%th`, `%ty` | period counts | dates (start of the period) |
| Stata formats 102 and 103 | error | read |
| Empty strings | `""` | null (`empty_string_as_null = FALSE` keeps `""`) |

## Benchmark

Median time in seconds to read whole files written by haven, on Apple M5
(10 cores), with R version 4.6.2 (2026-10-29), polarsreadstat
0.0.0.9000, polars 2.1.0 and haven 2.5.5:

| File | Size (MB) | Rows × columns | haven | polarsreadstat | Speedup | \+ as.data.frame() |
|:---|---:|---:|---:|---:|---:|---:|
| mixed.dta | 212 | 2,000,000 × 18 | 2.83 | 0.07 | 39× | 1.92 |
| mixed.sas7bdat | 260 | 2,000,000 × 18 | 2.85 | 0.06 | 48× | 1.44 |
| mixed.sav | 287 | 2,000,000 × 18 | 2.87 | 0.10 | 29× | 1.96 |
| mixed.xpt | 257 | 2,000,000 × 18 | 3.32 | 0.07 | 48× | 1.47 |
| mixed.zsav | 169 | 2,000,000 × 18 | 3.11 | 0.18 | 18× | 2.03 |
| strings.dta | 549 | 1,000,000 × 4 | 1.43 | 0.09 | 15× | 1.19 |
| strings.sas7bdat | 651 | 1,000,000 × 4 | 1.68 | 0.09 | 18× | 1.19 |
| strings.sav | 538 | 1,000,000 × 4 | 2.69 | 0.14 | 19× | 1.27 |
| wide.dta | 300 | 20,000 × 2,000 | 2.09 | 0.09 | 23× | 0.76 |
| wide.sas7bdat | 313 | 20,000 × 2,000 | 2.10 | 0.06 | 34× | 0.46 |
| wide.sav | 333 | 20,000 × 2,000 | 2.17 | 0.12 | 18× | 0.75 |

polarsreadstat is 15 to 48 times faster than haven at reading a file
into a DataFrame, and 4 to 29 times faster at reading 3 of its columns.
Converting the DataFrame to an R data frame is done by Polars and
dominated by creating R strings; numeric data converts almost for free.

`mixed` is typical survey data (numbers, integer codes, short strings, a
date, a labelled column); `wide` has 2,000 columns; `strings` has 3 long
text columns. To run the benchmark yourself, see [`bench/`](bench/):

``` sh
R CMD INSTALL -l /tmp/prs-lib .
Rscript bench/make-data.R /tmp/prs-bench
R_LIBS=/tmp/prs-lib Rscript bench/bench.R /tmp/prs-bench
```

## Acknowledgements

- The file parsers are those of
  [polars_readstat](https://github.com/jrothbaum/polars_readstat) by Jon
  Rothbaum (the `polars-readstat-rs` Rust crate), a pure-Rust
  reimplementation of ReadStat. polarsreadstat carries a copy with fixes
  and additions (see [`src/rust/patches/`](src/rust/patches/)). Its test
  files are also polarsreadstat’s.
- [ReadStat](https://github.com/WizardMac/ReadStat) by Evan Miller, the
  C library behind haven, pandas and pyreadstat, documents these file
  formats.
- [haven](https://haven.tidyverse.org) defines what reading these files
  in R looks like, and is what polarsreadstat is tested against.
- [r-polars](https://github.com/pola-rs/r-polars) and
  [nanoarrow](https://arrow.apache.org/nanoarrow/) receive the data;
  [savvy](https://github.com/yutannihilation/savvy) connects R and Rust.

## License

MIT. The vendored `polars-readstat-rs` crate is also MIT-licensed.
