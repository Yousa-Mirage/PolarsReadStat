# Compare polarsreadstat against haven. Usage: Rscript bench/bench.R <data_dir>
library(polarsreadstat)

args <- commandArgs(trailingOnly = TRUE)
data_dir <- if (length(args) >= 1) {
  args[[1]]
} else {
  file.path(tempdir(), "prs-bench")
}

cases <- list(
  dta = list(haven = haven::read_dta),
  sav = list(haven = haven::read_sav),
  zsav = list(haven = haven::read_sav),
  xpt = list(haven = haven::read_xpt),
  sas7bdat = list(haven = haven::read_sas)
)
cols <- c("id", "x1", "s1")
res <- list()
for (ext in names(cases)) {
  f <- file.path(data_dir, paste0("big.", ext))
  if (!file.exists(f)) {
    next
  }
  hv <- cases[[ext]]$haven
  b <- bench::mark(
    haven_full = hv(f),
    prs_full = read_readstat(f),
    haven_cols = hv(f, col_select = tidyselect::all_of(cols)),
    prs_cols = read_readstat(f, col_select = cols),
    prs_full_1thread = read_readstat(f, threads = 1),
    check = FALSE,
    min_iterations = 3,
    max_iterations = 5,
    filter_gc = FALSE
  )
  res[[ext]] <- data.frame(
    format = ext,
    expression = as.character(b$expression),
    median_s = round(as.numeric(b$median), 3),
    mem_mb = round(as.numeric(b$mem_alloc) / 2^20, 1)
  )
}
out <- do.call(rbind, res)
print(out, row.names = FALSE)
