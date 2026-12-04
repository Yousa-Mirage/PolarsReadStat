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

test_that("n_max = 0 reads no rows but every column with its type", {
  path <- fixture("stata", "sample.dta")

  expect_equal(
    read_ours(path, n_max = 0),
    read_haven(path) |> slice_rows(0)
  )
})

test_that("format-specific readers read like read_readstat()", {
  path <- fixture("stata", "sample.dta")

  expect_equal(
    read_ours(path),
    read_dta(path, value_labels = FALSE)
  )
})

test_that("threads = 1 reads like the default", {
  path <- fixture("spss", "sample_large.sav")

  expect_equal(
    read_ours(path, threads = 1),
    read_ours(path)
  )
})
