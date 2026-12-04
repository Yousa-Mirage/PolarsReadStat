test_that("arguments are checked before reading, naming the function called", {
  withr::local_dir(withr::local_tempdir())
  file.create("data.dta", "data.bin")
  dir.create("folder.dta")

  expect_snapshot(error = TRUE, {
    read_readstat("missing.dta")
    read_readstat(1)
    read_readstat("folder.dta")
    read_readstat("data.bin")
    read_readstat("data.dta", format = "stat")
    read_dta("data.dta", skip = -1)
    read_readstat("data.dta", n_max = 1.5)
    read_readstat("data.dta", n_max = Inf)
    read_readstat("data.dta", value_labels = NA)
    read_readstat("data.dta", empty_string_as_null = "yes")
    read_readstat("data.dta", threads = 0)
    read_readstat("data.dta", col_select = 1:2)
    read_readstat("data.dta", col_select = character())
    read_readstat("data.dta", col_select = c("a", NA))
    read_readstat("data.dta", col_select = c("a", "b", "a"))
  })
})

test_that("reader failures name the file and keep the cause", {
  withr::local_dir(withr::local_tempdir())
  file.create("empty.dta")

  expect_snapshot(error = TRUE, read_sav("empty.dta"))
})

test_that("unknown columns and corrupt files are R errors, not crashes", {
  path <- fixture("stata", "sample.dta")
  skip_if_no_fixture(path)
  expect_error(
    read_readstat(path, col_select = "no_such_column"),
    "no_such_column"
  )

  bad <- fixture("sas", "data", "invalid_magic_number.err")
  skip_if_no_fixture(bad)
  expect_error(read_readstat(bad, format = "sas"), "magic number")
})
