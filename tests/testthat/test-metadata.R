test_that("variable names, labels and formats match haven", {
  for (file in haven_fixtures()) {
    path <- fixture(file)
    ours <- read_metadata(path)$variables[c("name", "label", "format")]
    expected <- haven_variables(path)

    expect_equal(
      ours,
      expected
    )
  }
})

test_that("value labels match haven", {
  for (file in haven_fixtures()) {
    path <- fixture(file)

    expect_equal(
      read_metadata(path)$value_labels,
      haven_value_labels(path)
    )
  }
})

test_that("labels of Stata missing values are keyed by Stata's notation", {
  path <- fixture("stata", "missing_test.dta")

  expect_equal(
    read_metadata(path)$value_labels,
    data.frame(variable = "var1", value = ".a", label = "missing")
  )
})

test_that("dataset labels match haven", {
  for (file in haven_fixtures()) {
    path <- fixture(file)
    df <- haven_reader(path)(path, n_max = 0)

    expect_identical(
      read_metadata(path)$label,
      attr(df, "label", exact = TRUE) %||% NA_character_
    )
  }
})

test_that("n_rows is the number of rows read", {
  for (file in haven_fixtures(c("dta", "sas7bdat", "sav", "zsav"))) {
    path <- fixture(file)

    expect_identical(
      read_metadata(path)$n_rows,
      as.double(read_readstat(path)$height)
    )
  }
})

test_that("n_rows is NA for SAS transport and SPSS portable files, which don't record it", {
  for (file in haven_fixtures(c("xpt", "por"))) {
    expect_identical(
      read_metadata(fixture(file))$n_rows,
      NA_real_
    )
  }
})

test_that("SPSS user-defined missing values match haven", {
  for (file in haven_fixtures(c("sav", "zsav", "por"))) {
    path <- fixture(file)
    expected <- haven_missing_values(path)

    expect_equal(
      read_metadata(path)$variables[names(expected)],
      expected
    )
  }
})

test_that("open-ended SPSS missing ranges (LO THRU x, x THRU HI) have infinite ends", {
  path <- withr::local_tempfile(fileext = ".sav")
  haven::write_sav(
    data.frame(
      lo = haven::labelled_spss(c(1, 2), na_range = c(-Inf, 0)),
      hi = haven::labelled_spss(c(1, 2), na_range = c(9, Inf))
    ),
    path
  )
  cols <- c("name", "missing_range_low", "missing_range_high")

  expect_equal(
    read_metadata(path)$variables[cols],
    data.frame(
      name = c("lo", "hi"),
      missing_range_low = c(-Inf, 9),
      missing_range_high = c(0, Inf)
    )
  )
})

test_that("an SPSS file's metadata includes its encoding and display settings", {
  path <- fixture("spss", "sample.sav")
  variables <- data.frame(
    name = c("mychar", "mynum", "mydate", "dtime", "mylabl", "myord", "mytime"),
    label = c(
      "character",
      "numeric",
      "date",
      "datetime",
      "labeled",
      "ordinal",
      "time"
    ),
    format = c("A1", "F8.2", "EDATE10", "DATETIME20", "F8.2", "F8.2", "TIME8")
  )
  variables$missing_values <- vctrs::list_of(
    !!!vector("list", 7),
    .ptype = character()
  )
  variables$missing_range_low <- NA_real_
  variables$missing_range_high <- NA_real_
  variables$measure <- c(
    "Nominal",
    "Scale",
    "Scale",
    "Scale",
    "Scale",
    "Ordinal",
    "Scale"
  )
  variables$display_width <- c(9L, 8L, 8L, 14L, 8L, 8L, 8L)
  variables$alignment <- c("Left", rep("Right", 6))

  expect_equal(
    read_metadata(path),
    list(
      format = "spss",
      n_rows = 5,
      label = NA_character_,
      encoding = "windows-1252",
      variables = variables,
      value_labels = data.frame(
        variable = c("mylabl", "mylabl", "myord", "myord", "myord"),
        value = c("1", "2", "1", "2", "3"),
        label = c("Male", "Female", "low", "medium", "high")
      )
    )
  )
})

test_that("a SAS file with no variables has empty metadata tables (haven errors)", {
  path <- fixture("sas", "data_pandas", "zero_variables.sas7bdat")
  meta <- read_metadata(path)

  # The file records one row, which has no values.
  expect_equal(
    meta[c("format", "n_rows", "label", "encoding")],
    list(
      format = "sas",
      n_rows = 1,
      label = NA_character_,
      encoding = "ISO-8859-1"
    )
  )
  expect_equal(
    meta$variables,
    read_metadata(fixture("spss", "sample.sav"))$variables[0, ]
  )
  expect_equal(
    meta$value_labels,
    data.frame(variable = character(), value = character(), label = character())
  )
})

test_that("a SAS catalog gives the value labels of the columns using its formats", {
  path <- fixture("sas", "haven", "hadley.sas7bdat")
  catalog <- fixture("sas", "haven", "formats.sas7bcat")

  expect_equal(
    read_metadata(path, catalog_file = catalog)$value_labels,
    data.frame(
      variable = c("workshop", "workshop", "gender", "gender"),
      value = c("1", "2", "f", "m"),
      label = c("R", "SAS", "Female", "Male")
    )
  )
})

test_that("labels of SAS special missing values are keyed by SAS's notation", {
  path <- fixture("sas", "haven", "tagged-na.sas7bdat")
  catalog <- fixture("sas", "haven", "tagged-na.sas7bcat")

  expect_equal(
    read_metadata(path, catalog_file = catalog)$value_labels,
    data.frame(
      variable = "x",
      value = c(".A", ".Z"),
      label = c("Apple", "Zebra")
    )
  )
})

test_that("encoding decodes the labels of a Stata 13 file and is reported", {
  path <- withr::local_tempfile(fileext = ".dta")
  write_gbk_dta(path)
  meta <- read_metadata(path, encoding = "gbk")

  expect_identical(meta$encoding, "GBK")
  expect_equal(
    meta$variables$label,
    c("\u5317\u4eac", NA)
  )
  expect_equal(
    meta$value_labels,
    data.frame(variable = "num", value = "1", label = "\u5317\u4eac")
  )
})

test_that("a Stata 13 file's encoding is Windows-1252 by default", {
  path <- withr::local_tempfile(fileext = ".dta")
  write_gbk_dta(path)

  expect_identical(read_metadata(path)$encoding, "windows-1252")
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
      read_metadata(path, reader = get(reader)),
      read_metadata(path)
    )
  }
})

test_that("format-specific metadata readers ignore the extension", {
  path <- withr::local_tempfile(fileext = ".bin")
  file.copy(fixture("stata", "sample.dta"), path)

  expect_equal(
    read_metadata(path, reader = read_dta_metadata),
    read_metadata(fixture("stata", "sample.dta"))
  )
})

test_that("read_spss_metadata() reads .sav, .zsav and .por files", {
  for (file in c("sample.sav", "sample.zsav", "sample.por")) {
    path <- fixture("spss", file)

    expect_equal(
      read_metadata(path, reader = read_spss_metadata),
      read_metadata(path)
    )
  }
})

test_that("read_sas_metadata() passes on catalog_file", {
  path <- fixture("sas", "haven", "hadley.sas7bdat")
  catalog <- fixture("sas", "haven", "formats.sas7bcat")

  expect_equal(
    read_metadata(path, catalog_file = catalog, reader = read_sas_metadata),
    read_metadata(path, catalog_file = catalog)
  )
})

test_that("read_dta_metadata() passes on encoding", {
  path <- withr::local_tempfile(fileext = ".dta")
  write_gbk_dta(path)

  expect_equal(
    read_metadata(path, encoding = "GBK", reader = read_dta_metadata),
    read_metadata(path, encoding = "GBK")
  )
})
