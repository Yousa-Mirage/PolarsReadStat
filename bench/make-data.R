# Generate large benchmark files with haven. Usage: Rscript bench/make-data.R <out_dir> <n_rows>
args <- commandArgs(trailingOnly = TRUE)
out_dir <- if (length(args) >= 1) {
  args[[1]]
} else {
  file.path(tempdir(), "prs-bench")
}
n <- if (length(args) >= 2) as.numeric(args[[2]]) else 2e6
dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)
set.seed(1)

df <- data.frame(id = seq_len(n))
for (i in 1:8) {
  df[[paste0("x", i)]] <- rnorm(n)
}
for (i in 1:4) {
  df[[paste0("k", i)]] <- sample.int(1000L, n, replace = TRUE)
}
for (i in 1:3) {
  df[[paste0("s", i)]] <- sample(
    c("alpha", "beta", "gamma", "delta", NA),
    n,
    TRUE
  )
}
df$d <- as.Date("2000-01-01") + sample.int(9000L, n, replace = TRUE)
df$g <- haven::labelled(
  sample.int(3, n, TRUE),
  c(low = 1, mid = 2, high = 3),
  label = "group"
)

haven::write_dta(df, file.path(out_dir, "big.dta"))
haven::write_sav(df, file.path(out_dir, "big.sav"))
haven::write_sav(df, file.path(out_dir, "big.zsav"), compress = "zsav")
haven::write_xpt(
  df[, setdiff(names(df), "g")],
  file.path(out_dir, "big.xpt"),
  version = 8
)
suppressWarnings(haven::write_sas(
  df[, setdiff(names(df), "g")],
  file.path(out_dir, "big.sas7bdat")
))
print(file.info(list.files(out_dir, full.names = TRUE))[, "size", drop = FALSE])
