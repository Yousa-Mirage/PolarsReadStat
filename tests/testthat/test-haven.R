# Files that differ from haven on purpose. Each difference is pinned by its own
# test in test-sas.R or test-stata.R, which also checks the file's other
# columns against haven.
differs_from_haven <- c(
  "sas/data_pandas/load_log.sas7bdat",
  "sas/data_pandas/productsales.sas7bdat",
  "stata/stata13_dates.dta",
  "stata/stata2_113.dta",
  "stata/stata2_114.dta",
  "stata/stata2_115.dta",
  "stata/stata2_117.dta",
  "stata/stata9_115.dta",
  "stata/stata9_117.dta",
  "stata/stata12_119.dta",
  "stata/stata14_119.dta",
  "stata/stata16_119.dta",
  "stata/stata16_be_119.dta",
  "stata/stata1_encoding_118.dta"
)

test_that("every fixture is read like haven reads it", {
  for (file in setdiff(haven_fixtures(), differs_from_haven)) {
    path <- fixture(file)

    expect_equal(
      read_ours(path),
      read_haven(path)
    )
  }
})

test_that("empty_string_as_null = FALSE keeps empty strings like haven", {
  files <- c(
    "sas/data_pandas/test1.sas7bdat",
    "spss/sample_missing.sav",
    "stata/stata12_118.dta"
  )

  for (file in files) {
    path <- fixture(file)

    expect_equal(
      read_ours(path, empty_string_as_null = FALSE),
      read_haven(path, empty_string_as_null = FALSE)
    )
  }
})

test_that("value labels are returned like haven::as_factor()", {
  for (file in c("sample.sav", "sample.por")) {
    path <- fixture("spss", file)

    expect_equal(
      read_ours(path, value_labels = TRUE),
      read_haven(path, value_labels = TRUE)
    )
  }
})

test_that("datetimes keep their clock time in any session time zone, like haven", {
  path <- fixture("spss", "datetime.sav")
  withr::local_timezone("Asia/Shanghai")

  expect_equal(
    read_ours(path),
    read_haven(path)
  )
})

test_that("user_na = TRUE keeps SPSS user-defined missing values like haven", {
  for (file in haven_fixtures(c("sav", "zsav", "por"))) {
    path <- fixture(file)

    expect_equal(
      read_ours(path, user_na = TRUE),
      read_haven(path, user_na = TRUE)
    )
  }
})

test_that("user_na = TRUE with value labels returns kept missing values' labels like haven", {
  for (file in haven_fixtures(c("sav", "zsav", "por"))) {
    path <- fixture(file)

    expect_equal(
      read_ours(path, value_labels = TRUE, user_na = TRUE),
      read_haven(path, value_labels = TRUE, user_na = TRUE)
    )
  }
})

test_that("user-defined missing values are null by default, unlike with user_na = TRUE", {
  path <- fixture("spss", "sample_missing.sav")

  expect_equal(
    read_ours(path),
    read_haven(path)
  )
  expect_not_equal(
    read_ours(path),
    read_ours(path, user_na = TRUE)
  )
})
