test_that("SPSS datetimes are Datetime in UTC", {
  file <- fixture("spss", "datetime.sav") |>
    read_data_polars()

  expect_identical(
    dtypes(file),
    c(
      date = "Date",
      date.posix = "Datetime(time_unit='us', time_zone='UTC')",
      time = "Time"
    )
  )
})

test_that("times of day over 24 hours, which Polars has no value for, are null, with a warning", {
  path <- withr::local_tempfile(fileext = ".sav")
  hours <- structure(
    c(1, 30) * 3600,
    units = "secs",
    class = c("hms", "difftime")
  )
  haven::write_sav(data.frame(time = hours), path)

  expect_warning(
    df <- read_ours(path),
    class = "ferry_warning_times_out_of_range"
  )
  expect_equal(df, slice_rows(read_haven(path), c(1, NA)))
})

test_that("SPSS portable files read a slice of rows and columns", {
  path <- fixture("spss", "sample.por")
  cols <- c("MYORD", "MYCHAR")

  expect_equal(
    read_ours(path, skip = 1, n_max = 2, col_select = cols),
    read_haven(path)[cols] |> slice_rows(2:3)
  )
})

test_that("SPSS portable files with no rows read keep every column with its type", {
  path <- fixture("spss", "sample.por")

  expect_equal(
    read_ours(path, n_max = 0),
    read_haven(path) |> slice_rows(0)
  )
  expect_equal(
    read_ours(path, skip = 100),
    read_haven(path) |> slice_rows(0)
  )
})

test_that("read_por_polars() reads like read_data_polars()", {
  path <- fixture("spss", "sample.por")

  expect_equal(
    read_ours(path),
    read_por_polars(path, value_labels = FALSE)
  )
})

test_that("SPSS files that don't record their row count are read whole, like haven", {
  df <- data.frame(x = c(1.5, NA, 3, 4), s = c("a", "bb", "", "ccc"))
  for (compress in c("none", "byte", "zsav")) {
    ext <- if (compress == "zsav") ".zsav" else ".sav"
    path <- withr::local_tempfile(fileext = ext)
    haven::write_sav(df, path, compress = compress)
    set_sav_row_count(path, -1L)
    expected <- read_haven(path)

    expect_equal(
      read_ours(path),
      expected
    )
    expect_equal(
      read_ours(path, skip = 1, n_max = 2),
      slice_rows(expected, 2:3)
    )
  }
})

test_that("invalid UTF-8 in SPSS strings becomes U+FFFD and the rest is kept", {
  # haven errors ("Unable to convert string to the requested encoding").
  path <- withr::local_tempfile(fileext = ".sav")
  haven::write_sav(data.frame(text = c("abcdef", "QQxyz")), path)
  # A byte that never starts a sequence, and a cut-off 3-byte sequence.
  patch_file(path, "abcdef", as.raw(c(0x61, 0x62, 0xff, 0x64, 0x65, 0x66)))
  patch_file(path, "QQxyz", as.raw(c(0xe4, 0xb8, 0x78, 0x79, 0x7a)))

  expect_warning(
    df <- read_ours(path),
    class = "ferry_warning_invalid_text"
  )
  expect_equal(df, data.frame(text = c("ab\ufffddef", "\ufffdxyz")))
})

test_that("a UTF-8 character cut off at the end of an SPSS string is dropped like haven", {
  # What a writer leaves when it cuts a multi-byte character at the field width.
  path <- withr::local_tempfile(fileext = ".sav")
  haven::write_sav(data.frame(text = c("abc\u4e2d", "xyz")), path)
  patch_file(
    path,
    "abc\u4e2d",
    as.raw(c(0x61, 0x62, 0x63, 0xe4, 0xb8, 0x20))
  )

  expect_equal(
    read_haven(path),
    data.frame(text = c("abc", "xyz"))
  )
  expect_equal(
    read_ours(path),
    read_haven(path)
  )
})

test_that("a GBK character cut off at the end of an SPSS string is dropped like haven", {
  path <- withr::local_tempfile(fileext = ".sav")
  write_cut_off_gbk(path, \(df) haven::write_sav(df, path, compress = "none"))
  set_sav_encoding(path, "GBK")

  expect_equal(
    read_haven(path),
    data.frame(text = c("abc\u4e2d", "abcd"))
  )
  expect_equal(
    read_ours(path),
    read_haven(path)
  )
})

test_that("SPSS columns stay numbers if only user-defined missing values have labels", {
  path <- withr::local_tempfile(fileext = ".sav")
  income <- haven::labelled_spss(
    c(52000, 61000.5, -99, NA),
    c(refused = -99),
    na_values = -99
  )
  haven::write_sav(data.frame(income = income), path)

  expect_equal(
    read_ours(path, value_labels = TRUE),
    data.frame(income = c(52000, 61000.5, NA, NA))
  )
})

test_that("SPSS columns with labels of only missing values become text with user_na = TRUE, like haven", {
  path <- withr::local_tempfile(fileext = ".sav")
  income <- haven::labelled_spss(
    c(52000, 61000.5, -99, NA),
    c(refused = -99),
    na_values = -99
  )
  haven::write_sav(data.frame(income = income), path)

  expect_equal(
    read_ours(path, value_labels = TRUE, user_na = TRUE),
    read_haven(path, value_labels = TRUE, user_na = TRUE)
  )
})
