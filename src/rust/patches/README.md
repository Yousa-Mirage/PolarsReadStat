# Local patches to upstream crates

## polars-readstat-rs (0.27.1)

Vendored from crates.io (`src/`, `LICENSE`, `README.md`, `Cargo.toml`) and wired in via `[patch.crates-io]` in `../Cargo.toml`. Licensed MIT (see `polars-readstat-rs/LICENSE`).

This vendored copy is the permanent source of the parser, not a temporary
patch: fix bugs here directly. It has diverged too far (trimmed, reformatted,
restructured) to take new upstream releases wholesale; port individual
upstream fixes by hand instead. The list below records how it differs from
0.27.1.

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
     disabled for this crate (`[lints.clippy] all = "allow"`; re-enabled in 12).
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

5. `src/stata/polars_output.rs` `stata_time_format_kind`: a `%tc`/`%tC` with
   a custom display format (e.g. `%tcCCYY-NN-DD_HH:MM:SS`) was classed as
   `Time { null_on_datetime: true }` and read as an all-null column. Now every
   `%tc`/`%tC` is `DateTime`, whatever its display format (see 11).

6. SPSS `DATE`/`DATETIME`/`TIME` conversion (`src/spss/data.rs`,
   `src/spss/por.rs`) truncated the stored seconds with `as i64`, losing
   fractional seconds (`12:11:10.09` → `12:11:10`). Shared helpers
   `spss_date_to_days` / `spss_datetime_to_millis` / `spss_time_to_nanos` in
   `src/spss/mod.rs` now floor days and round to the target unit.

7. Stata strL (`src/stata/data.rs`):
   - `decode_strl_ref` split the 8-byte `(v, o)` reference as 2 + 6 bytes for
     all 118+ files and read big-endian 119 as little-endian. Format 119 uses
     3 + 5 bytes, in the file's byte order. Little-endian 119 strLs were all
     null; big-endian 119 was papered over by hard-coded output (below).
     Unit test `strl_ref_tests`.
   - Removed fixture-specific hacks: a block returning hard-coded strings for
     columns named `utf8_strl`/`ascii_strl` in big-endian 119 files, a
     "candidate key" guess (`score_strl`) for unmatched big-endian 119 refs,
     and a rule nulling bytes > 100 in a column named `srh_rev` (already
     handled by the general missing-value rules).
   - GSO keys are no longer masked to 16/48 bits (wrong for 119's 24-bit `v`).

   Verified: every `stataNN_119.dta` reads the same as its `_118` twin (haven
   misreads the 119 strLs); everything else unchanged vs haven.

8. Formatted with rustfmt like the rest of `src/rust` (`cargo fmt` formats
   every workspace member). Upstream's source wasn't rustfmt-clean; an
   earlier `rustfmt.toml` with `disable_all_formatting = true` kept upstream's
   formatting for easier merges, and was dropped once wholesale merges were
   given up.

9. Depend on `polars-core` instead of the `polars` umbrella crate
   (`[dependencies.polars] package = "polars-core"`, `default-features =
   false`, plus `zip_with` and `dtype-time`, which `polars-io` used to enable).
   Upstream took `polars` with default features (csv, parquet, temporal, fmt),
   and `polars` always builds `polars-io` and `polars-ops`; none of them are
   used. The rename keeps `use polars::prelude::*` working; the two
   `polars_core::runtime::THREAD_POOL` imports (`lib.rs`, `parallel.rs`) now
   say `polars::`. The `polars-core` dependency entry was dropped (Cargo
   rejects one package under two names). Our crate (`src/rust/Cargo.toml`)
   does the same rename.

   Verified: identical schema and data on all 591 fixture files (value labels,
   codes, `n_max = 0`). Cold release `R CMD INSTALL`: 261 s → 128 s wall,
   `.so` 31.1 MB → 22.7 MB, peak RSS 3.9 → 3.0 GB; read speed unchanged.

10. Parallel decoding of compressed SPSS files (`src/spss/data.rs`,
    `src/spss/polars_output.rs`). Bytecode-compressed `.sav` and `.zsav` were
    read and decoded on a single background thread. With more than one
    thread, `read_compressed_parallel` now expands the bytecode in order
    (`CompressedRows`, reusing `SavRowStream`: `.sav` read in 8 MB blocks,
    `.zsav` blocks inflated `n_threads` at a time on the pool) and decodes
    the resulting rows in parallel, `n_threads` batches at a time, with
    `rayon::join` overlapping the decompression of the next group. The
    per-read column setup moved out of `read_data_frame_streaming` into
    `BatchDecoder`, shared by both paths. `threads = 1` and the
    informative-null path keep the serial reader. The background thread now
    also catches panics and reports them as an error; before, a panic
    closed the channel and looked like the end of the data.

    Verified: identical output on all 591 fixtures (labels, codes,
    `n_max = 0`, `threads = 1`, `skip`/`n_max` slices, reversed column
    selections), and parallel = serial on the 2M-row benchmark files (full,
    slices, tail, column subsets, 2 threads). Apple M5, 10 cores: `.sav`
    0.40 s → 0.095 s, `.zsav` 0.87 s → 0.18 s; peak RSS +90–160 MB (two
    groups of raw rows in flight).

11. Stata column types (`src/stata/polars_output.rs`, `src/lib.rs`):
    - `%tc`/`%tC` with a time-only display format (e.g. `%tcHH:MM:SS`) was
      read as `Time` (value modulo one day), silently dropping the date of
      values that had one. The display format only changes what Stata shows;
      the value is always milliseconds since 1960-01-01, so every `%tc`/`%tC`
      is now `DateTime`, like haven and pandas. `StataTimeFormatKind::Time`
      is gone.
    - Left-aligned formats (`%-td`, `%-tcHH:MM`, `%-tm`, ...) weren't
      recognised and stayed numbers; `stata_time_format_kind` now skips the
      `-` (haven misses these too).
    - `long` in formats < 113 is `Int64`: there -2147483648 is a valid value
      (only 2147483647 is missing), and R uses it for `NA_integer_`, so as
      Int32 it became NA in R. The per-batch fix-ups are now a list of
      `ColumnConversion`s (`Temporal` or `LongToInt64`, built by
      `column_conversions`, applied by `apply_stata_conversions`, the renamed
      `apply_stata_time_formats`); `schema_from_stata_metadata` takes the
      format version so the zero-row schema agrees.

    Unit tests `every_tc_format_is_a_datetime`,
    `left_aligned_and_old_style_formats_are_recognised`,
    `only_longs_before_format_113_are_widened`. Verified on all 591 fixtures:
    the only changes are 44 `long` columns in pre-113 files (Int32 → Int64,
    same values except -2147483648, which was NA in R) and
    `sample_pyreadstat.dta` `mytime` (Time → Datetime, now equal to haven).

12. Linted with clippy like the rest of `src/rust` (`Cargo.toml` `[lints]`:
    `warnings`, `clippy::unwrap_used` and `clippy::expect_used` denied;
    `clippy::too_many_arguments` allowed, as the readers pass many read
    options through each layer; `../clippy.toml` allows `unwrap`/`expect` in
    tests). Besides `cargo clippy --fix`'s mechanical changes:
    - `unwrap`/`expect` removed from library code: SAS string decoding writes
      into a `String` (`decode_string_into`), so the UTF-8 re-check is gone;
      `.por` dates/times use `into_date()`/`into_datetime()`/`into_time()`
      instead of a fallible cast; SPSS integer/float readers use
      `copy_from_slice`; SAS informative-null code matches on the `Option`
      instead of unwrapping it.
    - `ReadSource::len` renamed `byte_len` (a `len` without `is_empty`).
    - No `unsafe` (`unsafe_code = "forbid"`). The only block,
      `from_utf8_unchecked` on SPSS strings transcoded by encoding_rs
      (`spss/data.rs`), is now `Decoder::decode_to_string` into a reused
      `String` (which also drops a per-row zero-fill of the buffer).
    - `&mut Vec` parameters that only modify elements became `&mut [_]`;
      index loops became iterator loops; `ColumnSetup` alias in
      `stata/data.rs`.

    Verified: identical output on all 591 fixtures (labels, codes, `n_max =
    0`, `threads = 1`, slices, reversed column selections); Rust tests pass.

13. SPSS portable (`.por`) reading (`src/spss/por.rs`), exposed through
    `read_por`/`read_por_from_source` and `schema_from_por_metadata`:
    - The header is parsed once (`read_por_header`, replacing the duplicated
      `read_por_metadata_only`). It now keeps each variable's user-missing
      values (`PorMissing`: tag 8 values, tags 9/A/B as ranges, string ranges
      as values) and value labels (`PorLabelKey`, tag D applied to every
      listed variable), and errors if one of those records comes before any
      variable. Before, missing values and labels were skipped.
    - `PorReadOptions` (`value_labels_as_strings`, `missing_string_as_null`,
      `max_rows`) replaces the hard-coded behaviour: user-missing values are
      null, labelled numbers become their label (or the number as text, as
      for `.sav`) when `value_labels_as_strings`, empty strings are null when
      `missing_string_as_null`, and reading stops after `max_rows`.
    - `schema_from_por_metadata` takes the options, so labelled columns are
      `String` in the zero-row schema too.

    Verified: `sample.por` equals haven (codes, `as_factor()` labels, slices,
    zero rows). No fixture has user-missing values or empty strings.

14. `.por` in the format-agnostic API (`src/lib.rs`, `src/readstat_stream.rs`):
    `ReadStatFormat::Por` (detected from `.por`), so `readstat_schema`,
    `readstat_metadata_json` and both `readstat_batch_iter*_with_offset`
    handle portable files like the other formats. `por_batch_iter` reads the
    file whole up to `offset + n_rows` (there's no chunked `.por` reader) and
    returns at most one batch, after checking the requested columns and
    applying them, the offset and the row index.

    Verified: identical output on all 584 fixtures (codes, labels, empty
    strings kept, `n_max = 0`, slices, `threads = 1`, reversed column
    selections) before and after.

15. Metadata (`src/lib.rs` `readstat_metadata` / `ReadStatMetadata`): the
    row count, dataset label, encoding and per-variable `metadata_df` of any
    format, without decoding data. Fixes found by comparing every fixture's
    metadata with haven's:
    - SAS (`src/sas/metadata.rs`, `src/sas/types.rs`): the dataset label is
      read (text reference 130 bytes before the end of the row-size
      subheader, as ReadStat does; new `Metadata.file_label`); display formats
      include the width and decimals from the column format subheader (e.g.
      `BEST12`, `DOLLAR12.2`; `Column.format` keeps the bare name for date
      detection); labels keep leading spaces. haven drops the widths of
      32-bit files, which have them too (`productsales.sas7bdat` is
      `sashelp.prdsale`, whose `ACTUAL` is `DOLLAR12.2`).
    - XPT (`src/sas/xpt.rs`): a width without a format name is still a format
      (e.g. `12`), as in ReadStat.
    - SPSS (`src/spss/mod.rs` `format_string`, `src/spss/metadata.rs`):
      display formats are built from the print-format type codes (`F8.2`,
      `A20`, `DATE11`; was always null); very long strings get their full
      width (`A300`, not the segments' `A255`); the open ends of `LO THRU x`
      and `x THRU HI` missing ranges are infinities, not SPSS's lowest and
      highest doubles. `MetadataAccumulator::set_format` added.
    - `.por` (`src/spss/por.rs`): `metadata_df` now has display formats
      (with the shifted date/time type codes normalised, `por_format_code`),
      value labels and user-defined missing values (was names and labels only).
    - Stata (`src/stata/metadata.rs`): value-label codes kept in file order
      (a `HashSet` made it random) without the duplicate double copy of each
      key, and missing-value codes written as `.`, `.a` ... `.z`
      (`value_label_code`) instead of 2147483621...

    Unit tests `format_string_tests`, `open_end_tests`,
    `value_label_code_tests`. Verified: data output identical on all 584
    fixtures; metadata equal to haven's on every fixture except the pinned
    differences above.

16. Keeping SPSS user-defined missing values (`ScanOptions.keep_user_missing`,
    `PorReadOptions.keep_user_missing`): `SpssReader::keep_user_missing()`
    clears the variables' missing values and ranges before decoding, so they
    come back as values (system-missing values stay null); the `.sav` arm of
    `readstat_batch_iter*_with_offset` now opens the reader itself to do so,
    and `spss_batch_iter` is test-only. The `.por` decoder skips its
    user-missing check. Verified: equal to `haven::read_sav(user_na = TRUE)`
    on every SPSS fixture, with codes and with labels.

17. SAS value labels from a format catalog (`ScanOptions.sas_catalog`, new
    `src/sas/value_labels.rs`): `sas7bcat` parsing was kept but unused. With
    a catalog and `value_labels_as_strings`, `SasValueLabels` matches each
    column's display format against the catalog's formats (case-insensitive,
    trailing `.` dropped, `$` for string formats, as ReadStat) and the SAS
    arms of `readstat_batch_iter*_with_offset` and `readstat_schema` turn
    those numeric and string columns into text (dates etc. keep their type,
    in the schema too): labelled values become their label, others the
    value (numbers as text, as for SPSS). SAS special missing values stay
    null, so their labels aren't used. `readstat_metadata` takes the catalog
    and fills `value_label_codes`/`value_label_labels` from it (missing
    values as `.`, `.A` ...; `metadata_df::string_list_series`).

    Unit tests in `sas::value_labels`. Verified: `hadley.sas7bdat` with
    `formats.sas7bcat` equals `haven::read_sas(catalog_file =)` with labels;
    `tagged-na` differs only in the special missing values haven labels.

18. Stata strings longer in UTF-8 than in the file were cut short
    (`src/stata/data.rs` `read_str_into`). `Decoder::decode_to_string` never
    grows its `String`, which was sized to the field width, so a Windows-1252
    `str10` holding `Düsseldorf` (11 bytes in UTF-8) came out as `Düsseldor`;
    any pre-118 file whose non-ASCII text nearly filled its width lost its
    end. The worst-case UTF-8 length is now reserved first, as the SPSS
    decoder already did. Unit tests `read_str_tests`; R test with a patched
    Windows-1252 Stata 13 file, equal to haven.

19. Stata text encoding override (`ScanOptions.stata_encoding`): formats
    before 118 don't record their encoding and are read as Windows-1252,
    which is wrong for files written on non-Western systems (GBK, Big5,
    Shift-JIS ...) or holding UTF-8. `read_metadata` takes an optional
    encoding, used by the new `StataReader::open_with_encoding` /
    `open_source_with_encoding`; the Stata arms of
    `readstat_batch_iter*_with_offset`, `readstat_schema` and
    `readstat_metadata` open their reader with it (`stata_batch_iter` is
    test-only). `readstat_metadata` takes `&ScanOptions` (its `sas_catalog`
    and `stata_encoding`) instead of the catalog alone. Verified against
    `haven::read_dta(encoding =)` on GBK and UTF-8 Stata 13 files.

20. SPSS files whose header doesn't record the row count (-1, written by
    programs that stream the data) were read as empty: the readers stop at
    `Metadata.row_count`, which was the header's count clamped to 0. Now
    `SpssReader::open_source` counts the rows when the header's is negative
    (`spss::data::count_rows`: from the data section's length when
    uncompressed, by expanding the bytecode or zsav blocks without decoding
    otherwise), and `readstat_metadata` reports it. R tests with haven files
    whose count was set to -1, uncompressed, bytecode and zsav, equal to
    haven.

21. Stata `str#` values lost their trailing spaces
    (`src/stata/data.rs` `read_str_into`). Stata pads them with NULs, so
    spaces are part of the value (a value of only spaces came out empty, and
    so null). Now they are kept, as in strLs and as haven 2.6.0 (ReadStat)
    reads them. Unit test `strings_keep_trailing_spaces`; the stata16
    fixtures equal haven.

22. Value labels of Stata files before format 110 (`src/stata/metadata.rs`
    `layout_for_version` / `read_value_labels`). Up to format 105 a table is
    a 2-byte entry count, a 9-byte name, 1 byte of padding, the 2-byte
    values and then 8-byte labels; it was read as a byte length with a
    12-byte name, giving one garbage label per table (format 104) or none
    (format 105). Formats 106 to 109 have the new tables but 9-byte names,
    not 33, so no table was found (format 108). The name is now as long as
    a variable name, and old tables are read by entry count. R tests on the
    stata4 fixtures (formats 102 to 108), equal to haven 2.6.0.

23. SAS display formats like ReadStat's (`src/sas/metadata.rs`
    `sas_format`, `src/sas/xpt.rs`): a sas7bdat format with a width but no
    name (SAS's `w.d`, e.g. `12.`) was dropped, and a format without
    decimals now ends in a period, as haven reports them: in xpt files when
    it has a width (`BEST12.`, `12.`), in sas7bdat files always (`BEST12.`,
    `$6.`, `DATE.`; haven >= 2.6.1). A sas7bdat name that already has a
    period and no width or decimals (stored whole by older ReadStat writers)
    is kept as it is; decimals without a width, which ReadStat rejects, give
    `NAME.d`. Unit tests in `sas::metadata::tests`; the metadata of every
    fixture equals haven's.

24. An `is_string` column in `metadata_df` (`src/metadata_df.rs`,
    `src/stata/metadata.rs`): whether each variable holds strings, so the
    value labels and missing values can be typed like the variable. It
    follows `string_width_bytes`, except for Stata strLs, which have no width
    and are marked with the new `MetadataAccumulator::set_string_without_width`.
    R test: every fixture's variable types equal haven's column types.

25. `.por` display widths (`src/spss/por.rs`): portable files record none,
    so the print format's width is used, as ReadStat (and haven) does; was
    null. R test: every SPSS fixture's display settings equal haven's.

26. Upstream's `inspect_sas_missing_bits` test (`src/sas/data.rs`) deleted:
    an `#[ignore]`d debugging aid that printed a fixture's NaN bit patterns
    and asserted nothing, reading a path of the upstream repository that
    doesn't exist here.

27. The error for an informative-null indicator column that a file already
    has (`check_informative_null_collisions`, `src/lib.rs`) names the column
    it was for and no longer says to choose a different suffix, which
    `missing_codes` doesn't let R users do. R snapshot test in
    `test-errors.R`.

28. SAS compressed rows with a corrupt length (`src/sas/data.rs`,
    `src/sas/decompressor/`), ported from upstream `e079c669` (after 0.27.1)
    without its `bad_rows` option or stderr warnings. A row pointer with
    compression 4 whose recorded length exceeds the row length was skipped as
    metadata, so the read then failed the row-count check. Code 4 only ever
    marks rows, so such a row is now kept (`DataSubheader.declared_length`),
    its length cut to the page end, and decoded until the row is full, as SAS
    does; if it decodes to less than a row, the read fails. `decompress_into`
    returns the number of bytes decoded. Unit tests in
    `corrupt_length_tests` corrupt a pointer in `test2` (RLE) and `test3`
    (RDC) and read them sequentially and in ordered parallel chunks of 3
    rows: a long length reads like the original file, and a row that starts
    at the page's last byte, so it can't fill the row, is an error.

    Verified: the corrupted files equal the originals; haven fails on both.

29. Invalid UTF-8 in SPSS strings (`src/spss/data.rs`, the string decoder
    of the data reader): a string was cut at its first malformed byte
    (`ab\xffdef` read as `ab`), and one starting with a malformed byte
    became empty, so null. Each malformed sequence now becomes U+FFFD and the
    rest is kept, as with the other SPSS encodings and with Stata and SAS
    text (haven errors), except a character cut off at the end, which is
    dropped as before (see 30). R tests in `test-spss.R`.

30. One decoder for the text of every format (`decode_field` /
    `decode_field_into` in `src/text_utils.rs`), as ReadStat converts text
    with iconv (and so haven): a character cut off at the end of a field
    (a writer cutting a multi-byte character at the field's width) is
    dropped, as iconv's EINVAL, which ReadStat accepts; each other malformed
    sequence becomes U+FFFD. It decodes with `encoding_rs` and
    `last = false`, so a sequence the input ends inside stays pending and
    is dropped. A cut-off character was U+FFFD in every encoding but SPSS
    UTF-8 (patch 29's `without_cut_off_char`, which this replaces). Also no
    BOM handling: SAS and Stata used `Encoding::decode`, which drops a
    leading BOM and can switch to UTF-16 on one; a field isn't a document.
    Used by the SAS (`sas/encoding.rs`), xpt, Stata (`stata/encoding.rs`,
    `stata/data.rs` `read_str_into`) and SPSS (`spss/data.rs`,
    `spss/metadata.rs`, `metadata_df.rs` `redecode`) data and metadata text;
    file-structure fields (tags, record keys) are unchanged. Unit tests in
    `text_utils::tests` (UTF-8, GBK, GB18030, Big5, Shift_JIS, EUC-JP,
    EUC-KR); R tests: a cut-off GBK character in a Stata, SPSS and SAS file
    is read like haven.

31. A warning channel (`src/diagnostics.rs`): `Diagnostics` collects
    `WarningKind`s from any thread, keeping per kind the count and the first
    5 locations (the smallest, so reports don't depend on threads), and
    `take()` returns them as `WarningReport`s. A read gets one through
    `ScanOptions::diagnostics` (default `None`: no warnings collected); the
    SAS reader carries it in `Metadata::diagnostics`, so every `DataReader`,
    parallel ones included, reports into it. The first kind is
    `CorruptRowLength`: a compressed row read past its corrupt length
    (patch 28), at its 1-based row in the file. Our crate passes it in from
    R and raises the reports as classed cli warnings after the read (or
    before the error when it fails). Unit tests in `diagnostics::tests` and
    `sas::data::corrupt_length_tests` (row numbers, sequential and
    parallel); R snapshot tests in `test-warnings.R`.

32. More warnings through patch 31's channel, in the order they are
    reported (the file's problems before its data's):
    - `SasEncoding`: a SAS file's encoding code isn't a SAS encoding (read as
      Windows-1252, as before), or is one `encoding_rs` lacks and
      `sas/encoding.rs` substitutes another for (DOS/IBM code pages as
      Windows-1252, Mac encodings as MacRoman, EUC-TW as Big5, ...;
      `is_substitute`). Code 0, which SAS writes when it records none, isn't
      warned about. Collected while opening (`MetadataBuilder::opened`, then
      `Metadata::opened`) and merged into the diagnostics by
      `Sas7bdatReader::set_diagnostics`. Also MACUKRAINE is now decoded as
      x-mac-cyrillic (the Ukrainian variant in `encoding_rs`), not MacRoman.
    - `ColumnTextOutOfRange`: a SAS column name, format or label (or the
      file label) whose text block index is past the blocks, read from the
      last one as before (ReadStat errors). Collected while opening, located
      by column.
    - `UnreadableCatalogBlocks`: catalog blocks `read_sas7bcat` skipped, or
      parsed fewer labels of than they record (`Block` in `sas/catalog.rs`;
      ReadStat errors); `read_sas7bcat_with_diagnostics` reports them.
    - `InvalidText`: data values with malformed bytes, read as U+FFFD, by
      column. `decode_field_into` (and SAS `decode_string_into`) now return
      whether there were malformed bytes (a cut-off last character isn't
      one); each string column of a batch has an `InvalidTextTally` (SAS
      `DataFrameBuilder`, Stata `StringScratch`, SPSS `ColumnBuilder::Utf8`,
      xpt `XptBatchBuilder`) that reports its count when dropped. Stata strL
      values keep whether they had malformed bytes. The Stata and SPSS
      readers get the diagnostics like SAS (`set_diagnostics`, carried in
      their `Metadata`), xpt as an argument of `xpt_batch_iter`. Metadata
      text (names, labels) isn't reported.
    Unit tests in `diagnostics::tests`, `sas::encoding::tests`,
    `text_utils::tests` and `readstat_stream::diagnostics_tests` (counts
    however a read is split into batches and threads); R tests and snapshots
    in `test-warnings.R`. No fixture warns except
    `stata1_encoding_118.dta`, a Stata 118 file holding Latin-1 text.
