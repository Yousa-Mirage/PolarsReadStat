test_that("arguments are checked before reading, naming the function called", {
  withr::local_dir(withr::local_tempdir())
  file.create("data.dta", "data.bin")
  dir.create("folder.dta")

  expect_snapshot(
    {
      read_readstat("missing.dta")
      read_readstat(1)
      read_readstat("folder.dta")
      read_readstat("data.bin")
      read_readstat("data.dta", format = "stat")
      read_readstat("data.dta", skip = -1)
      read_readstat("data.dta", n_max = 1.5)
      read_readstat("data.dta", value_labels = NA)
      read_readstat("data.dta", empty_string_as_null = "yes")
      read_readstat("data.dta", user_na = NA)
      read_readstat("data.dta", threads = 0)
      read_readstat("data.dta", col_select = 1:2)
      read_readstat("data.dta", col_select = character())
      read_readstat("data.dta", col_select = c("a", NA))
      read_readstat("data.dta", col_select = c("a", "b", "a"))
    },
    error = TRUE
  )
})

test_that("reader failures name the file and keep the cause", {
  withr::local_dir(withr::local_tempdir())
  file.create("empty.dta")

  expect_snapshot(
    read_sav("empty.dta"),
    error = TRUE
  )
})

test_that("an unknown column in col_select is an R error naming it", {
  local_fixtures_dir()

  expect_snapshot(
    read_readstat("stata/sample.dta", col_select = "no_such_column"),
    error = TRUE
  )
})

test_that("a corrupt file is an R error, not a crash", {
  local_fixtures_dir()

  expect_snapshot(
    read_readstat("sas/data/invalid_magic_number.err", format = "sas"),
    error = TRUE
  )
})

test_that("metadata reader failures name the file and keep the cause", {
  withr::local_dir(withr::local_tempdir())
  file.create("empty.dta")

  expect_snapshot(
    {
      read_readstat_metadata("missing.dta")
      read_readstat_metadata("empty.dta", format = "stat")
      read_readstat_metadata("empty.dta")
    },
    error = TRUE
  )
})

test_that("metadata errors name the metadata reader called and suggest the others", {
  withr::local_dir(withr::local_tempdir())
  file.create("empty.dta", "data.bin")

  expect_snapshot(
    {
      read_readstat_metadata("data.bin")
      read_sav_metadata("empty.dta")
      read_stata_metadata("missing.dta")
    },
    error = TRUE
  )
})

test_that("read_spss() and read_spss_metadata() need an SPSS extension", {
  withr::local_dir(withr::local_tempdir())
  file.create("data.dta")

  expect_snapshot(
    {
      read_spss("data.dta")
      read_spss_metadata("data.dta")
      read_spss("missing.sav")
      read_spss(1)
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
      read_readstat(data, catalog_file = "missing.sas7bcat")
      read_readstat(not_catalog, catalog_file = data)
      read_readstat(data, catalog_file = not_catalog)
      read_readstat_metadata(data, catalog_file = not_catalog)
    },
    error = TRUE
  )
})

test_that("encoding must be a known encoding and go with a Stata file", {
  local_fixtures_dir()

  expect_snapshot(
    {
      read_readstat("stata/sample.dta", encoding = 1)
      read_readstat("stata/sample.dta", encoding = "klingon")
      read_readstat("stata/sample.dta", encoding = "UTF-16LE")
      read_readstat("spss/sample.sav", encoding = "latin1")
      read_readstat_metadata("spss/sample.sav", encoding = "latin1")
    },
    error = TRUE
  )
})

test_that("missing_codes must be TRUE, FALSE or selected column names", {
  withr::local_dir(withr::local_tempdir())
  file.create("data.dta")

  expect_snapshot(
    {
      read_readstat("data.dta", missing_codes = NA)
      read_readstat("data.dta", missing_codes = 1)
      read_readstat("data.dta", missing_codes = character())
      read_readstat("data.dta", missing_codes = c("a", NA))
      read_readstat("data.dta", missing_codes = c("a", "a"))
    },
    error = TRUE
  )
})

test_that("missing_codes can only name columns in col_select", {
  local_fixtures_dir()

  expect_snapshot(
    read_readstat(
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
      read_xpt("data.xpt", missing_codes = TRUE)
      read_por("data.por", missing_codes = TRUE)
      read_sav("data.sav", missing_codes = TRUE, user_na = TRUE)
    },
    error = TRUE
  )
})

test_that("missing_codes naming a column that isn't in the file is an R error naming it", {
  local_fixtures_dir()

  expect_snapshot(
    read_readstat("stata/missing_test.dta", missing_codes = "no_such_column"),
    error = TRUE
  )
})

test_that("missing_codes naming a column that can't have missing values is an R error", {
  local_fixtures_dir()

  expect_snapshot(
    read_readstat("stata/sample.dta", missing_codes = "col_21"),
    error = TRUE
  )
})

test_that("missing_codes is an R error when the file has a column named like a codes column", {
  withr::local_dir(withr::local_tempdir())
  haven::write_dta(data.frame(x = 1, x_missing = 2), "data.dta")

  expect_snapshot(
    read_readstat("data.dta", missing_codes = TRUE),
    error = TRUE
  )
})
