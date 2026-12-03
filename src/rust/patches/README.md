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
