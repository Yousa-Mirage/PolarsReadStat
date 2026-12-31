# Checks of the arguments that ferry doesn't have or calls something else; it
# checks the others. Each reports the user-facing argument name (`arg`) and the
# exported function the user called (`call`).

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
