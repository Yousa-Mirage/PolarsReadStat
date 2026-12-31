test_that("arguments are checked before reading, naming the function called", {
  withr::local_dir(withr::local_tempdir())
  file.create("data.dta", "data.bin")
  dir.create("folder.dta")

  expect_snapshot(
    {
      read_data_polars("missing.dta")
      read_data_polars(1)
      read_data_polars("folder.dta")
      read_data_polars("data.bin")
      read_data_polars("data.dta", format = "stat")
      read_data_polars("data.dta", skip = -1)
      read_data_polars("data.dta", n_max = 1.5)
      read_data_polars("data.dta", value_labels = NA)
      read_data_polars("data.dta", empty_string_as_null = "yes")
      read_data_polars("data.dta", user_na = NA)
      read_data_polars("data.dta", threads = 0)
      read_data_polars("data.dta", col_select = 1:2)
      read_data_polars("data.dta", col_select = character())
      read_data_polars("data.dta", col_select = c("a", NA))
      read_data_polars("data.dta", col_select = c("a", "b", "a"))
    },
    error = TRUE
  )
})

test_that("arguments after path must be named", {
  local_fixtures_dir()

  expect_snapshot(
    {
      read_data_polars("stata/sample.dta", "col_1")
      read_dta_polars("stata/sample.dta", "col_1")
      read_data_polars("stata/sample.dta", nmax = 10)
    },
    error = TRUE
  )
})

test_that("reader failures name the file and keep the cause", {
  withr::local_dir(withr::local_tempdir())
  file.create("empty.dta")

  expect_snapshot(
    read_sav_polars("empty.dta"),
    error = TRUE
  )
})

test_that("an unknown column in col_select is an R error naming it", {
  local_fixtures_dir()

  expect_snapshot(
    read_data_polars("stata/sample.dta", col_select = "no_such_column"),
    error = TRUE
  )
})

test_that("a corrupt file is an R error, not a crash", {
  local_fixtures_dir()

  expect_snapshot(
    read_data_polars("sas/data/invalid_magic_number.err", format = "sas"),
    error = TRUE
  )
})

test_that("read_spss_polars() needs an SPSS extension", {
  withr::local_dir(withr::local_tempdir())
  file.create("data.dta")

  expect_snapshot(
    {
      read_spss_polars("data.dta")
      read_spss_polars("missing.sav")
      read_spss_polars(1)
    },
    error = TRUE
  )
})

test_that("catalog_file must exist, be a catalog and go with a SAS file", {
  local_fixtures_dir()
  data <- "sas/haven/hadley.sas7bdat"
  not_catalog <- "stata/sample.dta"

  expect_snapshot(
    {
      read_data_polars(data, catalog_file = "missing.sas7bcat")
      read_data_polars(not_catalog, catalog_file = data)
      read_data_polars(data, catalog_file = not_catalog)
    },
    error = TRUE
  )
})

test_that("encoding must be a known encoding and go with a Stata file", {
  local_fixtures_dir()

  expect_snapshot(
    {
      read_data_polars("stata/sample.dta", encoding = 1)
      read_data_polars("stata/sample.dta", encoding = "klingon")
      read_data_polars("stata/sample.dta", encoding = "UTF-16LE")
      read_data_polars("spss/sample.sav", encoding = "latin1")
    },
    error = TRUE
  )
})

test_that("missing_codes must be TRUE, FALSE or selected column names", {
  withr::local_dir(withr::local_tempdir())
  file.create("data.dta")

  expect_snapshot(
    {
      read_data_polars("data.dta", missing_codes = NA)
      read_data_polars("data.dta", missing_codes = 1)
      read_data_polars("data.dta", missing_codes = character())
      read_data_polars("data.dta", missing_codes = c("a", NA))
      read_data_polars("data.dta", missing_codes = c("a", "a"))
    },
    error = TRUE
  )
})

test_that("missing_codes can only name columns in col_select", {
  local_fixtures_dir()

  expect_snapshot(
    read_data_polars(
      "stata/missing_test.dta",
      col_select = "var1",
      missing_codes = c("var2", "var3")
    ),
    error = TRUE
  )
})

test_that("missing_codes doesn't go with transport and portable files or user_na", {
  withr::local_dir(withr::local_tempdir())
  file.create("data.xpt", "data.por", "data.sav")

  expect_snapshot(
    {
      read_xpt_polars("data.xpt", missing_codes = TRUE)
      read_por_polars("data.por", missing_codes = TRUE)
      read_sav_polars("data.sav", missing_codes = TRUE, user_na = TRUE)
    },
    error = TRUE
  )
})

test_that("missing_codes naming a column that isn't in the file is an R error naming it", {
  local_fixtures_dir()

  expect_snapshot(
    read_data_polars(
      "stata/missing_test.dta",
      missing_codes = "no_such_column"
    ),
    error = TRUE
  )
})

test_that("missing_codes naming a column that can't have missing values is an R error", {
  local_fixtures_dir()

  expect_snapshot(
    read_data_polars("stata/sample.dta", missing_codes = "col_21"),
    error = TRUE
  )
})

test_that("missing_codes is an R error when the file has a column named like a codes column", {
  withr::local_dir(withr::local_tempdir())
  haven::write_dta(data.frame(x = 1, x_missing = 2), "data.dta")

  expect_snapshot(
    read_data_polars("data.dta", missing_codes = TRUE),
    error = TRUE
  )
})
