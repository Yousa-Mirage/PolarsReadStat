# Files that differ from haven on purpose. Each difference is pinned by its own
# test below, which also checks the file's other columns against haven.
differs_from_haven <- c(
  "sas/data_pandas/load_log.sas7bdat",
  "sas/data_pandas/productsales.sas7bdat",
  "stata/stata13_dates.dta",
  "stata/stata2_113.dta",
  "stata/stata2_114.dta",
  "stata/stata2_115.dta",
  "stata/stata2_117.dta",
  "stata/stata9_115.dta",
  "stata/stata9_117.dta",
  "stata/stata12_119.dta",
  "stata/stata14_119.dta",
  "stata/stata16_119.dta",
  "stata/stata16_be_119.dta",
  "stata/stata1_encoding_118.dta"
)

# Old Stata files haven can't parse, each with a newer version of the same file
# that haven reads.
stata_twins <- c(
  "stata1_102" = "stata1_104",
  "stata1_103" = "stata1_104",
  "stata4_102" = "stata4_104",
  "stata4_103" = "stata4_104",
  "stata4_105" = "stata4_108",
  "stata8_102" = "stata8_104",
  "stata8_103" = "stata8_104",
  "stata-compat-102" = "stata-compat-104",
  "stata-compat-103" = "stata-compat-104",
  "stata-compat-105" = "stata-compat-108",
  "stata-compat-be-103" = "stata-compat-be-104",
  "stata_int_validranges_102" = "stata_int_validranges_104",
  "stata_int_validranges_103" = "stata_int_validranges_104"
)

# Files haven can't read at all. Each has its own test below.
haven_cannot_read <- c(
  file.path("stata", paste0(names(stata_twins), ".dta")),
  "sas/data_pandas/zero_variables.sas7bdat"
)

test_that("every fixture that haven can read is read the same way", {
  skip_if_not_installed("haven")
  skip_if_no_fixture(fixture())

  files <- list.files(
    fixture(),
    pattern = "[.](dta|sas7bdat|sav|zsav|xpt)$",
    recursive = TRUE
  )

  for (file in setdiff(files, c(differs_from_haven, haven_cannot_read))) {
    path <- fixture(file)
    expect_equal(
      read_ours(path),
      read_haven(path)
    )
  }
})

test_that("empty_string_as_null = FALSE keeps empty strings like haven", {
  skip_if_not_installed("haven")

  files <- c(
    "sas/data_pandas/test1.sas7bdat",
    "spss/sample_missing.sav",
    "stata/stata12_118.dta"
  )

  for (file in files) {
    path <- fixture(file)
    skip_if_no_fixture(path)

    expect_equal(
      read_ours(path, empty_string_as_null = FALSE),
      read_haven(path, empty_string_as_null = FALSE)
    )
  }
})

test_that("Stata format 119 strLs read like haven reads format 118 (haven misreads 119)", {
  # haven returns the 119 strLs as NA or another column's values.
  skip_if_not_installed("haven")
  strls <- list(
    stata12 = "z",
    stata14 = "Unicode_Cities_Strl",
    stata16 = c("utf8_strl", "ascii_strl"),
    stata16_be = c("utf8_strl", "ascii_strl")
  )
  for (file in names(strls)) {
    path_118 <- fixture("stata", paste0(file, "_118.dta"))
    path_119 <- fixture("stata", paste0(file, "_119.dta"))
    skip_if_no_fixture(path_118)
    skip_if_no_fixture(path_119)
    theirs_118 <- read_haven(path_118)
    expect_equal(read_ours(path_119), theirs_118, info = file)
    theirs_119 <- read_haven(path_119)
    for (col in strls[[file]]) {
      expect_false(identical(theirs_119[[col]], theirs_118[[col]]), info = col)
    }
  }
})

test_that("Stata strLs of spaces are kept, only empty ones are null", {
  path <- fixture("stata", "stata16_be_119.dta")
  skip_if_no_fixture(path)
  ours <- read_ours(path)
  expect_identical(ours$utf8_strl[4:7], c("      ", " ", NA, NA))
  expect_identical(ours$ascii_strl[5:7], c("a", "s", " "))
})

test_that("value labels are returned like haven::as_factor()", {
  skip_if_not_installed("haven")
  path <- fixture("spss", "sample.sav")
  skip_if_no_fixture(path)
  theirs <- haven::read_sav(path)
  ours <- as_plain_df(read_readstat(path))
  for (col in c("mylabl", "myord")) {
    expect_identical(
      ours[[col]],
      as.character(haven::as_factor(theirs[[col]])),
      info = col
    )
  }
})

test_that("col_select keeps requested order, skip/n_max slice rows", {
  skip_if_not_installed("haven")
  path <- fixture("stata", "sample.dta")
  skip_if_no_fixture(path)
  theirs <- read_haven(path)

  cols <- rev(names(theirs)[1:3])
  expect_equal(read_ours(path, col_select = cols), theirs[cols])
  expect_equal(read_ours(path, skip = 5, n_max = 10), theirs[6:15, ])

  empty <- read_readstat(path, n_max = 0)
  expect_identical(empty$height, 0L)
  expect_identical(empty$columns, names(theirs))
})

test_that("format-specific readers and threads give identical results", {
  path <- fixture("stata", "sample.dta")
  skip_if_no_fixture(path)
  expect_equal(read_dta(path), read_readstat(path, threads = 1))
})

test_that("SAS rows marked deleted are dropped (haven keeps them)", {
  # Header: 2097 physical rows, 9 marked deleted in the page bitmaps
  # (rows 69-72, 97, 1218-1221 in haven's output). SAS itself reports 2088.
  skip_if_not_installed("haven")
  path <- fixture("sas", "data_pandas", "load_log.sas7bdat")
  skip_if_no_fixture(path)
  theirs <- read_haven(path)
  ours <- read_ours(path)
  # Same 8 columns; exactly the 9 deleted rows fewer.
  expect_identical(dim(theirs), c(2097L, 8L))
  expect_identical(dim(ours), c(2088L, 8L))
  expect_identical(names(ours), names(theirs))
  live <- theirs[-c(69:72, 97, 1218:1221), ]
  expect_equal(ours, live)
  # skip/n_max count live rows only, also across deleted ones.
  expect_equal(read_ours(path, skip = 60, n_max = 40), live[61:100, ])
  expect_equal(read_ours(path, skip = 2080), live[2081:2088, ])
  expect_identical(read_readstat(path, n_max = 0)$columns, names(theirs))
})

test_that("SAS MONNAME columns are dates (haven returns the SAS day count)", {
  skip_if_not_installed("haven")
  path <- fixture("sas", "data_pandas", "productsales.sas7bdat")
  skip_if_no_fixture(path)
  ours <- read_ours(path)
  theirs <- read_haven(path)
  expect_type(theirs$MONTH, "double")
  expect_equal(ours$MONTH, as.Date(theirs$MONTH, origin = "1960-01-01"))
  others <- setdiff(names(theirs), "MONTH")
  expect_equal(ours[others], theirs[others])
})

test_that("Stata period formats are dates (haven returns the period count)", {
  skip_if_not_installed("haven")
  files <- c(
    "stata13_dates",
    "stata2_113",
    "stata2_114",
    "stata2_115",
    "stata2_117",
    "stata9_115",
    "stata9_117"
  )
  for (file in files) {
    path <- fixture("stata", paste0(file, ".dta"))
    skip_if_no_fixture(path)
    ours <- read_ours(path)
    theirs <- read_haven(path)
    units <- stata_period_units(path)
    expect_gt(length(units), 0)
    for (col in names(units)) {
      expect_type(theirs[[col]], "double")
      expected <- stata_period_start(theirs[[col]], units[[col]])
      expect_equal(ours[[col]], expected, info = paste(file, col))
    }
    others <- setdiff(names(theirs), names(units))
    expect_equal(ours[others], theirs[others], info = file)
  }
})

test_that("invalid bytes in Stata strings become U+FFFD (haven keeps the raw bytes)", {
  skip_if_not_installed("haven")
  path <- fixture("stata", "stata1_encoding_118.dta")
  skip_if_no_fixture(path)
  ours <- read_ours(path)
  theirs <- read_haven(path)
  expect_false(any(validUTF8(theirs$kreis1849)))
  # iconv() writes each invalid byte as "<xx>". (Its `sub` can't insert U+FFFD
  # directly: tests run in a C locale.)
  bytes_marked <- iconv(theirs$kreis1849, "UTF-8", "UTF-8", sub = "byte")
  expect_equal(ours$kreis1849, gsub("<[0-9a-f]{2}>", "\uFFFD", bytes_marked))
  others <- setdiff(names(theirs), "kreis1849")
  expect_equal(ours[others], theirs[others])
})

test_that("Stata period formats (%tw/%tm/%tq/%th/%ty) map to the period's first day (patched crate)", {
  path <- fixture("stata", "stata9_117.dta")
  skip_if_no_fixture(path)
  df <- read_ours(path)[1:2, ]
  exp <- as.Date(c("1960-01-01", "2000-01-01"))
  for (col in c("date_tw", "date_tm", "date_tq", "date_th", "date_ty")) {
    expect_equal(df[[col]], exp, info = col)
  }

  path <- fixture("stata", "stata2_117.dta")
  skip_if_no_fixture(path)
  row <- read_ours(path)[1, ]
  expect_equal(row$weekly_date, as.Date("2010-01-08"))
  expect_equal(row$monthly_date, as.Date("2010-01-01"))
  expect_equal(row$yearly_date, as.Date("2010-01-01"))
})

test_that("datetimes are UTC, like haven", {
  skip_if_not_installed("haven")
  path <- fixture("spss", "datetime.sav")
  skip_if_no_fixture(path)
  ours <- read_readstat(path)
  dtypes <- vapply(ours$schema, format, character(1))
  expect_true(any(grepl("Datetime", dtypes, fixed = TRUE)))
  expect_false(any(
    grepl("Datetime", dtypes, fixed = TRUE) &
      !grepl("UTC", dtypes, fixed = TRUE)
  ))
  # Clock times survive conversion to R whatever the session time zone is.
  withr::local_timezone("Asia/Shanghai")
  expect_equal(as_plain_df(ours), read_haven(path))
})

test_that("old Stata (102-111) long -2147483648 is a value, not missing", {
  # Valid in formats < 113 (only 2147483647 is missing). R uses that number for
  # NA_integer_, so these longs are Int64, which converts to an R double.
  for (version in c(102, 103, 104, 105, 108, 110, 111)) {
    path <- fixture("stata", paste0("stata_int_validranges_", version, ".dta"))
    skip_if_no_fixture(path)
    df <- read_readstat(path)
    expect_identical(format(df$schema$long), "Int64", info = version)
    expect_identical(
      as.data.frame(df)$long,
      c(-2147483648, 2147483646),
      info = version
    )
  }
  # From format 113 on, the smallest values are reserved for missing values.
  path <- fixture("stata", "stata_int_validranges_113.dta")
  skip_if_no_fixture(path)
  expect_identical(format(read_readstat(path)$schema$long), "Int32")
  expect_identical(format(read_readstat(path, n_max = 0)$schema$long), "Int32")
  path <- fixture("stata", "stata_int_validranges_104.dta")
  expect_identical(format(read_readstat(path, n_max = 0)$schema$long), "Int64")
})

test_that("Stata %tc is a datetime whatever its display format, like haven", {
  skip_if_not_installed("haven")
  path <- withr::local_tempfile(fileext = ".dta")
  t <- as.POSIXct(
    c("2020-01-31 13:45:10", NA, "1960-01-01 08:00:00"),
    tz = "UTC"
  )
  df <- data.frame(t = t)
  attr(df$t, "format.stata") <- "%tcHH:MM"
  haven::write_dta(df, path)
  ours <- read_readstat(path)
  expect_identical(
    format(ours$schema$t),
    "Datetime(time_unit='ms', time_zone='UTC')"
  )
  # The date part is kept although the display format hides it.
  expect_equal(ours, read_haven(path))
  expect_equal(as.data.frame(ours)$t, t)
})

test_that("left-aligned Stata date formats (%-td, %-tc) are dates (haven misses them)", {
  skip_if_not_installed("haven")
  path <- withr::local_tempfile(fileext = ".dta")
  d <- as.Date(c("2020-01-31", NA, "1959-12-31"))
  t <- as.POSIXct(
    c("2020-01-31 13:45:10", NA, "1960-01-01 08:00:00"),
    tz = "UTC"
  )
  expected <- data.frame(d = d, d_fmt = d, t = t)
  df <- expected
  attr(df$d, "format.stata") <- "%-td"
  attr(df$d_fmt, "format.stata") <- "%-tdDD/NN/CCYY"
  attr(df$t, "format.stata") <- "%-tcHH:MM:SS"
  haven::write_dta(df, path)
  expect_type(haven::read_dta(path)$d, "double")
  expect_equal(read_readstat(path), expected)
})

test_that("Stata 102, 103 and 105 files haven can't read match newer versions", {
  # Each holds the same data as its newer twin, which haven reads.
  skip_if_not_installed("haven")
  for (old in names(stata_twins)) {
    path <- fixture("stata", paste0(old, ".dta"))
    twin <- file.path("stata", paste0(stata_twins[[old]], ".dta"))
    skip_if_no_fixture(path)
    skip_if_no_fixture(fixture(twin))
    expect_error(read_haven(path), info = old)

    ours <- read_ours(path)
    theirs <- read_haven(fixture(twin))
    # stata-compat-102 was written without the string column `s10`.
    missing <- if (old == "stata-compat-102") "s10" else character()
    expect_named(ours, setdiff(names(theirs), missing), info = old)
    expect_equal(ours, theirs[names(ours)], info = old)
  }
})

test_that("a SAS file with no variables reads as an empty DataFrame (haven errors)", {
  skip_if_not_installed("haven")
  path <- fixture("sas", "data_pandas", "zero_variables.sas7bdat")
  skip_if_no_fixture(path)
  expect_error(haven::read_sas(path))
  df <- read_readstat(path)
  expect_identical(df$width, 0L)
  expect_identical(df$height, 0L)
})
