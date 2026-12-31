# Time reads of one file in this R session, for bench/bench.R, which runs it as
#   Rscript bench/read.R <polarsreadstat|haven> <first|again|columns> <path>
#
# `first` times one read of the whole file, the first of the session. `again`
# times reads after a first one: 3 of each kind, and up to 10 as long as they
# take less than a second together, as the times of short reads vary more.
# `columns` leaves out the reads of the whole file on all threads.
# Prints a line per read: the task and the seconds it took.

args <- commandArgs(trailingOnly = TRUE)
reader <- args[[1L]]
session <- args[[2L]]
path <- args[[3L]]

# Loads the package too, which isn't timed.
read <- switch(
  reader,
  polarsreadstat = polarsreadstat::read_data_polars,
  haven = switch(
    tools::file_ext(path),
    dta = haven::read_dta,
    sav = haven::read_sav,
    zsav = haven::read_sav,
    xpt = haven::read_xpt,
    sas7bdat = haven::read_sas
  )
)

time_read <- function(task, ...) {
  gc()
  start <- Sys.time()
  invisible(read(path, ...))
  seconds <- as.numeric(Sys.time() - start, units = "secs")
  cat("read:", task, seconds, "\n", sep = "\t")
  seconds
}

time_reads <- function(task, ...) {
  seconds <- numeric()
  while (length(seconds) < 3L || (length(seconds) < 10L && sum(seconds) < 1)) {
    seconds <- c(seconds, time_read(task, ...))
  }
}

if (session == "first") {
  invisible(time_read("first read"))
} else {
  # Loads what selecting columns needs.
  columns <- names(read(path, n_max = 0))[1:3]
  if (session == "again") {
    invisible(read(path))
    time_reads("full")
  }
  if (reader == "haven") {
    time_reads("3 columns", col_select = tidyselect::all_of(columns))
  } else {
    time_reads("3 columns", col_select = columns)
    time_reads("1 thread", threads = 1)
  }
}
