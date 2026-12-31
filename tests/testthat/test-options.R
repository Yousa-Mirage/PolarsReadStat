test_that("col_select reads the columns in the requested order", {
  path <- fixture("stata", "sample.dta")
  theirs <- read_haven(path)
  # Use reversed order to test that col_select reads in the requested order.
  cols <- rev(names(theirs)[1:3])

  expect_equal(
    read_ours(path, col_select = cols),
    theirs[cols]
  )
})

test_that("skip and n_max read a slice of rows", {
  path <- fixture("stata", "sample.dta")

  expect_equal(
    read_ours(path, skip = 5, n_max = 10),
    read_haven(path) |> slice_rows(6:15)
  )
})

test_that("n_max = Inf reads all rows", {
  path <- fixture("stata", "sample.dta")

  expect_equal(
    read_ours(path, n_max = Inf),
    read_haven(path)
  )
})

test_that("n_max = 0 reads no rows but every column with its type", {
  path <- fixture("stata", "sample.dta")

  expect_equal(
    read_ours(path, n_max = 0),
    read_haven(path) |> slice_rows(0)
  )
})

test_that("format-specific readers read like read_data_polars()", {
  files <- c(
    read_dta_polars = "stata/sample.dta",
    read_stata_polars = "stata/sample.dta",
    read_sas_polars = "sas/haven/hadley.sas7bdat",
    read_xpt_polars = "sas/xpt/sample.xpt",
    read_sav_polars = "spss/sample.sav",
    read_por_polars = "spss/sample.por"
  )
  for (reader in names(files)) {
    path <- fixture(files[[reader]])

    expect_equal(
      get(reader)(path, value_labels = FALSE),
      read_ours(path)
    )
  }
})

test_that("format-specific readers ignore the extension", {
  path <- withr::local_tempfile(fileext = ".bin")
  file.copy(fixture("stata", "sample.dta"), path)

  expect_equal(
    read_dta_polars(path, value_labels = FALSE),
    read_ours(fixture("stata", "sample.dta"))
  )
})

test_that("read_spss_polars() reads .sav, .zsav and .por files", {
  for (file in c("sample.sav", "sample.zsav", "sample.por")) {
    path <- fixture("spss", file)

    expect_equal(
      read_spss_polars(path, value_labels = FALSE),
      read_ours(path)
    )
  }
})

test_that("threads = 1 reads like the default", {
  path <- fixture("spss", "sample_large.sav")

  expect_equal(
    read_ours(path, threads = 1),
    read_ours(path)
  )
})
