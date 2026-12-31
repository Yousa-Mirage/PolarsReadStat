# The columns of `path` with a %tC format (also left-aligned), whose values
# count leap seconds.
stata_leap_second_columns <- function(path) {
  formats <- vapply(
    haven::read_dta(path, n_max = 0),
    haven_format,
    character(1)
  )
  names(formats)[grepl("^%-?tC", formats)]
}

# The datetimes that `x`, which count the leap seconds since 1972, are on a
# clock without them, by R's own list of leap seconds: as Stata's cofC() does.
without_leap_seconds <- function(x) {
  ends <- as.numeric(.leap.seconds) + seq_along(.leap.seconds)
  x - findInterval(as.numeric(x), ends)
}

test_that("Stata period formats are dates (haven returns the period count)", {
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
    expected <- read_haven(path)

    expect_not_equal(
      read_ours(path),
      expected
    )

    units <- stata_period_units(path)
    for (col in names(units)) {
      expected[[col]] <- stata_period_start(expected[[col]], units[[col]])
    }

    for (col in stata_leap_second_columns(path)) {
      expected[[col]] <- without_leap_seconds(expected[[col]])
    }

    expect_equal(
      read_ours(path),
      expected
    )
  }
})

test_that("left-aligned Stata date formats (%-td, %-tc) are dates (haven misses them)", {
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

  # haven returns the stored days and milliseconds since 1960.
  days <- as.numeric(d - as.Date("1960-01-01"))
  ms <- as.numeric(t - as.POSIXct("1960-01-01", tz = "UTC"), units = "secs") *
    1000

  expect_equal(
    read_haven(path),
    data.frame(d = days, d_fmt = days, t = ms)
  )
  expect_equal(
    read_ours(path),
    expected
  )
})

test_that("Stata %tc is a datetime whatever its display format, like haven", {
  path <- withr::local_tempfile(fileext = ".dta")

  t <- as.POSIXct(
    c("2020-01-31 13:45:10", NA, "1960-01-01 08:00:00"),
    tz = "UTC"
  )
  df <- data.frame(t = t)
  attr(df$t, "format.stata") <- "%tcHH:MM"
  haven::write_dta(df, path)

  # The date part is kept although the display format hides it.
  expect_equal(
    read_ours(path),
    data.frame(t = t)
  )
  expect_equal(
    read_ours(path),
    read_haven(path)
  )
})

test_that("old Stata (102-111) long -2147483648 is a value, not missing", {
  # Valid in formats < 113 (only 2147483647 is missing). R uses that number for
  # NA_integer_, so these longs are Int64, which converts to an R double.
  for (version in c(102, 103, 104, 105, 108, 110, 111)) {
    path <- fixture("stata", paste0("stata_int_validranges_", version, ".dta"))

    expect_equal(
      read_ours(path),
      data.frame(
        byte = c(-128L, 126L),
        int = c(-32768L, 32766L),
        long = c(-2147483648, 2147483646)
      )
    )
  }
})

test_that("Stata long is Int64 before format 113 and Int32 from it, also with no rows", {
  old <- fixture("stata", "stata_int_validranges_104.dta")
  new <- fixture("stata", "stata_int_validranges_113.dta")

  old_types <- read_data_polars(old) |> dtypes()
  new_types <- read_data_polars(new) |> dtypes()

  expect_identical(
    old_types,
    c(byte = "Int8", int = "Int16", long = "Int64")
  )
  expect_identical(
    read_data_polars(old, n_max = 0) |> dtypes(),
    old_types
  )

  expect_identical(
    new_types,
    c(byte = "Int8", int = "Int16", long = "Int32")
  )
  expect_identical(
    read_data_polars(new, n_max = 0) |> dtypes(),
    new_types
  )
})

test_that("invalid bytes in Stata strings become U+FFFD (haven keeps the raw bytes)", {
  path <- fixture("stata", "stata1_encoding_118.dta")
  expected <- read_haven(path)

  expect_warning(
    df <- read_ours(path),
    class = "ferry_warning_invalid_text"
  )
  expect_not_equal(df, expected)

  # iconv() writes each invalid byte as "<xx>". (Its `sub` can't insert U+FFFD
  # directly: tests run in a C locale.)
  bytes_marked <- iconv(expected$kreis1849, "UTF-8", "UTF-8", sub = "byte")
  expected$kreis1849 <- gsub("<[0-9a-f]{2}>", "\uFFFD", bytes_marked)

  expect_equal(df, expected)
})

test_that("Stata 102 and 103 files haven can't read match newer versions", {
  # Each holds the same data as its newer twin, which haven reads.
  for (old in names(stata_twins)) {
    old_path <- fixture("stata", paste0(old, ".dta"))
    expect_error(read_haven(old_path))

    # stata-compat-102 was written without the string column `s10`.
    new_path <- fixture("stata", paste0(stata_twins[[old]], ".dta"))
    theirs <- read_haven(new_path)
    missing <- if (old == "stata-compat-102") "s10" else character()

    expect_equal(
      read_ours(old_path),
      theirs[setdiff(names(theirs), missing)]
    )
  }
})

test_that("value labels of old Stata files are applied like haven::as_factor()", {
  # Up to format 105 tables list 2-byte values and 8-byte labels; until 110
  # their names are 9 bytes long.
  for (version in c(104, 105, 108)) {
    path <- fixture("stata", paste0("stata4_", version, ".dta"))

    expect_equal(
      read_ours(path, value_labels = TRUE),
      read_haven(path, value_labels = TRUE)
    )
  }
})

test_that("labels of Stata special missing values don't apply: the values are null (haven labels them)", {
  path <- withr::local_tempfile(fileext = ".dta")
  x <- c(1, 2, haven::tagged_na("a"))
  labels <- c(yes = 1, refused = haven::tagged_na("a"))
  haven::write_dta(data.frame(x = haven::labelled(x, labels)), path)

  expect_equal(
    read_haven(path, value_labels = TRUE),
    data.frame(x = c("yes", "2", "refused"))
  )
  expect_equal(
    read_ours(path, value_labels = TRUE),
    data.frame(x = c("yes", "2", NA))
  )
})

test_that("Stata columns stay numbers if only special missing values have labels (haven labels them)", {
  path <- fixture("stata", "missing_test.dta")

  expect_not_equal(
    read_ours(path, value_labels = TRUE),
    read_haven(path, value_labels = TRUE)
  )
  expect_equal(
    read_ours(path, value_labels = TRUE),
    read_haven(path)
  )
})

test_that("value labels of Stata 102 and 103 files are those of their newer twins", {
  for (version in c(102, 103)) {
    path <- fixture("stata", paste0("stata4_", version, ".dta"))

    expect_equal(
      read_ours(path, value_labels = TRUE),
      read_haven(fixture("stata", "stata4_104.dta"), value_labels = TRUE)
    )
  }
})

test_that("Stata 13 Windows-1252 text that fills its width is read whole, like haven", {
  path <- withr::local_tempfile(fileext = ".dta")
  haven::write_dta(
    data.frame(city = c("Dusseldorf", "Koln")),
    path,
    version = 13
  )
  # One byte each in Windows-1252, two in UTF-8: "D\u00fcsseldorf" outgrows str10.
  patch_file(
    path,
    "Dusseldorf",
    c(charToRaw("D"), as.raw(0xfc), charToRaw("sseldorf"))
  )
  patch_file(path, "Koln", c(charToRaw("K"), as.raw(0xf6), charToRaw("ln")))

  expect_equal(
    read_ours(path),
    data.frame(city = c("D\u00fcsseldorf", "K\u00f6ln"))
  )
  expect_equal(
    read_ours(path),
    read_haven(path)
  )
})

test_that("encoding reads Stata 13 text in another code page, like haven", {
  path <- withr::local_tempfile(fileext = ".dta")
  write_gbk_dta(path)

  expect_equal(
    read_ours(path, value_labels = TRUE, encoding = "GBK"),
    data.frame(city = "\u5317\u4eac", num = c("\u5317\u4eac", "2"))
  )
  expect_equal(
    read_ours(path, value_labels = TRUE, encoding = "GBK"),
    read_haven(path, value_labels = TRUE, encoding = "GBK")
  )
})

test_that("encoding = 'UTF-8' reads UTF-8 text haven wrote into a Stata 13 file", {
  path <- withr::local_tempfile(fileext = ".dta")
  expected <- data.frame(city = c("D\u00fcsseldorf", "K\u00f6ln"))
  haven::write_dta(expected, path, version = 13)

  expect_equal(
    read_ours(path, encoding = "UTF-8"),
    expected
  )
  expect_equal(
    read_ours(path, encoding = "UTF-8"),
    read_haven(path, encoding = "UTF-8")
  )
})

test_that("without encoding, UTF-8 text in a Stata 13 file is read as Windows-1252, like haven", {
  path <- withr::local_tempfile(fileext = ".dta")
  utf8 <- c("D\u00fcsseldorf", "K\u00f6ln")
  haven::write_dta(data.frame(city = utf8), path, version = 13)

  expect_equal(
    read_ours(path),
    data.frame(city = iconv(utf8, "windows-1252", "UTF-8"))
  )
  expect_equal(
    read_ours(path),
    read_haven(path)
  )
})

test_that("bytes Windows-1252 doesn't define are read as C1 controls", {
  # haven's iconv errors on them on Linux and macOS, not on Windows.
  path <- withr::local_tempfile(fileext = ".dta")
  haven::write_dta(data.frame(text = "abc"), path, version = 13)
  patch_file(path, "abc", as.raw(c(0x61, 0x8d, 0x63)))

  expect_equal(
    read_ours(path),
    data.frame(text = "a\u008dc")
  )
})

test_that("encoding with a Stata 118 file overrides its UTF-8 too", {
  path <- withr::local_tempfile(fileext = ".dta")
  utf8 <- c("D\u00fcsseldorf", "K\u00f6ln")
  haven::write_dta(data.frame(city = utf8), path, version = 14)

  expect_equal(
    read_ours(path, encoding = "windows-1252"),
    data.frame(city = iconv(utf8, "windows-1252", "UTF-8"))
  )
})

test_that("a Stata 119 file with more variables than 118 allows is read like haven reads it", {
  # 1 row, 32,999 variables: 119 stores the count in 4 bytes, 118 in 2.
  path <- local_gunzipped_fixture(
    "stata",
    "stata1_119.dta.gz",
    fileext = ".dta"
  )

  expect_equal(
    read_ours(path),
    read_haven(path)
  )
})

test_that("a GBK character cut off at the end of a Stata string is dropped like haven", {
  path <- withr::local_tempfile(fileext = ".dta")
  write_cut_off_gbk(path, \(df) haven::write_dta(df, path, version = 13))

  expect_equal(
    read_haven(path, encoding = "GBK"),
    data.frame(text = c("abc\u4e2d", "abcd"))
  )
  expect_equal(
    read_ours(path, encoding = "GBK"),
    read_haven(path, encoding = "GBK")
  )
})
