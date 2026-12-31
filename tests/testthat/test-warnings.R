test_that("compressed SAS rows with a corrupt length are read as SAS does, with a warning", {
  expected <- read_haven(fixture("sas", "data_pandas", "test2.sas7bdat"))
  path <- local_corrupt_sas(c(2, 4))

  expect_warning(
    df <- read_ours(path),
    class = "ferry_warning_corrupt_row_length"
  )
  expect_equal(df, expected)
})

test_that("read warnings have ferry's class ferry_warning", {
  path <- local_corrupt_sas(2)

  expect_warning(
    read_sas(path),
    class = "ferry_warning"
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

test_that("SAS column names past the column text are read from its last block, with a warning", {
  # haven errors.
  path <- withr::local_tempfile(fileext = ".sas7bdat")
  haven::write_sas(data.frame(a = 1:2, b = c("x", "y"), c = 3:4), path)
  expected <- read_haven(path)
  corrupt_sas_column_names(path, c(1, 3))

  expect_warning(
    df <- read_ours(path),
    class = "ferry_warning_column_text_out_of_range"
  )
  expect_equal(df, expected)
})

test_that("the column text warning names the columns", {
  withr::local_dir(withr::local_tempdir())
  haven::write_sas(
    data.frame(a = 1:2, b = c("x", "y"), c = 3:4),
    "names.sas7bdat"
  )
  corrupt_sas_column_names("names.sas7bdat", c(1, 3))

  expect_snapshot(df <- read_sas("names.sas7bdat"))
})

test_that("a warning about metadata names the function called", {
  withr::local_dir(withr::local_tempdir())
  haven::write_sas(data.frame(a = 1:2, b = 3:4), "names.sas7bdat")
  corrupt_sas_column_names("names.sas7bdat", 1)

  expect_snapshot(meta <- read_sas_metadata("names.sas7bdat"))
})

test_that("a SAS catalog block that can't be read in full keeps the labels read, with a warning", {
  # haven errors.
  path <- fixture("sas", "haven", "hadley.sas7bdat")
  catalog <- fixture("sas", "haven", "formats.sas7bcat")
  corrupt <- withr::local_tempfile(fileext = ".sas7bcat")
  file.copy(catalog, corrupt)
  corrupt_catalog_label_count(corrupt, "$GENDER")

  expect_warning(
    df <- read_ours(path, value_labels = TRUE, catalog_file = corrupt),
    class = "ferry_warning_unreadable_catalog_blocks"
  )
  expect_equal(
    df,
    read_haven(path, value_labels = TRUE, catalog_file = catalog)
  )
})

test_that("the catalog warning names the catalog", {
  path <- normalizePath(fixture("sas", "haven", "hadley.sas7bdat"))
  catalog <- normalizePath(fixture("sas", "haven", "formats.sas7bcat"))
  withr::local_dir(withr::local_tempdir())
  file.copy(catalog, "formats.sas7bcat")
  corrupt_catalog_label_count("formats.sas7bcat", "$GENDER")

  expect_snapshot(df <- read_sas(path, catalog_file = "formats.sas7bcat"))
})

test_that("a SAS encoding decoded as another is warned about", {
  withr::local_dir(withr::local_tempdir())
  haven::write_sas(data.frame(x = "abc"), "arabic.sas7bdat")
  set_sas_encoding("arabic.sas7bdat", 70)

  expect_snapshot(df <- read_sas("arabic.sas7bdat"))
})

test_that("an unknown SAS encoding is warned about", {
  withr::local_dir(withr::local_tempdir())
  haven::write_sas(data.frame(x = "abc"), "unknown.sas7bdat")
  set_sas_encoding("unknown.sas7bdat", 99)

  expect_snapshot(df <- read_sas("unknown.sas7bdat"))
})

test_that("a SAS file with no recorded encoding reads without a warning", {
  path <- withr::local_tempfile(fileext = ".sas7bdat")
  haven::write_sas(data.frame(x = "abc"), path)
  set_sas_encoding(path, 0)

  expect_no_warning(read_sas(path))
})

test_that("the invalid text warning counts the values and suggests encoding for Stata", {
  # A Stata 118 file holding Latin-1 text, which haven reads as U+FFFD too.
  local_fixtures_dir()

  expect_snapshot(df <- read_dta("stata/stata1_encoding_118.dta"))
})

test_that("text read in the encoding it's in has no invalid text warning", {
  path <- fixture("stata", "stata1_encoding_118.dta")

  expect_no_warning(df <- read_ours(path, encoding = "latin1"))
  expect_equal(df, read_haven(path, encoding = "latin1"))
})

test_that("the invalid text warning lists only the first five columns", {
  withr::local_dir(withr::local_tempdir())
  text <- c("Dxsseldorf", "ok", "Dxsseldorf")
  haven::write_sav(
    as.data.frame(setNames(rep(list(text), 7), paste0("v", 1:7))),
    "latin1.sav",
    compress = "none"
  )
  patch_file("latin1.sav", "Dxss", charToRaw("D\xfcss"))

  expect_snapshot(df <- read_sav("latin1.sav"))
})

test_that("invalid text in a SAS file is read as U+FFFD, with a warning", {
  path <- withr::local_tempfile(fileext = ".sas7bdat")
  haven::write_sas(data.frame(x = c("Dxsseldorf", "ok")), path)
  patch_file(path, "Dxss", charToRaw("D\xfcss"))

  expect_warning(
    df <- read_ours(path),
    class = "ferry_warning_invalid_text"
  )
  expect_equal(df, data.frame(x = c("D\ufffdsseldorf", "ok")))
})

test_that("invalid text in an xpt file is read as U+FFFD, with a warning", {
  path <- withr::local_tempfile(fileext = ".xpt")
  haven::write_xpt(data.frame(x = c("Dxsseldorf", "ok")), path)
  patch_file(path, "Dxss", charToRaw("D\xfcss"))

  expect_warning(
    df <- read_ours(path),
    class = "ferry_warning_invalid_text"
  )
  expect_equal(df, data.frame(x = c("D\ufffdsseldorf", "ok")))
})
