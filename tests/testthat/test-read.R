fixture <- function(...) test_path("fixtures", ...)

skip_if_no_fixture <- function(path) {
  skip_if_not(file.exists(path), "fixtures not available")
}

to_df <- function(x) as.data.frame(x)

test_that("each format reads with the same shape as haven", {
  skip_if_not_installed("haven")
  cases <- list(
    list(fixture("stata", "sample.dta"), haven::read_dta),
    list(fixture("spss", "sample_large.sav"), haven::read_sav),
    list(fixture("spss", "sample.zsav"), haven::read_sav),
    list(fixture("sas", "xpt", "ACQ_G.xpt"), haven::read_xpt),
    list(fixture("sas", "data_AHS2013", "rmov.sas7bdat"), haven::read_sas)
  )
  for (case in cases) {
    skip_if_no_fixture(case[[1]])
    ours <- read_readstat(case[[1]])
    theirs <- case[[2]](case[[1]])
    expect_s3_class(ours, "polars_data_frame")
    expect_identical(ours$height, nrow(theirs), info = case[[1]])
    expect_identical(ours$columns, names(theirs), info = case[[1]])
  }
})

test_that("numeric columns match haven", {
  skip_if_not_installed("haven")
  path <- fixture("sas", "data_AHS2013", "rmov.sas7bdat")
  skip_if_no_fixture(path)
  ours <- to_df(read_readstat(path))
  theirs <- haven::zap_labels(haven::read_sas(path))
  num <- names(theirs)[vapply(theirs, is.double, logical(1))]
  for (nm in num) {
    expect_equal(as.double(ours[[nm]]), as.double(theirs[[nm]]), info = nm)
  }
})

test_that("col_select keeps requested order, skip/n_max slice rows", {
  path <- fixture("stata", "sample.dta")
  skip_if_no_fixture(path)
  full <- read_readstat(path)
  cols <- rev(full$columns[1:3])

  sel <- read_readstat(path, col_select = cols)
  expect_identical(sel$columns, cols)

  sliced <- read_readstat(path, skip = 5, n_max = 10)
  expect_identical(sliced$height, 10L)
  expect_equal(to_df(sliced), to_df(full$slice(5, 10)))

  expect_identical(read_readstat(path, n_max = 0)$height, 0L)
  expect_identical(read_readstat(path, n_max = 0)$columns, full$columns)
})

test_that("format-specific readers and threads give identical results", {
  path <- fixture("stata", "sample.dta")
  skip_if_no_fixture(path)
  expect_equal(to_df(read_dta(path)), to_df(read_readstat(path, threads = 1)))
})

test_that("bad input is an R error, not a crash", {
  expect_error(read_readstat("does-not-exist.dta"))
  path <- fixture("stata", "sample.dta")
  skip_if_no_fixture(path)
  expect_error(read_readstat(path, col_select = "no_such_column"), "no_such_column")
  expect_error(read_readstat(path, skip = -1), "skip")

  bad <- fixture("sas", "data", "invalid_magic_number.err")
  skip_if_no_fixture(bad)
  expect_error(read_readstat(bad, format = "sas"))
})

test_that("SAS column names stored on a trailing AMD page are read (patched crate)", {
  path <- fixture("sas", "sas_to_csv", "flightdelays.sas7bdat")
  skip_if_no_fixture(path)
  expect_identical(
    read_readstat(path)$columns,
    c(
      "FlightNumber",
      "Date",
      "Origin",
      "Destination",
      "DelayCategory",
      "DestinationType",
      "DayOfWeek",
      "Delay"
    )
  )
})

test_that("Stata period formats (%tw/%tm/%tq/%th/%ty) map to the period's first day (patched crate)", {
  path <- fixture("stata", "stata9_117.dta")
  skip_if_no_fixture(path)
  df <- to_df(read_readstat(path)$head(2))
  exp <- as.Date(c("1960-01-01", "2000-01-01"))
  for (nm in c("date_tw", "date_tm", "date_tq", "date_th", "date_ty")) {
    expect_equal(df[[nm]], exp, info = nm)
  }

  path <- fixture("stata", "stata2_117.dta")
  skip_if_no_fixture(path)
  row <- to_df(read_readstat(path)$head(1))
  expect_equal(row$weekly_date, as.Date("2010-01-08"))
  expect_equal(row$monthly_date, as.Date("2010-01-01"))
  expect_equal(row$yearly_date, as.Date("2010-01-01"))
})

test_that("SAS rows marked deleted are dropped (haven keeps them)", {
  # Header: 2097 physical rows, 9 marked deleted in the page bitmaps
  # (rows 69-72, 97, 1218-1221 in haven's output). SAS itself reports 2088.
  path <- fixture("sas", "data_pandas", "load_log.sas7bdat")
  skip_if_no_fixture(path)
  expect_identical(read_readstat(path)$height, 2088L)
})

test_that("SAS DATE-formatted columns are read as Date", {
  path <- fixture("sas", "sas_to_csv", "salesbyday.sas7bdat")
  skip_if_no_fixture(path)
  date <- to_df(read_readstat(path)$head(1))$Date
  expect_s3_class(date, "Date")
  expect_equal(date, as.Date("2001-04-01"))
})

test_that("old Stata (104-111) long -2147483648 is a value, not missing", {
  # Valid in formats < 113 (only 2147483647 is missing). It is kept in polars;
  # converting to an R integer vector turns it into NA, since R uses INT_MIN
  # for NA_integer_.
  path <- fixture("stata", "stata_int_validranges_104.dta")
  skip_if_no_fixture(path)
  long <- read_readstat(path)$get_column("long")
  expect_identical(as.vector(long$cast(polars::pl$Float64)), c(-2147483648, 2147483646))
})
