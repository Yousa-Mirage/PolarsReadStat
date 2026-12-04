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
