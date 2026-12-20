test_that("compressed SAS rows with a corrupt length are read as SAS does, with a warning", {
  expected <- read_haven(fixture("sas", "data_pandas", "test2.sas7bdat"))
  path <- local_corrupt_sas(c(2, 4))

  expect_warning(
    df <- read_ours(path),
    class = "polarsreadstat_warning_corrupt_row_length"
  )
  expect_equal(df, expected)
})

test_that("read warnings share the class polarsreadstat_warning", {
  path <- local_corrupt_sas(2)

  expect_warning(
    read_sas(path),
    class = "polarsreadstat_warning"
  )
})

test_that("the corrupt row length warning names the row", {
  path <- local_corrupt_sas(2)

  expect_snapshot(df <- read_sas(path))
})

test_that("the corrupt row length warning lists only the first five rows", {
  path <- local_corrupt_sas(1:10)

  expect_snapshot(df <- read_sas(path))
})

test_that("rows worked around before a read fails are warned about before the error", {
  path <- local_corrupt_sas(c(2, 6), cut = c(FALSE, TRUE))

  expect_snapshot(read_sas(path), error = TRUE)
})

test_that("an intact compressed SAS file reads without a warning", {
  path <- fixture("sas", "data_pandas", "test2.sas7bdat")

  expect_no_warning(read_sas(path))
})
