test_that("the metadata readers are ferry's", {
  readers <- c(
    "read_metadata",
    "read_dta_metadata",
    "read_sas_metadata",
    "read_xpt_metadata",
    "read_sav_metadata",
    "read_por_metadata",
    "read_stata_metadata",
    "read_spss_metadata"
  )

  for (reader in readers) {
    expect_identical(
      getExportedValue("polarsreadstat", reader),
      getExportedValue("ferry", reader)
    )
  }
})

test_that("metadata describes the columns that are read", {
  path <- fixture("spss", "sample.sav")

  expect_identical(
    read_metadata(path)$variables$name,
    names(read_data_polars(path))
  )
})
