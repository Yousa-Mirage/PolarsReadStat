Sys.setenv(NOT_CRAN = "true")

# ferry lives on R-universe and polars on R-multiverse. devtools::build_readme()
# resolves dependencies with pak, which ignores DESCRIPTION's
# Additional_repositories, so add them to `repos` explicitly (no-op if the
# user's profile already has them).
local({
  extra <- read.dcf("DESCRIPTION", fields = "Additional_repositories")[[1]]
  extra <- if (is.na(extra)) character() else trimws(strsplit(extra, ",")[[1]])
  repos <- getOption("repos")
  repos <- repos[repos != "@CRAN@"]
  if (!length(repos)) {
    repos <- c(CRAN = "https://cloud.r-project.org")
  }
  options(repos = c(repos, setdiff(extra, repos)))
})

# pkgdown makes a page of every Markdown file here, also of these local ones.
local_files <- c("AGENTS.md", "ferry.md")
hidden_files <- paste0(".", local_files, ".pkgdown-hidden")

if (file.exists("README.qmd")) {
  devtools::build_readme(quiet = TRUE)
}

restore_files <- function() {
  hidden <- file.exists(hidden_files) & !file.exists(local_files)
  file.rename(hidden_files[hidden], local_files[hidden])
}

tryCatch(
  {
    present <- file.exists(local_files)
    if (!all(file.rename(local_files[present], hidden_files[present]))) {
      stop(
        "Failed to hide local files before building the site.",
        call. = FALSE
      )
    }

    # Without the pages of an earlier build.
    pkgdown::clean_site(force = TRUE)
    pkgdown::init_site()
    pkgdown::build_site(
      preview = FALSE,
      devel = TRUE,
      install = TRUE
    )
  },
  finally = restore_files()
)
