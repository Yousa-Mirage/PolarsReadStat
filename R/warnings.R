# The warnings of a read. The Rust side records the problems it works around
# while it decodes (most batches are decoded inside r-polars and on worker
# threads, where R can't be called), and `read_impl()` raises them here once
# the data is read: one warning per kind of problem, of class
# `polarsreadstat_warning_<kind>` and `polarsreadstat_warning`.

# Raise the warnings in `reports` (from `ReadWarnings$take()`: columns `id`,
# `count` and `locations`) for the file the user passed as `path`.
warn_read <- function(reports, path, call = rlang::caller_env()) {
  for (i in seq_along(reports$id)) {
    id <- reports$id[[i]]
    warn <- switch(
      id,
      corrupt_row_length = warn_corrupt_row_length,
      cli::cli_abort("Unknown read warning {.val {id}}.", .internal = TRUE)
    )
    warn(reports$count[[i]], reports$locations[[i]], path, call)
  }
}

# Compressed SAS rows recording a length longer than a row, at rows `rows`
# (the first ones) of the file.
warn_corrupt_row_length <- function(count, rows, path, call) {
  cli::cli_warn(
    c(
      "{count_text(count)}{cli::qty(count)} compressed row{?s} of
       {.file {path}} {cli::qty(count)}record{?s/} a length longer than a row.",
      "i" = "{cli::qty(count)}{?It was/They were} read as SAS reads such rows,
             up to the end of the row, but {?its/their} values may be wrong.",
      "i" = "In {locations_text('row', count, rows)} of the file."
    ),
    class = read_warning_class("corrupt_row_length"),
    call = call
  )
}

read_warning_class <- function(id) {
  c(paste0("polarsreadstat_warning_", id), "polarsreadstat_warning")
}

# A count as text, without scientific notation: the counts come from Rust as
# doubles. cli pluralizes by the last value in a message, so follow this text
# with `cli::qty(count)`.
count_text <- function(count) {
  format(count, scientific = FALSE, big.mark = ",")
}

# Where a problem happened `count` times, the first at `locations`, e.g.
# "rows 3, 7, and 12" or "rows 1, 2, 3, 4, 5, and 20 more".
locations_text <- function(what, count, locations) {
  places <- format(locations, scientific = FALSE, trim = TRUE)
  more <- count - length(locations)
  if (more > 0) {
    places <- c(places, paste(count_text(more), "more"))
  }
  paste(
    if (count == 1) what else paste0(what, "s"),
    cli::ansi_collapse(places)
  )
}
