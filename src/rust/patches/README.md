# Local patches to upstream crates

## polars-readstat-rs (0.27.1)

Vendored from crates.io (`src/`, `LICENSE`, `README.md`, `Cargo.toml` with the
bin/bench/example/test targets removed) and wired in via `[patch.crates-io]` in
`../Cargo.toml`. Licensed Apache-2.0 (see `polars-readstat-rs/LICENSE`).

Changes:

1. `src/sas/metadata.rs` `MetadataBuilder::is_complete()`: the metadata fast
   path stopped at the first DATA page and accepted the result as soon as it
   had enough column name/attribute entries, without checking that the
   column-text blocks those entries point to were loaded. Files whose extra
   column-text subheader sits on a trailing AMD page (e.g.
   `sas_to_csv/flightdelays.sas7bdat`) then got empty or garbled column names.
   Now `is_complete()` also requires every referenced text-block index to be
   loaded, so such files fall back to the full scan.

Drop the patch once upstream ships an equivalent fix.

2. Warning cleanup (vendoring as a path dependency drops Cargo's
   `--cap-lints`, so upstream's rustc warnings became visible):
   - `src/sas/writer.rs`: drop unneeded `mut` on `df_out`.
   - `src/spss/metadata.rs`: drop unneeded `mut` on `row_count`; declare
     `data_offset` without a dead `None` initialiser.
   - `src/spss/data.rs`: remove unused `reconstruct_very_long_string_bytes`
     (superseded by `reconstruct_very_long_string_bytes_into`).
   - `src/spss/writer.rs`: remove unused `write_encoding_record` and its
     `SUBTYPE_CHAR_ENCODING` constant.
