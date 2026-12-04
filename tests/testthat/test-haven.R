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

# Files haven can't read at all. Each has its own test in test-sas.R or
# test-stata.R.
haven_cannot_read <- c(
  file.path("stata", paste0(names(stata_twins), ".dta")),
  "sas/data_pandas/zero_variables.sas7bdat"
)

test_that("every fixture is read like haven reads it", {
  files <- list.files(
    fixture(),
    pattern = "[.](dta|sas7bdat|sav|zsav|xpt|por)$",
    recursive = TRUE
  )

  for (file in setdiff(files, c(differs_from_haven, haven_cannot_read))) {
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
