# The path of the fixture `...`. Without it, the test is skipped, or fails if
# the fixtures are required.
fixture <- function(...) {
  path <- file.path(fixtures_dir(), ...)
  if (!file.exists(path)) {
    if (fixtures_required()) {
      stop("There is no fixture '", path, "'.", call. = FALSE)
    }
    skip("fixtures not available")
  }
  path
}

# Decompress the gzipped fixture `...` (neither haven nor polarsreadstat reads
# gzipped files) into a temporary file with extension `fileext` that lasts
# until the calling test ends, and return its path.
local_gunzipped_fixture <- function(..., fileext, env = parent.frame()) {
  from <- gzfile(fixture(...), "rb")
  on.exit(close(from), add = TRUE)
  path <- withr::local_tempfile(fileext = fileext, .local_envir = env)
  to <- file(path, "wb")
  on.exit(close(to), add = TRUE)
  repeat {
    bytes <- readBin(from, raw(), n = 1e6)
    if (length(bytes) == 0L) {
      break
    }
    writeBin(bytes, to)
  }
  path
}

# Work in the fixtures directory for the rest of the calling test, so that
# snapshots show fixture paths relative to it wherever it is.
local_fixtures_dir <- function(env = parent.frame()) {
  withr::local_dir(fixture(), .local_envir = env)
}

# Compare data frames as plain data.frames, so Polars DataFrames, tibbles and
# data.frames holding the same data are equal.
expect_equal <- function(object, expected, ...) {
  testthat::expect_equal(
    as_plain_df(object),
    as_plain_df(expected),
    ...
  )
}

# The opposite of expect_equal(): the two (data frames) must differ.
expect_not_equal <- function(object, expected, ...) {
  act <- quasi_label(rlang::enquo(object), arg = "object")
  exp <- quasi_label(rlang::enquo(expected), arg = "expected")
  equal <- isTRUE(all.equal(as_plain_df(act$val), as_plain_df(exp$val), ...))
  expect(!equal, sprintf("%s is equal to %s.", act$lab, exp$lab))
  invisible(act$val)
}

as_plain_df <- function(x) {
  if (polars::is_polars_df(x)) {
    x <- as.data.frame(x)
  }
  if (is.data.frame(x)) {
    x <- as.data.frame(x)
    rownames(x) <- NULL
  }
  x
}

# Read `path` with polarsreadstat. Value-label codes are kept by default, as
# haven does.
read_ours <- function(path, value_labels = FALSE, ...) {
  as_plain_df(read_readstat(path, value_labels = value_labels, ...))
}

# haven's reader for `path`'s format.
haven_reader <- function(path) {
  switch(
    tolower(tools::file_ext(path)),
    dta = haven::read_dta,
    sas7bdat = haven::read_sas,
    xpt = haven::read_xpt,
    sav = haven::read_sav,
    zsav = haven::read_sav,
    por = haven::read_por,
    stop("no haven reader for ", path, call. = FALSE)
  )
}

# Read `path` with haven and strip what polarsreadstat doesn't return:
# variable labels, formats and widths. Labelled values become their codes, or
# with `value_labels = TRUE` their labels as by haven::as_factor(). With
# `user_na = TRUE`, SPSS user-defined missing values are kept; `catalog_file`
# gives a SAS file's value labels and `encoding` a Stata file's encoding.
read_haven <- function(
  path,
  value_labels = FALSE,
  empty_string_as_null = TRUE,
  user_na = FALSE,
  catalog_file = NULL,
  encoding = NULL
) {
  args <- list(path)
  if (user_na) {
    args$user_na <- TRUE
  }
  args$catalog_file <- catalog_file
  args$encoding <- encoding
  df <- do.call(haven_reader(path), args)
  if (value_labels) {
    # Only columns with labels: haven also makes a column with SPSS missing
    # values but no labels "labelled".
    df[] <- lapply(df, function(col) {
      if (is.null(attr(col, "labels", exact = TRUE))) {
        col
      } else {
        as.character(haven::as_factor(col))
      }
    })
  }
  df <- df |>
    haven::zap_labels(user_na = user_na) |>
    haven::zap_label() |>
    haven::zap_meta()

  if (empty_string_as_null) {
    df[] <- lapply(df, function(col) {
      if (is.character(col)) {
        col[!nzchar(col, keepNA = TRUE) & !is.na(col)] <- NA
      }
      col
    })
  }

  attr(df, "notes") <- NULL
  attr(df, "label") <- NULL
  as.data.frame(df)
}

# Display format of column `col` of a data frame haven read, or NA.
haven_format <- function(col) {
  haven::meta(col)@format %||% NA_character_
}

# Polars data type of each column of Polars DataFrame `df`, e.g. c(x = "Int64").
dtypes <- function(df) {
  vapply(df$schema, format, character(1))
}

# Rows `i` of `df`, renumbered from 1 like a freshly read data.frame.
slice_rows <- function(df, i) {
  df <- df[i, , drop = FALSE]
  rownames(df) <- NULL
  df
}

# Fixture files (paths relative to the fixtures directory) with an extension
# in `extensions`, less those haven can't read.
haven_fixtures <- function(
  extensions = c("dta", "sas7bdat", "sav", "zsav", "xpt", "por")
) {
  files <- list.files(
    fixture(),
    pattern = paste0("[.](", paste(extensions, collapse = "|"), ")$"),
    recursive = TRUE
  )
  setdiff(files, haven_cannot_read)
}

# The variables of `path` as haven reports them (`...` goes to its reader), in
# the shape of read_readstat_metadata()'s `variables` without its row names:
# name, label, display format, type, and haven's SPSS display settings.
haven_variables <- function(path, ...) {
  df <- haven_reader(path)(path, n_max = 0, ...)
  column_text <- function(f) {
    vapply(df, function(col) f(col) %||% NA_character_, character(1))
  }
  # `get()` of haven's SPSS metadata (meta_var_spss), or NULL for other
  # formats.
  spss_meta <- function(col, get) {
    meta <- haven::meta(col)
    if (inherits(meta, "haven::meta_var_spss")) get(meta)
  }
  is_string <- vapply(df, is.character, logical(1))

  out <- data.frame(
    name = names(df),
    label = column_text(function(col) attr(col, "label", exact = TRUE)),
    format = vapply(df, haven_format, character(1)),
    type = ifelse(is_string, "character", "numeric"),
    measure = column_text(function(col) spss_meta(col, \(meta) meta@measure)),
    display_width = vapply(
      df,
      function(col) {
        as.integer(spss_meta(col, \(meta) meta@display_width) %||% NA)
      },
      integer(1)
    ),
    alignment = column_text(function(col) {
      spss_meta(col, \(meta) meta@alignment)
    })
  )
  rownames(out) <- NULL
  out
}

# Attribute `which` ("labels", "na_values" or "na_range") of each column haven
# reads from `path`, as a list named by column, without the columns that don't
# have it: the shape of read_readstat_metadata()'s list of the same name.
haven_attribute <- function(path, which, ...) {
  df <- haven_reader(path)(path, n_max = 0, ...)
  attrs <- lapply(df, attr, which, exact = TRUE)
  attrs[!vapply(attrs, is.null, logical(1))]
}

# haven's value labels of `path` (`...` goes to its reader), split as
# read_readstat_metadata() splits them: `values`, the labels of values (numbers
# as doubles), and `missing`, the codes of the labelled Stata and SAS missing
# values haven puts on NAs: "." for a plain NA, else "." and the NA's tag (in
# upper case for SAS, as SAS writes them).
haven_labels <- function(path, ...) {
  sas <- tolower(tools::file_ext(path)) %in% c("sas7bdat", "xpt")
  parts <- lapply(haven_attribute(path, "labels", ...), function(labels) {
    if (!is.numeric(labels)) {
      return(list(values = labels))
    }
    labels <- stats::setNames(as.double(labels), names(labels))
    tags <- haven::na_tag(labels)
    if (sas) {
      tags <- toupper(tags)
    }
    codes <- stats::setNames(
      ifelse(is.na(tags), ".", paste0(".", tags)),
      names(labels)
    )
    missing <- is.na(labels)
    list(
      values = if (!all(missing)) labels[!missing],
      missing = if (any(missing)) codes[missing]
    )
  })
  part <- function(name) {
    out <- lapply(parts, `[[`, name)
    out[!vapply(out, is.null, logical(1))]
  }
  list(values = part("values"), missing = part("missing"))
}

haven_value_labels <- function(path, ...) {
  haven_labels(path, ...)$values
}

haven_missing_labels <- function(path, ...) {
  haven_labels(path, ...)$missing
}

# The code of each missing value haven keeps when it reads `path`, as
# read_readstat(missing_codes = TRUE) reports them: a list of character vectors
# named by column, one for each column that can have them. In Stata and SAS
# files, that is every numeric column, and the codes are the tags of its tagged
# NAs (".a", in upper case for SAS, as SAS writes them). In SPSS files, it is
# every column with user-defined missing values, and the codes are those
# values as text.
haven_missing_codes <- function(path) {
  ext <- tolower(tools::file_ext(path))
  if (ext %in% c("sav", "zsav")) {
    df <- haven::read_sav(path, user_na = TRUE)
    declared <- function(col) {
      !is.null(attr(col, "na_values")) || !is.null(attr(col, "na_range"))
    }
    return(lapply(Filter(declared, df), function(col) {
      value <- as.vector(haven::zap_labels(col, user_na = TRUE))
      ifelse(is.na(col) & !is.na(value), as.character(value), NA_character_)
    }))
  }
  df <- haven_reader(path)(path)
  lapply(Filter(Negate(is.character), df), function(col) {
    tags <- if (is.double(col)) haven::na_tag(col) else NA_character_
    if (ext == "sas7bdat") {
      tags <- toupper(tags)
    }
    rep_len(ifelse(is.na(tags), NA_character_, paste0(".", tags)), length(col))
  })
}

# `df` with each element of `codes` (as from haven_missing_codes()) added as a
# column `<name>_missing` right after column `name`.
add_missing_codes <- function(df, codes) {
  columns <- lapply(names(df), function(name) {
    column <- df[name]
    if (name %in% names(codes)) {
      column[[paste0(name, "_missing")]] <- codes[[name]]
    }
    column
  })
  do.call(cbind, columns)
}

# A list with no elements but names, as read_readstat_metadata() returns for
# a file without value labels or missing values.
named_list <- function() {
  stats::setNames(list(), character())
}

# Old Stata files haven can't parse, each with a newer version of the same file
# that haven reads.
stata_twins <- c(
  "stata1_102" = "stata1_104",
  "stata1_103" = "stata1_104",
  "stata4_102" = "stata4_104",
  "stata4_103" = "stata4_104",
  "stata8_102" = "stata8_104",
  "stata8_103" = "stata8_104",
  "stata-compat-102" = "stata-compat-104",
  "stata-compat-103" = "stata-compat-104",
  "stata-compat-be-103" = "stata-compat-be-104",
  "stata_int_validranges_102" = "stata_int_validranges_104",
  "stata_int_validranges_103" = "stata_int_validranges_104"
)

# Files haven can't read at all. Each has its own test in test-sas.R or
# test-stata.R.
haven_cannot_read <- c(
  file.path("stata", paste0(names(stata_twins), ".dta")),
  "sas/data_pandas/zero_variables.sas7bdat"
)

# Files that differ from haven on purpose. Each difference is pinned by its own
# test in test-sas.R or test-stata.R, which also checks the file's other
# columns against haven.
differs_from_haven <- c(
  "sas/data_pandas/productsales.sas7bdat",
  "stata/stata13_dates.dta",
  "stata/stata2_113.dta",
  "stata/stata2_114.dta",
  "stata/stata2_115.dta",
  "stata/stata2_117.dta",
  "stata/stata9_115.dta",
  "stata/stata9_117.dta",
  "stata/stata1_encoding_118.dta"
)

# `expr`, muffling its warnings about invalid text (tested in
# test-warnings.R), for tests of other things that read such files.
without_invalid_text_warnings <- function(expr) {
  withCallingHandlers(
    expr,
    ferry_warning_invalid_text = function(w) {
      invokeRestart("muffleWarning")
    }
  )
}

# Named vector of the Stata period unit ("w", "m", "q", "h" or "y") of each
# column of `path` with a %tw/%tm/%tq/%th/%ty format (also left-aligned).
stata_period_units <- function(path) {
  formats <- vapply(
    haven::read_dta(path, n_max = 0),
    haven_format,
    character(1)
  )
  formats[is.na(formats)] <- ""
  units <- sub("^%-?t([wmqhy]).*$", "\\1", formats)
  units[units != formats]
}

# First day of Stata period `x` (periods since 1960) as a Date, as Stata's
# dofw()/dofm()/dofq()/dofh() do; %ty holds the year itself. Stata years have
# 52 weeks, starting on 1 January.
stata_period_start <- function(x, unit) {
  first_of_month <- function(year, month) {
    month <- rep_len(month, length(year))
    out <- rep(as.Date(NA), length(year))
    ok <- !is.na(year)
    out[ok] <- as.Date(sprintf("%04d-%02d-01", year[ok], month[ok]))
    out
  }
  switch(
    unit,
    w = first_of_month(1960 + x %/% 52, 1) + 7 * (x %% 52),
    m = first_of_month(1960 + x %/% 12, 1 + x %% 12),
    q = first_of_month(1960 + x %/% 4, 1 + 3 * (x %% 4)),
    h = first_of_month(1960 + x %/% 2, 1 + 6 * (x %% 2)),
    y = first_of_month(x, 1)
  )
}

# Replace every occurrence of the ASCII text `from` in the file at `path` with
# the bytes `to`, of the same length: to write text in encodings haven doesn't
# (e.g. Windows-1252 in a Stata 13 file, as Stata 13 itself did).
patch_file <- function(path, from, to) {
  bytes <- readBin(path, "raw", file.size(path))
  from <- charToRaw(from)
  stopifnot(length(to) == length(from))
  at <- seq_along(from) - 1L
  starts <- Filter(
    function(i) identical(bytes[i + at], from),
    which(bytes == from[[1L]])
  )
  stopifnot(length(starts) > 0L)
  for (i in starts) {
    bytes[i + at] <- to
  }
  writeBin(bytes, path)
}

# Write a Stata 13 (format 117) file whose text is in GBK, as Stata 13 wrote
# it on a Chinese system: the city, its variable label and a value label are
# "北京" (Beijing).
write_gbk_dta <- function(path) {
  df <- data.frame(
    city = "QQQQ",
    num = haven::labelled(c(1L, 2L), c(QQQQ = 1L))
  )
  attr(df$city, "label") <- "QQQQ"
  haven::write_dta(df, path, version = 13)
  patch_file(path, "QQQQ", as.raw(c(0xb1, 0xb1, 0xbe, 0xa9)))
}

# Overwrite the row count in the header of the SPSS file at `path` (-1: the
# writer didn't know it, as when the data is streamed).
set_sav_row_count <- function(path, n) {
  bytes <- readBin(path, "raw", file.size(path))
  bytes[81:84] <- writeBin(as.integer(n), raw(), size = 4, endian = "little")
  writeBin(bytes, path)
}

# The GBK bytes of `x` (one string).
gbk_bytes <- function(x) {
  iconv(x, "UTF-8", "GBK", toRaw = TRUE)[[1L]]
}

# Write the strings "abc中" and "abcd" plus the first byte of "中" in GBK, as a
# writer leaves a GBK character it cut off at the field's width, using
# `write` (a haven writer called with the data frame) to `path`. Returns the
# path.
write_cut_off_gbk <- function(path, write) {
  write(data.frame(text = c("abcQQ", "abcdQ")))
  zhong <- gbk_bytes("\u4e2d")
  patch_file(path, "abcQQ", c(charToRaw("abc"), zhong))
  patch_file(path, "abcdQ", c(charToRaw("abcd"), zhong[[1L]]))
  path
}

# Replace the character encoding record (type 7, subtype 20) of the SPSS file
# at `path`, which haven writes as "UTF-8", by one naming `encoding`. Records
# follow one another with no offsets, so the record can change length.
set_sav_encoding <- function(path, encoding) {
  bytes <- readBin(path, "raw", file.size(path))
  int32 <- function(i) writeBin(as.integer(i), raw(), size = 4L)
  record <- function(name) {
    c(int32(c(7L, 20L, 1L, nchar(name))), charToRaw(name))
  }
  old <- record("UTF-8")
  at <- seq_along(old) - 1L
  starts <- Filter(
    function(i) identical(bytes[i + at], old),
    which(bytes == old[[1L]])
  )
  stopifnot(length(starts) == 1L)
  before <- bytes[seq_len(starts - 1L)]
  after <- bytes[-seq_len(starts + length(old) - 1L)]
  writeBin(c(before, record(encoding), after), path)
}

# Set the encoding code of the SAS file at `path` (header byte 70; haven
# writes 20, UTF-8), e.g. 125 for GB18030.
set_sas_encoding <- function(path, code) {
  bytes <- readBin(path, "raw", file.size(path))
  bytes[[71L]] <- as.raw(code)
  writeBin(bytes, path)
}

# Integers in the SAS file (or catalog) whose bytes are `bytes`:
# `read_int(at, n)` and `int_bytes(n, value)` read and write integers of `n`
# bytes at 0-based offsets in its byte order, and `int` is its integer size.
sas_ints <- function(bytes) {
  little <- bytes[[38L]] == as.raw(1L)
  list(
    read_int = function(at, n) {
      b <- as.integer(bytes[at + seq_len(n)])
      if (!little) {
        b <- rev(b)
      }
      sum(b * 256^(seq_len(n) - 1L))
    },
    int_bytes = function(n, value) {
      b <- as.raw(value %/% 256^(seq_len(n) - 1L) %% 256)
      if (little) b else rev(b)
    },
    int = if (bytes[[33L]] == charToRaw("3")) 8L else 4L
  )
}

# The layout of the SAS file whose bytes are `bytes`, as far as tests that
# damage one need it: its `sas_ints()`, its `page_length`, and its subheader
# `pointers` in file order: `at` (where the pointer is), `offset` (where its
# subheader is, from the start of the file), `length`, `compression` and
# `type`.
sas_layout <- function(bytes) {
  ints <- sas_ints(bytes)
  read_int <- ints$read_int
  int <- ints$int
  align <- if (bytes[[36L]] == charToRaw("3")) 4L else 0L
  header_length <- read_int(196L + align, 4L)
  page_length <- read_int(200L + align, 4L)
  pointers_at <- 4L * int + 8L
  pages <- seq(header_length, length(bytes) - page_length, by = page_length)
  pointers <- do.call(
    rbind,
    lapply(pages, function(page) {
      count <- read_int(page + pointers_at - 4L, 2L)
      at <- page + pointers_at + (seq_len(count) - 1L) * 3L * int
      data.frame(
        at = at,
        offset = page + vapply(at, read_int, numeric(1), n = int),
        length = vapply(at + int, read_int, numeric(1), n = int),
        compression = as.integer(bytes[at + 2L * int + 1L]),
        type = as.integer(bytes[at + 2L * int + 2L])
      )
    })
  )
  c(ints, list(page_length = page_length, pointers = pointers))
}

# Damage the compressed SAS file at `path` as a damaged file can be: the
# subheader pointers of rows `rows` (1-based) record a length 0x3000 longer,
# far longer than a row. Those with `cut` TRUE (recycled along `rows`) also
# point at the page's last byte, so they can't be decoded. In the fixtures
# every row is a compressed-row pointer, so the pointers in file order are the
# rows.
corrupt_sas_row_lengths <- function(path, rows, cut = FALSE) {
  bytes <- readBin(path, "raw", file.size(path))
  layout <- sas_layout(bytes)
  int <- layout$int
  pointers <- layout$pointers
  pointers <- pointers$at[pointers$compression == 4L & pointers$type == 1L]
  stopifnot(length(pointers) == read_readstat_metadata(path)$n_rows)

  cut <- rep_len(cut, length(rows))
  for (i in seq_along(rows)) {
    at <- pointers[[rows[[i]]]]
    length_at <- at + int + seq_len(int)
    longer <- layout$read_int(at + int, int) + 0x3000
    bytes[length_at] <- layout$int_bytes(int, longer)
    if (cut[[i]]) {
      bytes[at + seq_len(int)] <- layout$int_bytes(int, layout$page_length - 1L)
    }
  }
  writeBin(bytes, path)
  path
}

# Work in a temporary directory for the rest of the calling test, holding a
# copy of the RLE-compressed SAS fixture whose rows `rows` have a corrupt
# length (see `corrupt_sas_row_lengths()`), and return its name, relative to
# that directory so that messages don't depend on where it is.
local_corrupt_sas <- function(rows, cut = FALSE, env = parent.frame()) {
  original <- normalizePath(fixture("sas", "data_pandas", "test2.sas7bdat"))
  withr::local_dir(withr::local_tempdir(.local_envir = env), .local_envir = env)
  path <- "corrupt.sas7bdat"
  file.copy(original, path)
  corrupt_sas_row_lengths(path, rows, cut = cut)
}

# Damage the SAS file at `path` so that the names of columns `columns`
# (1-based) point at column text block 99, past the file's blocks.
corrupt_sas_column_names <- function(path, columns) {
  bytes <- readBin(path, "raw", file.size(path))
  layout <- sas_layout(bytes)
  int <- layout$int
  # A column name subheader's signature is all 0xFF; its entries of 8 bytes
  # (text block index, offset, length of 2 bytes each) start 8 bytes on.
  signature <- rep(as.raw(0xff), int)
  starts <- Filter(
    function(offset) identical(bytes[offset + seq_len(int)], signature),
    layout$pointers$offset
  )
  stopifnot(length(starts) == 1L)
  for (column in columns) {
    entry <- starts + int + 8L + (column - 1L) * 8L
    bytes[entry + 1:2] <- layout$int_bytes(2L, 99)
  }
  writeBin(bytes, path)
  path
}

# Damage the SAS format catalog at `path` (32-bit, as the fixtures are): the
# block of format `format` records one more label than it holds.
corrupt_catalog_label_count <- function(path, format) {
  bytes <- readBin(path, "raw", file.size(path))
  stopifnot(bytes[[33L]] != charToRaw("3"))
  ints <- sas_ints(bytes)
  # The format's name is 8 bytes into its block, padded with spaces.
  name <- charToRaw(formatC(format, width = -8L))
  at <- seq_along(name) - 1L
  starts <- Filter(
    function(i) identical(bytes[i + at], name),
    which(bytes == name[[1L]])
  )
  stopifnot(length(starts) == 1L)
  block <- starts - 9L
  flags <- ints$read_int(block + 2L, 2L)
  pad <- if (bitwAnd(flags, 0x08) != 0L) 4L else 0L
  used_at <- block + 42L + pad
  used <- ints$read_int(used_at, 4L)
  bytes[used_at + 1:4] <- ints$int_bytes(4L, used + 1L)
  writeBin(bytes, path)
  path
}
