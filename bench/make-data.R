# Write the benchmark files with haven.
#
# Usage, from the package root:
#   Rscript bench/make-data.R [out_dir] [scale]
#
# `scale` (default 1) multiplies the row counts. At scale 1 the files take
# about 6 GB:
#
# * `mixed`: 2 million rows of typical survey data: an id, 8 doubles, 4
#   integer codes, 3 short strings with missing values, a date and a labelled
#   integer. In every format haven writes (.dta, .sav, .zsav, .xpt,
#   .sas7bdat; the transport and SAS files without the labels).
# * `wide`: 20,000 rows and 2,000 columns (1,900 doubles, 50 strings, 50
#   labelled integers): per-column costs. Stata, SPSS and SAS.
# * `strings`: 1 million rows of 3 long strings (~150 characters, some
#   non-ASCII): text decoding. Stata, SPSS and SAS.
# * `clinical`: 600,000 rows like those of laboratory data of clinical trials:
#   text much shorter than its columns are wide, and numbers of few digits with
#   missing values. SAS, also compressed (`-char` and `-binary`).

# The results also have a real file, which isn't made here: the SPSS file of the
# RAND HRS Longitudinal File 2022 (V1), `randhrs1992_2022v1.sav` (1 GB, 45,234
# rows and 19,880 columns). It is free after registering at
# https://hrsdata.isr.umich.edu/data-products/rand. Put it in `out_dir`.

args <- commandArgs(trailingOnly = TRUE)
out_dir <- if (length(args) >= 1L) {
  args[[1L]]
} else {
  file.path(tempdir(), "prs-bench")
}
scale <- if (length(args) >= 2L) as.numeric(args[[2L]]) else 1
dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)
set.seed(1)

labelled_codes <- function(n) {
  haven::labelled(sample.int(3L, n, TRUE), c(low = 1L, mid = 2L, high = 3L))
}

write_all <- function(df, name, formats) {
  # SAS files can't hold value labels.
  unlabelled <- haven::zap_labels(df)
  for (format in formats) {
    path <- file.path(out_dir, paste0(name, ".", format))
    switch(
      format,
      dta = haven::write_dta(df, path),
      sav = haven::write_sav(df, path),
      zsav = haven::write_sav(df, path, compress = "zsav"),
      xpt = haven::write_xpt(unlabelled, path, version = 8),
      # write_sas() is deprecated (SAS can't read its files back), but
      # ReadStat and polarsreadstat can, and there's no other way to write
      # a .sas7bdat from R.
      sas7bdat = suppressWarnings(haven::write_sas(unlabelled, path))
    )
  }
}

# mixed
n <- 2e6 * scale
mixed <- data.frame(id = seq_len(n))
for (i in 1:8) {
  mixed[[paste0("x", i)]] <- rnorm(n)
}
for (i in 1:4) {
  mixed[[paste0("k", i)]] <- sample.int(1000L, n, replace = TRUE)
}
for (i in 1:3) {
  mixed[[paste0("s", i)]] <- sample(
    c("alpha", "beta", "gamma", "delta", NA),
    n,
    TRUE
  )
}
mixed$d <- as.Date("2000-01-01") + sample.int(9000L, n, replace = TRUE)
mixed$g <- labelled_codes(n)
write_all(mixed, "mixed", c("dta", "sav", "zsav", "xpt", "sas7bdat"))
rm(mixed)

# wide
n <- 2e4 * scale
wide <- as.data.frame(matrix(rnorm(n * 1900), n))
names(wide) <- paste0("v", seq_len(ncol(wide)))
for (i in 1:50) {
  wide[[paste0("s", i)]] <- sample(c("alpha", "beta", NA), n, TRUE)
}
for (i in 1:50) {
  wide[[paste0("g", i)]] <- labelled_codes(n)
}
write_all(wide, "wide", c("dta", "sav", "sas7bdat"))
rm(wide)

# strings
n <- 1e6 * scale
words <- c(
  "lorem",
  "ipsum",
  "dolor",
  "sit",
  "amet",
  "adipiscing",
  "\u00e9lan",
  "caf\u00e9"
)
sentences <- function() {
  vapply(
    seq_len(2000),
    function(i) paste(sample(words, 25, TRUE), collapse = " "),
    ""
  )
}
strings <- data.frame(
  id = seq_len(n),
  a = sample(sentences(), n, TRUE),
  b = sample(sentences(), n, TRUE),
  c = sample(sentences(), n, TRUE)
)
write_all(strings, "strings", c("dta", "sav", "sas7bdat"))

# clinical
n <- 6e5 * scale
or_na <- function(x, share) {
  x[runif(n) < share] <- NA
  x
}
clinical <- data.frame(
  USUBJID = sprintf("STUDY-01-%05d", sort(sample.int(2e4, n, TRUE))),
  SEQ = seq_len(n),
  TEST = sample(
    c("Alanine Aminotransferase", "Glucose", "Sodium", "Hemoglobin A1C"),
    n,
    TRUE
  ),
  VISIT = sample(
    c("SCREENING", "BASELINE", "WEEK 2", "WEEK 4", "UNSCHEDULED VISIT 3.01"),
    n,
    TRUE
  ),
  STAT = sample(c("", "", "", "NOT DONE"), n, TRUE),
  NOTE = ifelse(
    runif(n) < 0.02,
    paste("Repeated because of hemolysis, sample", seq_len(n)),
    ""
  ),
  VALUE = or_na(round(rnorm(n, 50, 9), 1), 0.1),
  LOW = or_na(rep(3.5, n), 0.3),
  HIGH = or_na(rep(10, n), 0.3),
  DAY = or_na(as.numeric(sample(-20:200, n, TRUE)), 0.05)
)
widths <- c(USUBJID = 40, TEST = 100, VISIT = 200, STAT = 200, NOTE = 200)
for (name in names(widths)) {
  attr(clinical[[name]], "width") <- widths[[name]]
}
write_all(clinical, "clinical", c("xpt", "sas7bdat"))
for (compress in c("char", "binary")) {
  path <- file.path(out_dir, paste0("clinical-", compress, ".sas7bdat"))
  suppressWarnings(haven::write_sas(clinical, path, compress = compress))
}

files <- list.files(out_dir, full.names = TRUE)
print(data.frame(
  file = basename(files),
  size_mb = round(file.size(files) / 2^20)
))
