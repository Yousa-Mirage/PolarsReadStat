test_that("variables match haven", {
  for (file in haven_fixtures()) {
    path <- fixture(file)

    expect_equal(
      read_readstat_metadata(path)$variables,
      haven_variables(path)
    )
  }
})

test_that("variables are named after haven's columns", {
  for (file in haven_fixtures()) {
    path <- fixture(file)

    expect_equal(
      rownames(read_readstat_metadata(path)$variables),
      names(haven_reader(path)(path, n_max = 0))
    )
  }
})

test_that("value labels match haven's labels of values", {
  for (file in haven_fixtures()) {
    path <- fixture(file)

    expect_equal(
      read_readstat_metadata(path)$value_labels,
      haven_value_labels(path)
    )
  }
})

test_that("missing labels match haven's labels of tagged NAs", {
  for (file in haven_fixtures()) {
    path <- fixture(file)

    expect_equal(
      read_readstat_metadata(path)$missing_labels,
      haven_missing_labels(path)
    )
  }
})

test_that("labels of Stata special missing values are keyed by their codes", {
  path <- fixture("stata", "missing_test.dta")

  expect_equal(
    read_readstat_metadata(path)$missing_labels,
    list(var1 = c(missing = ".a"))
  )
})

test_that("dataset labels match haven", {
  for (file in haven_fixtures()) {
    path <- fixture(file)
    df <- haven_reader(path)(path, n_max = 0)

    expect_equal(
      read_readstat_metadata(path)$label,
      attr(df, "label", exact = TRUE) %||% NA_character_
    )
  }
})

test_that("n_rows is the number of rows haven reads", {
  for (file in haven_fixtures(c("dta", "sas7bdat", "sav", "zsav"))) {
    path <- fixture(file)

    expect_equal(
      read_readstat_metadata(path)$n_rows,
      nrow(haven_reader(path)(path))
    )
  }
})

test_that("n_rows is NA for SAS transport v5 and SPSS portable files, which don't record it", {
  for (file in c("sas/xpt/sample.xpt", "spss/sample.por")) {
    expect_identical(
      read_readstat_metadata(fixture(file))$n_rows,
      NA_real_
    )
  }
})

test_that("n_rows is the number of rows a SAS transport v8 file records", {
  path <- withr::local_tempfile(fileext = ".xpt")
  haven::write_xpt(data.frame(x = 1:12), path, version = 8, name = "rows")

  expect_identical(read_readstat_metadata(path)$n_rows, 12)
})

test_that("SPSS user-defined missing values match haven's na_values and na_range", {
  for (file in haven_fixtures(c("sav", "zsav", "por"))) {
    path <- fixture(file)

    expect_equal(
      read_readstat_metadata(path)[c("na_values", "na_range")],
      list(
        na_values = haven_attribute(path, "na_values", user_na = TRUE),
        na_range = haven_attribute(path, "na_range", user_na = TRUE)
      )
    )
  }
})

test_that("open-ended SPSS missing ranges (LO THRU x, x THRU HI) match haven's", {
  path <- withr::local_tempfile(fileext = ".sav")
  haven::write_sav(
    data.frame(
      lo = haven::labelled_spss(c(1, 2), na_range = c(-Inf, 0)),
      hi = haven::labelled_spss(c(1, 2), na_range = c(9, Inf))
    ),
    path
  )

  expect_equal(
    read_readstat_metadata(path)$na_range,
    haven_attribute(path, "na_range", user_na = TRUE)
  )
})

test_that("an SPSS file's encoding is the one its header records", {
  path <- fixture("spss", "sample.sav")

  # haven doesn't report the encoding.
  expect_identical(
    read_readstat_metadata(path)$encoding,
    "windows-1252"
  )
})

test_that("a SAS file with no variables has empty metadata (haven errors)", {
  path <- fixture("sas", "data_pandas", "zero_variables.sas7bdat")
  sample <- read_readstat_metadata(fixture("spss", "sample.sav"))

  # The file records one row, which has no values.
  expect_equal(
    read_readstat_metadata(path),
    structure(
      list(
        format = "sas",
        n_rows = 1,
        label = NA_character_,
        encoding = "ISO-8859-1",
        variables = sample$variables[0, ],
        value_labels = named_list(),
        missing_labels = named_list(),
        na_values = named_list(),
        na_range = named_list()
      ),
      class = c("readstat_metadata", "ferry_metadata")
    )
  )
})

test_that("a SAS catalog gives the value labels haven gives", {
  path <- fixture("sas", "haven", "hadley.sas7bdat")
  catalog <- fixture("sas", "haven", "formats.sas7bcat")

  expect_equal(
    read_readstat_metadata(path, catalog_file = catalog)$value_labels,
    haven_value_labels(path, catalog_file = catalog)
  )
})

test_that("a SAS catalog gives the missing labels haven gives", {
  path <- fixture("sas", "haven", "tagged-na.sas7bdat")
  catalog <- fixture("sas", "haven", "tagged-na.sas7bcat")

  expect_equal(
    read_readstat_metadata(path, catalog_file = catalog)$missing_labels,
    haven_missing_labels(path, catalog_file = catalog)
  )
})

test_that("labels of SAS special missing values are keyed by their upper-case codes", {
  path <- fixture("sas", "haven", "tagged-na.sas7bdat")
  catalog <- fixture("sas", "haven", "tagged-na.sas7bcat")

  expect_equal(
    read_readstat_metadata(path, catalog_file = catalog)$missing_labels,
    list(x = c(Apple = ".A", Zebra = ".Z"))
  )
})

test_that("encoding decodes the variables of a Stata 13 file like haven", {
  path <- withr::local_tempfile(fileext = ".dta")
  write_gbk_dta(path)

  expect_equal(
    read_readstat_metadata(path, encoding = "GBK")$variables,
    haven_variables(path, encoding = "GBK")
  )
})

test_that("encoding decodes the value labels of a Stata 13 file like haven", {
  path <- withr::local_tempfile(fileext = ".dta")
  write_gbk_dta(path)

  expect_equal(
    read_readstat_metadata(path, encoding = "GBK")$value_labels,
    haven_value_labels(path, encoding = "GBK")
  )
})

test_that("a Stata 13 file's encoding is reported as the one given", {
  path <- withr::local_tempfile(fileext = ".dta")
  write_gbk_dta(path)

  expect_identical(
    read_readstat_metadata(path, encoding = "gbk")$encoding,
    "GBK"
  )
})

test_that("a Stata 13 file's encoding is Windows-1252 by default", {
  path <- withr::local_tempfile(fileext = ".dta")
  write_gbk_dta(path)

  expect_identical(
    read_readstat_metadata(path)$encoding,
    "windows-1252"
  )
})

test_that("format-specific metadata readers read like read_readstat_metadata()", {
  files <- c(
    read_dta_metadata = "stata/sample.dta",
    read_stata_metadata = "stata/sample.dta",
    read_sas_metadata = "sas/haven/hadley.sas7bdat",
    read_xpt_metadata = "sas/xpt/sample.xpt",
    read_sav_metadata = "spss/sample.sav",
    read_por_metadata = "spss/sample.por"
  )
  for (reader in names(files)) {
    path <- fixture(files[[reader]])

    expect_equal(
      get(reader)(path),
      read_readstat_metadata(path)
    )
  }
})

test_that("format-specific metadata readers ignore the extension", {
  path <- withr::local_tempfile(fileext = ".bin")
  file.copy(fixture("stata", "sample.dta"), path)

  expect_equal(
    read_dta_metadata(path),
    read_readstat_metadata(fixture("stata", "sample.dta"))
  )
})

test_that("read_spss_metadata() reads .sav, .zsav and .por files", {
  for (file in c("sample.sav", "sample.zsav", "sample.por")) {
    path <- fixture("spss", file)

    expect_equal(
      read_spss_metadata(path),
      read_readstat_metadata(path)
    )
  }
})

test_that("read_sas_metadata() passes on catalog_file", {
  path <- fixture("sas", "haven", "hadley.sas7bdat")
  catalog <- fixture("sas", "haven", "formats.sas7bcat")

  expect_equal(
    read_sas_metadata(path, catalog_file = catalog),
    read_readstat_metadata(path, catalog_file = catalog)
  )
})

test_that("read_dta_metadata() passes on encoding", {
  path <- withr::local_tempfile(fileext = ".dta")
  write_gbk_dta(path)

  expect_equal(
    read_dta_metadata(path, encoding = "GBK"),
    read_readstat_metadata(path, encoding = "GBK")
  )
})

test_that("metadata has the same shape for every format", {
  expect_snapshot(
    {
      read_readstat_metadata(fixture("spss", "sample.sav")) |>
        unclass() |>
        str()
      read_readstat_metadata(fixture("stata", "missing_test.dta")) |>
        unclass() |>
        str()
      read_readstat_metadata(fixture("stata", "sample.dta")) |>
        unclass() |>
        str()
      read_readstat_metadata(fixture("sas", "xpt", "sample.xpt")) |>
        unclass() |>
        str()
    }
  )
})

test_that("metadata prints its file, counts and first variables", {
  meta <- read_readstat_metadata(fixture("spss", "sample.sav"))

  expect_snapshot({
    meta
    print(meta, n = 3)
    read_readstat_metadata(fixture("sas", "xpt", "sample.xpt"))
  })
})
