# Time polarsreadstat or haven on the files bench/make-data.R writes.
#
# Usage, from the package root, with ferry installed as a release build (as
# `just install` in its repository does):
#   R CMD INSTALL -l /tmp/prs-lib .
#   R_LIBS=/tmp/prs-lib Rscript bench/bench.R polarsreadstat <data_dir>
#   R_LIBS=/tmp/prs-lib Rscript bench/bench.R haven <data_dir>
#
# This is ferry's benchmark, which times haven in the same way on the same files,
# so haven's rows of its `bench/results.csv` can be used here too, if they are
# from the same computer.
#
# Each package has a run of its own, with a wait after each R session that is
# longer after longer reads: a laptop gets slower as it gets hot, and haven's
# long reads would slow down those of polarsreadstat after them.
#
# For each file it times, as the mean of 3 reads (of more if they are short):
#
# * `first read`: reading the whole file as the first read of a new R session
#   (loading the package isn't timed), with the peak memory of that session;
# * `full`: reading the whole file again in the same session, where
#   polarsreadstat's reads are faster (if the first ones take more than 10 seconds, their times:
#   it makes little difference then, and saves minutes);
# * `3 columns`: reading the first 3 columns (`col_select`);
# * `1 thread`: polarsreadstat's full read on one thread.
#
# Writes the package's rows of `bench/results.csv`, keeping those of the other
# one, and `bench/session.csv` (machine and package versions), which README.qmd
# reads.

args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 2L || !args[[1L]] %in% c("polarsreadstat", "haven")) {
  stop(
    "Usage: Rscript bench/bench.R <polarsreadstat|haven> <data_dir>",
    call. = FALSE
  )
}
reader <- args[[1L]]
data_dir <- args[[2L]]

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

# Read the file's bytes, so that the system has them in memory and the speed of
# the disk doesn't matter.
cache_file <- function(path) {
  con <- file(path, "rb")
  on.exit(close(con))
  while (length(readBin(con, "raw", 2^24)) > 0L) {}
}

# The peak memory in MB from what `/usr/bin/time` says, or NA.
peak_memory <- function(lines) {
  # macOS compresses memory, which its resident set size leaves out.
  bytes <- grep("peak memory footprint", lines, fixed = TRUE, value = TRUE)
  kilobytes <- grep(
    "Maximum resident set size (kbytes)",
    lines,
    fixed = TRUE,
    value = TRUE
  )
  number <- function(line) as.numeric(gsub("[^0-9]", "", line))
  if (length(bytes) == 1L) {
    number(bytes) / 2^20
  } else if (length(kilobytes) == 1L) {
    number(kilobytes) / 2^10
  } else {
    NA_real_
  }
}

# Run bench/read.R in a new R session: a data frame of its `task`s and
# `seconds`, with the peak memory of the session.
run_session <- function(session, path) {
  cache_file(path)
  started <- Sys.time()
  command <- c(
    file.path(R.home("bin"), "Rscript"),
    "bench/read.R",
    reader,
    session,
    shQuote(path)
  )
  has_time <- file.exists("/usr/bin/time")
  if (has_time) {
    flag <- if (Sys.info()[["sysname"]] == "Darwin") "-l" else "-v"
    command <- c("/usr/bin/time", flag, command)
  }
  out <- system2(command[[1L]], command[-1L], stdout = TRUE, stderr = TRUE)
  if (!is.null(attr(out, "status"))) {
    stop(paste(out, collapse = "\n"), call. = FALSE)
  }
  seconds <- as.numeric(Sys.time() - started, units = "secs")
  Sys.sleep(min(60, max(5, 2 * seconds)))

  reads <- strsplit(grep("^read:", out, value = TRUE), "\t", fixed = TRUE)
  data.frame(
    task = vapply(reads, `[[`, character(1), 2L),
    seconds = as.numeric(vapply(reads, `[[`, character(1), 3L)),
    memory_mb = peak_memory(out)
  )
}

results <- list()
for (path in files) {
  first <- do.call(
    rbind,
    lapply(1:3, \(i) run_session("first", path))
  )
  is_slow <- mean(first$seconds) > 10
  again <- run_session(if (is_slow) "columns" else "again", path)
  if (is_slow) {
    again <- rbind(transform(first, task = "full"), again)
  }
  # The memory of a session of many reads says nothing about one of them.
  again$memory_mb <- NA
  reads <- rbind(first, again)
  tasks <- unique(reads$task)

  message(basename(path))
  for (task in tasks) {
    seconds <- reads$seconds[reads$task == task]
    message("  ", task, ": ", paste(signif(seconds, 3), collapse = ", "))
  }

  means <- function(x) {
    vapply(tasks, \(task) mean(x[reads$task == task]), numeric(1))
  }
  results[[path]] <- data.frame(
    dataset = tools::file_path_sans_ext(basename(path)),
    format = tools::file_ext(path),
    # Counted from the data: transport files don't record it.
    rows = nrow(ferry::read_data(path, col_select = 1)),
    columns = nrow(ferry::read_metadata(path)$variables),
    size_mb = round(file.size(path) / 2^20),
    task = tasks,
    reader = reader,
    seconds = signif(means(reads$seconds), 3),
    memory_mb = round(means(reads$memory_mb))
  )
}
results <- do.call(rbind, unname(results))

results_path <- "bench/results.csv"
if (file.exists(results_path)) {
  old <- utils::read.csv(results_path)
  results <- rbind(old[old$reader != reader, names(results)], results)
}
task_order <- c("first read", "full", "3 columns", "1 thread")
results <- results[
  order(
    results$dataset,
    results$format,
    match(results$task, task_order),
    results$reader
  ),
]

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
    "ferry",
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
    format(utils::packageVersion("ferry")),
    format(utils::packageVersion("polars")),
    format(utils::packageVersion("haven"))
  )
)

utils::write.csv(results, results_path, row.names = FALSE)
utils::write.csv(session, "bench/session.csv", row.names = FALSE)
