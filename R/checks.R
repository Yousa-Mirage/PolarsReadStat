# Argument checks. Each reports the user-facing argument name (`arg`) and the
# exported function the user called (`call`).

check_path <- function(
  path,
  arg = rlang::caller_arg(path),
  call = rlang::caller_env()
) {
  if (!rlang::is_string(path) || !nzchar(path)) {
    cli::cli_abort(
      "{.arg {arg}} must be a single file path, not {.obj_type_friendly {path}}.",
      call = call
    )
  }
  if (!file.exists(path)) {
    cli::cli_abort("File {.file {path}} doesn't exist.", call = call)
  }
  if (dir.exists(path)) {
    cli::cli_abort("{.file {path}} is a directory, not a file.", call = call)
  }
  path <- enc2utf8(normalizePath(path))
  invisible(path)
}

check_whole_number <- function(
  x,
  min = 0,
  arg = rlang::caller_arg(x),
  call = rlang::caller_env()
) {
  what <- if (min == 0) {
    "a non-negative whole number"
  } else {
    sprintf("a whole number of at least %s", min)
  }
  if (!is.numeric(x) || length(x) != 1L || is.na(x)) {
    cli::cli_abort(
      "{.arg {arg}} must be {what}, not {.obj_type_friendly {x}}.",
      call = call
    )
  }
  if (!is.finite(x) || x != trunc(x) || x < min) {
    cli::cli_abort("{.arg {arg}} must be {what}, not {.val {x}}.", call = call)
  }
  invisible(x)
}

check_bool <- function(
  x,
  arg = rlang::caller_arg(x),
  call = rlang::caller_env()
) {
  if (!rlang::is_bool(x)) {
    cli::cli_abort(
      "{.arg {arg}} must be {.code TRUE} or {.code FALSE}, not {.obj_type_friendly {x}}.",
      call = call
    )
  }
  invisible(x)
}

check_col_select <- function(
  x,
  arg = rlang::caller_arg(x),
  call = rlang::caller_env()
) {
  if (is.null(x)) {
    return(invisible(x))
  }
  if (!is.character(x)) {
    cli::cli_abort(
      "{.arg {arg}} must be a character vector of column names or {.code NULL}, not {.obj_type_friendly {x}}.",
      call = call
    )
  }
  if (length(x) == 0L) {
    cli::cli_abort(
      c(
        "{.arg {arg}} must name at least one column.",
        "i" = "Use {.code NULL} to read all columns."
      ),
      call = call
    )
  }
  if (anyNA(x)) {
    cli::cli_abort("{.arg {arg}} can't contain missing values.", call = call)
  }
  if (anyDuplicated(x) > 0L) {
    cli::cli_abort(
      "{.arg {arg}} can't name a column more than once.",
      call = call
    )
  }
  invisible(x)
}

# File formats by (lower-case) extension.
extension_formats <- c(
  sas7bdat = "sas",
  xpt = "xpt",
  xpt5 = "xpt",
  xpt8 = "xpt",
  dta = "stata",
  sav = "spss",
  zsav = "spss",
  por = "por"
)

# `format`, or the format of `path`'s extension.
resolve_format <- function(
  format,
  path,
  suffix = "",
  arg = rlang::caller_arg(format),
  call = rlang::caller_env()
) {
  # Capture the name before `format` is reassigned below.
  force(arg)
  if (!is.null(format)) {
    return(rlang::arg_match0(
      format,
      unique(extension_formats),
      arg_nm = arg,
      error_call = call
    ))
  }

  ext <- tolower(tools::file_ext(path))
  format <- unname(extension_formats[ext])
  if (is.na(format)) {
    readers <- paste0("read_", c("dta", "sas", "xpt", "sav", "por"), suffix)
    cli::cli_abort(
      c(
        "Can't tell the format of {.file {path}} from its extension.",
        "i" = "Known extensions: {.val {names(extension_formats)}}.",
        "i" = "Set {.arg {arg}}, or use {.or {.fn {readers}}}."
      ),
      call = call
    )
  }
  format
}

# The format of SPSS file `path` from its extension: `"spss"` for `.sav` and
# `.zsav`, `"por"` for `.por`. `path` must have been checked.
spss_format <- function(path, suffix = "", call = rlang::caller_env()) {
  ext <- tolower(tools::file_ext(path))
  readers <- paste0("read_", c("sav", "por"), suffix)
  switch(
    ext,
    sav = ,
    zsav = "spss",
    por = "por",
    cli::cli_abort(
      c(
        "Can't tell whether {.file {path}} is an SPSS data or portable file from its extension.",
        "i" = "SPSS extensions: {.val {c('sav', 'zsav', 'por')}}.",
        "i" = "Use {.or {.fn {readers}}} instead."
      ),
      call = call
    )
  )
}

# `catalog_file` normalised, or NULL. Only SAS data files have catalogs.
check_catalog_file <- function(
  catalog_file,
  format,
  arg = rlang::caller_arg(catalog_file),
  call = rlang::caller_env()
) {
  # Capture the name before `catalog_file` is reassigned below.
  force(arg)
  if (is.null(catalog_file)) {
    return(NULL)
  }
  catalog_file <- check_path(catalog_file, arg = arg, call = call)
  if (format != "sas") {
    cli::cli_abort(
      "{.arg {arg}} only applies to SAS data files ({.file .sas7bdat}), not format {.val {format}}.",
      call = call
    )
  }
  catalog_file
}

# The canonical name of the encoding `encoding` names, or NULL. Only Stata
# files take one: the others record theirs.
check_encoding <- function(
  encoding,
  format,
  arg = rlang::caller_arg(encoding),
  call = rlang::caller_env()
) {
  # Capture the name before `encoding` is reassigned below.
  force(arg)
  if (is.null(encoding)) {
    return(NULL)
  }
  if (!rlang::is_string(encoding)) {
    cli::cli_abort(
      "{.arg {arg}} must be a single string or {.code NULL}, not {.obj_type_friendly {encoding}}.",
      call = call
    )
  }
  if (format != "stata") {
    cli::cli_abort(
      c(
        "{.arg {arg}} only applies to Stata files, not format {.val {format}}.",
        "i" = "SAS and SPSS files record their encoding."
      ),
      call = call
    )
  }
  name <- readstat_encoding_name(encoding)
  if (is.na(name)) {
    cli::cli_abort(
      c(
        "{.arg {arg}} must name a text encoding, not {.val {encoding}}.",
        "i" = "Use a label such as {.val latin1}, {.val GBK}, {.val Shift_JIS} or {.val UTF-8}."
      ),
      call = call
    )
  }
  name
}

# `missing_codes` as Rust takes it: NULL for FALSE, else TRUE or column names.
check_missing_codes <- function(
  missing_codes,
  format,
  user_na,
  col_select,
  arg = rlang::caller_arg(missing_codes),
  call = rlang::caller_env()
) {
  # Capture the name before `missing_codes` is reassigned below.
  force(arg)
  if (isFALSE(missing_codes)) {
    return(NULL)
  }
  if (!isTRUE(missing_codes)) {
    if (!is.character(missing_codes) || length(missing_codes) == 0L) {
      cli::cli_abort(
        "{.arg {arg}} must be {.code TRUE}, {.code FALSE} or a character vector of column names, not {.obj_type_friendly {missing_codes}}.",
        call = call
      )
    }
    if (anyNA(missing_codes)) {
      cli::cli_abort("{.arg {arg}} can't contain missing values.", call = call)
    }
    if (anyDuplicated(missing_codes) > 0L) {
      cli::cli_abort(
        "{.arg {arg}} can't name a column more than once.",
        call = call
      )
    }
  }
  if (format %in% c("xpt", "por")) {
    cli::cli_abort(
      "{.arg {arg}} isn't available for SAS transport and SPSS portable files.",
      call = call
    )
  }
  if (user_na) {
    cli::cli_abort(
      c(
        "{.arg {arg}} can't be used with {.code user_na = TRUE}.",
        "i" = "With {.code user_na = TRUE}, user-defined missing values are kept as values, not null."
      ),
      call = call
    )
  }
  unselected <- setdiff(missing_codes, col_select)
  if (
    is.character(missing_codes) && !is.null(col_select) && length(unselected)
  ) {
    cli::cli_abort(
      "{.arg {arg}} names {cli::qty(unselected)}column{?s} not in {.arg col_select}: {.val {unselected}}.",
      call = call
    )
  }
  missing_codes
}
