# Compare polarsreadstat with haven on the files bench/make-data.R writes.
#
# Usage, from the package root, against installed packages, with
# ferry built in release mode (as `just install` in its repository does):
#   R CMD INSTALL -l /tmp/prs-lib .
#   R_LIBS=/tmp/prs-lib Rscript bench/bench.R [data_dir] [out_dir]
#
# For each file it times, as the median of 3 to 10 runs:
#
# * `full`: reading the whole file, with haven and with polarsreadstat (into
#   a Polars DataFrame, and on to an R data frame with as.data.frame());
# * `3 columns`: reading 3 of the columns (`col_select`);
# * `1 thread`: polarsreadstat's full read on one thread.
#
# Writes `results.csv` and `session.csv` (machine and package versions) to
# `out_dir` (default `bench/`), which README.qmd reads.

library(polarsreadstat)

args <- commandArgs(trailingOnly = TRUE)
data_dir <- if (length(args) >= 1L) {
  args[[1L]]
} else {
  file.path(tempdir(), "prs-bench")
}
out_dir <- if (length(args) >= 2L) args[[2L]] else "bench"

haven_readers <- list(
  dta = haven::read_dta,
  sav = haven::read_sav,
  zsav = haven::read_sav,
  xpt = haven::read_xpt,
  sas7bdat = haven::read_sas
)
files <- list.files(
  data_dir,
  pattern = "[.](dta|sav|zsav|xpt|sas7bdat)$",
  full.names = TRUE
)
if (length(files) == 0L) {
  stop(
    "No benchmark files in '",
    data_dir,
    "'; run bench/make-data.R first.",
    call. = FALSE
  )
}

time_median <- function(...) {
  b <- bench::mark(
    ...,
    check = FALSE,
    min_iterations = 3,
    max_iterations = 10,
    filter_gc = FALSE,
    time_unit = "s"
  )
  stats::setNames(as.numeric(b$median), names(list(...)))
}

results <- list()
for (path in files) {
  ext <- tools::file_ext(path)
  haven_read <- haven_readers[[ext]]
  meta <- read_metadata(path)
  cols <- utils::head(meta$variables$name, 3)
  message("Timing ", basename(path))

  full <- time_median(
    haven = haven_read(path),
    polarsreadstat = read_data_polars(path),
    `polarsreadstat + as.data.frame()` = as.data.frame(read_data_polars(path))
  )
  subset <- time_median(
    haven = haven_read(path, col_select = tidyselect::all_of(cols)),
    polarsreadstat = read_data_polars(path, col_select = cols)
  )
  one_thread <- time_median(
    polarsreadstat = read_data_polars(path, threads = 1)
  )

  results[[path]] <- data.frame(
    dataset = sub("[.].*$", "", basename(path)),
    format = ext,
    # Counted from the data: transport files don't record it.
    rows = read_data_polars(path, col_select = cols[[1L]])$height,
    columns = nrow(meta$variables),
    size_mb = round(file.size(path) / 2^20),
    task = rep(
      c("full", "3 columns", "1 thread"),
      c(length(full), length(subset), 1L)
    ),
    reader = c(names(full), names(subset), names(one_thread)),
    seconds = signif(c(full, subset, one_thread), 3)
  )
}
results <- do.call(rbind, unname(results))
rownames(results) <- NULL

cpu <- switch(
  Sys.info()[["sysname"]],
  Darwin = system2(
    "sysctl",
    c("-n", "machdep.cpu.brand_string"),
    stdout = TRUE
  ),
  Linux = {
    model <- grep(
      "model name",
      readLines("/proc/cpuinfo"),
      fixed = TRUE,
      value = TRUE
    )
    sub(".*: ", "", model[[1L]])
  },
  NA_character_
)
session <- data.frame(
  key = c(
    "date",
    "cpu",
    "logical_cores",
    "os",
    "r",
    "polarsreadstat",
    "polars",
    "haven"
  ),
  value = c(
    format(Sys.Date()),
    cpu,
    parallel::detectCores(),
    utils::sessionInfo()$running,
    R.version.string,
    format(utils::packageVersion("polarsreadstat")),
    format(utils::packageVersion("polars")),
    format(utils::packageVersion("haven"))
  )
)

utils::write.csv(results, file.path(out_dir, "results.csv"), row.names = FALSE)
utils::write.csv(session, file.path(out_dir, "session.csv"), row.names = FALSE)
print(results, row.names = FALSE)
