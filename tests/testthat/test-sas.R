test_that("SAS rows marked deleted are dropped (haven keeps them)", {
  # Header: 2097 physical rows, 9 marked deleted. SAS itself reports 2088.
  path <- fixture("sas", "data_pandas", "load_log.sas7bdat")

  live <- read_haven(path) |>
    slice_rows(-c(69:72, 97, 1218:1221))

  expect_equal(
    read_ours(path),
    live
  )

  # skip/n_max count live rows only, also across deleted ones.
  expect_equal(
    read_ours(path, skip = 60, n_max = 40),
    slice_rows(live, 61:100)
  )
  expect_equal(
    read_ours(path, skip = 2080),
    slice_rows(live, 2081:2088)
  )
  expect_equal(
    read_ours(path, n_max = 0),
    slice_rows(live, 0)
  )
})

test_that("SAS MONNAME columns are dates (haven returns the SAS day count)", {
  path <- fixture("sas", "data_pandas", "productsales.sas7bdat")

  expected <- read_haven(path)
  expected$MONTH <- as.Date(expected$MONTH, origin = "1960-01-01")

  expect_equal(
    read_ours(path),
    expected
  )
})

test_that("a SAS file with no variables reads as an empty data frame (haven errors)", {
  path <- fixture("sas", "data_pandas", "zero_variables.sas7bdat")

  # haven's ReadStat also prints the parse error to R's standard output.
  expect_output(
    expect_error(haven::read_sas(path)),
    "Error parsing page 0"
  )
  expect_equal(
    read_ours(path),
    data.frame()
  )
})

test_that("catalog_file labels SAS columns like haven", {
  path <- fixture("sas", "haven", "hadley.sas7bdat")
  catalog <- fixture("sas", "haven", "formats.sas7bcat")

  expect_equal(
    read_ours(path, value_labels = TRUE, catalog_file = catalog),
    read_haven(path, value_labels = TRUE, catalog_file = catalog)
  )
})

test_that("catalog_file with value_labels = FALSE keeps the codes", {
  path <- fixture("sas", "haven", "hadley.sas7bdat")
  catalog <- fixture("sas", "haven", "formats.sas7bcat")

  expect_equal(
    read_ours(path, catalog_file = catalog),
    read_ours(path)
  )
})

test_that("catalog_file labels SAS columns with no rows too", {
  path <- fixture("sas", "haven", "hadley.sas7bdat")
  catalog <- fixture("sas", "haven", "formats.sas7bcat")

  expect_identical(
    read_readstat(path, catalog_file = catalog, n_max = 0) |> dtypes(),
    read_readstat(path, catalog_file = catalog) |> dtypes()
  )
})

test_that("labels of SAS special missing values don't apply: the values are null (haven labels them)", {
  path <- fixture("sas", "haven", "tagged-na.sas7bdat")
  catalog <- fixture("sas", "haven", "tagged-na.sas7bcat")
  expected <- read_haven(path, value_labels = TRUE, catalog_file = catalog)

  expect_not_equal(
    read_ours(path, value_labels = TRUE, catalog_file = catalog),
    expected
  )

  expected$x[expected$x %in% c("Apple", "Zebra")] <- NA

  expect_equal(
    read_ours(path, value_labels = TRUE, catalog_file = catalog),
    expected
  )
})
