# Local patches to upstream crates

## polars-readstat-rs (0.27.1)

Vendored from crates.io (`src/`, `LICENSE`, `README.md`, `Cargo.toml`) and wired in via `[patch.crates-io]` in `../Cargo.toml`. Licensed MIT (see `polars-readstat-rs/LICENSE`).

This vendored copy is the permanent source of the parser, not a temporary
patch: fix bugs here directly. When upstream releases a new version, update
by hand — copy the new release over this directory, re-apply every change
listed below that upstream has not fixed, and bump the version above.

Changes:

1. `src/sas/metadata.rs` `MetadataBuilder::is_complete()`: the metadata fast
   path stopped at the first DATA page and accepted the result as soon as it
   had enough column name/attribute entries, without checking that the
   column-text blocks those entries point to were loaded. Files whose extra
   column-text subheader sits on a trailing AMD page (e.g.
   `sas_to_csv/flightdelays.sas7bdat`) then got empty or garbled column names.
   Now `is_complete()` also requires every referenced text-block index to be
   loaded, so such files fall back to the full scan.

2. Warning cleanup (vendoring as a path dependency drops Cargo's
   `--cap-lints`, so upstream's rustc warnings became visible):
   - `src/sas/writer.rs`: drop unneeded `mut` on `df_out`.
   - `src/spss/metadata.rs`: drop unneeded `mut` on `row_count`; declare
     `data_offset` without a dead `None` initialiser.
   - `src/spss/data.rs`: remove unused `reconstruct_very_long_string_bytes`
     (superseded by `reconstruct_very_long_string_bytes_into`).
   - `src/spss/writer.rs`: remove unused `write_encoding_record` and its
     `SUBTYPE_CHAR_ENCODING` constant.

3. `src/stata/polars_output.rs`: Stata period formats `%tw/%tm/%tq/%th/%ty`
   were converted to `Date` as if they were `%td` (days since 1960), giving
   silently wrong dates (e.g. `%tm` 600 → 1961-08-23 instead of 2010-01-01).
   `StataTimeFormatKind::Date` now carries a `StataDateUnit`; non-daily units
   are converted eagerly to the first day of the period (`stata_period_to_days`,
   52 Stata weeks per year starting Jan 1; `%ty` holds the calendar year).
   Unit tests in `period_tests`.

4. Trimmed to the read path we use (28.4k → 18.8k lines), dropping polars'
   `lazy` and `decompress` features (and with them polars-lazy/plan/expr/
   mem-engine/stream/ooc; 273 → 145 crates in the build):
   - Deleted: all writers (`sas/writer.rs`, `sas/xpt_writer.rs`,
     `stata/writer.rs`, `spss/writer.rs`, the `.por` writer at the end of
     `spss/por.rs`, `arrow_write.rs`, `destination.rs`), cloud I/O
     (`cloud_*.rs`, `cloud` feature, object_store/tokio/url), the
     `*/arrow_output.rs` modules, `sas/row_reader.rs` (`row_reader` feature),
     and the lazy scans (`scan_sas7bdat/scan_xpt/scan_dta/scan_sav/scan_por`,
     the `*Scan` structs with their `AnonymousScan` impls, `readstat_scan`,
     `scan_prefetch.rs`), plus dead helpers they left behind.
   - `readstat_schema` (lib.rs) now builds the schema straight from each
     format's `schema_from_*_metadata` instead of a LazyFrame.
   - Rewritten eagerly (were `df.lazy().with_columns(..)`):
     `apply_stata_time_formats` (stata/polars_output.rs) and the `Struct` /
     `MergedString` arms of `apply_informative_null_mode` (lib.rs).
   - `Cargo.toml`: polars features `dtype-i8`/`dtype-i16` added explicitly
     (`lazy` used to enable them; without them Int8/Int16 columns panic at
     runtime); dev-dependencies and `[profile.test]` removed; clippy
     disabled for this crate (`[lints.clippy] all = "allow"`).
   - Kept for planned features: `spss/por.rs` reader, `sas/catalog.rs`,
     metadata/JSON code, `stata/compress.rs` (`ScanOptions.compress_opts`).
   - `base30.rs` float-to-text (writer side) is `#[cfg(test)]` only, for its
     round-trip tests. `sas::xpt` projection test reads our fixture.
   - The crate is a workspace member of `src/rust`, so its unit tests run:
     `cargo test --manifest-path src/rust/Cargo.toml -p polars-readstat-rs`.

   Verified: identical schema and data, before vs after, on all 585 fixtures
   (full read and `n_max = 0`).
   Cold release `R CMD INSTALL` (Apple M5): 306 s → 214 s wall, 995 s → 599 s
   CPU, `.so` 67.0 MB → 32.7 MB; peak RSS ~4 GB either way (LTO link).
