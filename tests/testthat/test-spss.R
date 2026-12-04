test_that("SPSS datetimes are Datetime in UTC", {
  file <- fixture("spss", "datetime.sav") |>
    read_readstat()

  expect_identical(
    dtypes(file),
    c(
      date = "Date",
      date.posix = "Datetime(time_unit='ms', time_zone='UTC')",
      time = "Time"
    )
  )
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

test_that("read_por() reads like read_readstat()", {
  path <- fixture("spss", "sample.por")

  expect_equal(
    read_ours(path),
    read_por(path, value_labels = FALSE)
  )
})

test_that("SPSS files that don't record their row count are read whole (haven reads no rows of uncompressed ones)", {
  df <- data.frame(x = c(1.5, NA, 3, 4), s = c("a", "bb", "", "ccc"))
  for (compress in c("none", "byte", "zsav")) {
    ext <- if (compress == "zsav") ".zsav" else ".sav"
    path <- withr::local_tempfile(fileext = ext)
    haven::write_sav(df, path, compress = compress)
    expected <- read_haven(path)
    set_sav_row_count(path, -1L)

    expect_equal(
      read_ours(path),
      expected
    )
    expect_equal(
      read_ours(path, skip = 1, n_max = 2),
      slice_rows(expected, 2:3)
    )
    if (compress == "none") {
      expect_equal(
        read_haven(path),
        slice_rows(expected, 0)
      )
    } else {
      expect_equal(
        read_haven(path),
        expected
      )
    }
  }
})

test_that("SPSS row counts the header doesn't record are counted for the metadata", {
  for (compress in c("none", "byte", "zsav")) {
    ext <- if (compress == "zsav") ".zsav" else ".sav"
    path <- withr::local_tempfile(fileext = ext)
    haven::write_sav(data.frame(x = 1:5), path, compress = compress)
    set_sav_row_count(path, -1L)

    expect_identical(read_metadata(path)$n_rows, 5)
  }
})
