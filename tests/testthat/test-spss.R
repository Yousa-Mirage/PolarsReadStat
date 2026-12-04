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
