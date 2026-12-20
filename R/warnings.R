# The warnings of a read. The Rust side records the problems it works around
# while it decodes (most batches are decoded inside r-polars and on worker
# threads, where R can't be called), and `read_impl()` raises them here once
# the data is read: one warning per kind of problem, of class
# `polarsreadstat_warning_<kind>` and `polarsreadstat_warning`.

# Raise the warnings in `reports` (from `ReadWarnings$take()`: a list per
# report of a kind with `id`, `count`, `locations` and `details`, in the order
# to raise them) for the file the user passed as `path`, read as `format`,
# with the SAS catalog the user passed as `catalog_file`.
warn_read <- function(
  reports,
  path,
  format,
  catalog_file = NULL,
  call = rlang::caller_env()
) {
  ids <- vapply(reports, \(report) report$id, character(1))
  read <- list(
    path = path,
    format = format,
    catalog_file = catalog_file,
    call = call
  )
  for (id in unique(ids)) {
    warn <- switch(
      id,
      sas_encoding = warn_sas_encoding,
      column_text_out_of_range = warn_column_text_out_of_range,
      unreadable_catalog_blocks = warn_unreadable_catalog_blocks,
      corrupt_row_length = warn_corrupt_row_length,
      invalid_text = warn_invalid_text,
      cli::cli_abort("Unknown read warning {.val {id}}.", .internal = TRUE)
    )
    warn(reports[ids == id], read)
  }
}

# Each `warn_*()` function below takes the reports of its kind and the `read`
# of `warn_read()`.

# A SAS file whose encoding can't be decoded, so its text was decoded as
# another.
warn_sas_encoding <- function(reports, read) {
  details <- reports[[1]]$details
  code <- details[["code"]]
  name <- details["name"]
  decoded_as <- details[["decoded_as"]]
  cli::cli_warn(
    c(
      if (is.na(name)) {
        "{.file {read$path}} records an unknown SAS encoding (code {code})."
      } else {
        "{.file {read$path}} is in the SAS encoding {name} (code {code}),
         which can't be decoded exactly."
      },
      "i" = "Its text was decoded as {decoded_as} instead, so text other than
             ASCII may be wrong."
    ),
    class = read_warning_class("sas_encoding"),
    call = read$call
  )
}

# Column names, formats or labels of a SAS file that point past its column
# text, first at columns `locations`.
warn_column_text_out_of_range <- function(reports, read) {
  report <- reports[[1]]
  count <- report$count
  columns <- report$locations
  where <- if (length(columns) == max_shown) {
    "First in {locations_text('column', max_shown, columns)}."
  } else if (length(columns) > 0) {
    "In {locations_text('column', length(columns), columns)}."
  }
  cli::cli_warn(
    c(
      "{count_text(count)}{cli::qty(count)} column name{?s}, format{?s} or
       label{?s} of {.file {read$path}} {cli::qty(count)}point{?s/} past the
       file's column text.",
      "i" = "{cli::qty(count)}{?It was/They were} read from the last block of
             column text, as ReadStat does, so {?it/they} may be wrong.",
      "i" = where
    ),
    class = read_warning_class("column_text_out_of_range"),
    call = read$call
  )
}

# Blocks of a SAS catalog that couldn't be read in full.
warn_unreadable_catalog_blocks <- function(reports, read) {
  count <- reports[[1]]$count
  cli::cli_warn(
    c(
      "{count_text(count)}{cli::qty(count)} block{?s} of the SAS catalog
       {.file {read$catalog_file}} {cli::qty(count)}couldn't be read in full.",
      "i" = "{cli::qty(count)}Value labels in {?it/them} may be missing, so
             some values may have no label."
    ),
    class = read_warning_class("unreadable_catalog_blocks"),
    call = read$call
  )
}

# Compressed SAS rows recording a length longer than a row, first at rows
# `locations` of the file.
warn_corrupt_row_length <- function(reports, read) {
  report <- reports[[1]]
  count <- report$count
  cli::cli_warn(
    c(
      "{count_text(count)}{cli::qty(count)} compressed row{?s} of
       {.file {read$path}} {cli::qty(count)}record{?s/} a length longer than
       a row.",
      "i" = "{cli::qty(count)}{?It was/They were} read as SAS reads such rows,
             up to the end of the row, but {?its/their} values may be wrong.",
      "i" = "In {locations_text('row', count, report$locations)} of the file."
    ),
    class = read_warning_class("corrupt_row_length"),
    call = read$call
  )
}

# Text values with bytes that aren't valid in the file's encoding: a report
# per column, in file order.
warn_invalid_text <- function(reports, read) {
  counts <- vapply(reports, \(report) report$count, numeric(1))
  details <- lapply(reports, \(report) report$details)
  names <- vapply(details, \(d) d[["name"]], character(1))
  encoding <- unique(vapply(details, \(d) d[["encoding"]], character(1)))
  count <- sum(counts)

  shown <- utils::head(seq_along(names), max_shown)
  columns <- vapply(
    shown,
    \(i) {
      n <- counts[[i]]
      cli::format_inline(
        "{.var {names[[i]]}} ({count_text(n)}{cli::qty(n)} value{?s})"
      )
    },
    character(1)
  )
  more <- length(names) - length(shown)
  if (more > 0) {
    columns <- c(columns, paste(count_text(more), "more"))
  }

  cli::cli_warn(
    c(
      "{count_text(count)}{cli::qty(count)} text value{?s} of
       {.file {read$path}} {cli::qty(count)}{?has/have} bytes that aren't
       valid {encoding}.",
      "i" = "Each invalid sequence was read as the replacement character
             U+FFFD.",
      "i" = "In {cli::qty(length(names))}column{?s}
             {cli::ansi_collapse(columns)}.",
      "i" = if (read$format == "stata") {
        "If the file isn't in {encoding}, set {.arg encoding} to the encoding
         it's in."
      }
    ),
    class = read_warning_class("invalid_text"),
    call = read$call
  )
}

read_warning_class <- function(id) {
  c(paste0("polarsreadstat_warning_", id), "polarsreadstat_warning")
}

# The places a warning lists; the rest are counted.
max_shown <- 5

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
