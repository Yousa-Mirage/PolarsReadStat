//! Pure Rust SAS7BDAT reader with Polars and Arrow output
//!
//! This library reads SAS7BDAT files and outputs Polars DataFrames or Apache Arrow RecordBatches.
//! It supports all format variants (32/64-bit, big/little endian) and
//! all compression types (None, RLE, RDC).

pub mod diagnostics;
pub mod metadata_df;
pub(crate) mod parallel;
mod readstat_stream;
pub mod sas;
pub mod source;
pub mod spss;
pub mod stata;
pub(crate) mod text_utils;

pub use diagnostics::{Diagnostics, WarningKind, WarningReport};
pub use source::{InMemorySource, LocalFileSource, ReadSeek, ReadSource};

pub(crate) use sas::buffer;
pub use sas::catalog::{
    read_sas7bcat, read_sas7bcat_from_source, read_sas7bcat_with_diagnostics, CatalogKey,
    CatalogMap,
};
pub(crate) use sas::constants;
pub(crate) use sas::data;
pub(crate) use sas::decompressor;
pub(crate) use sas::encoding;
pub(crate) use sas::error;
pub(crate) use sas::page;
pub use sas::polars_output as sas_polars_output;
pub(crate) use sas::types;
pub(crate) use sas::value;
pub use spss::polars_output as spss_polars_output;
pub use stata::polars_output as stata_polars_output;

pub use sas::header;
pub use sas::metadata;
pub use sas::reader;

pub use sas::metadata_json_from_meta as sas_metadata_json_from_meta;
pub use sas::{
    read_xpt_metadata, read_xpt_metadata_from_source, schema_from_xpt_metadata, XptMetadata,
};
pub use sas::{
    Compression, Endian, Format, Header as SasHeader, Metadata as SasMetadata, Platform,
};
pub use sas::{Error, Result, Sas7bdatReader};

pub use readstat_stream::{
    readstat_batch_iter, readstat_batch_iter_from_source,
    readstat_batch_iter_from_source_with_offset, readstat_batch_iter_with_offset,
    ReadstatBatchIter, ReadstatBatchStream,
};

pub use spss::metadata_json_from_meta as spss_metadata_json_from_meta;
pub use spss::{
    metadata_json_por, metadata_json_por_from_source, metadata_por, metadata_por_from_source,
    read_por, read_por_from_source, schema_from_por_metadata, PorLabelKey, PorMetadata, PorMissing,
    PorReadOptions, PorVariable,
};
pub use spss::{
    Alignment as SpssAlignment, Error as SpssError, Header as SpssHeader, Measure as SpssMeasure,
    Metadata as SpssMetadata, Result as SpssResult, SpssReader,
};
pub use stata::metadata_json_from_meta as stata_metadata_json_from_meta;
pub use stata::{
    compress_df, CompressOptions, Error as StataError, Header as StataHeader,
    Metadata as StataMetadata, Result as StataResult, StataReader,
};

use polars::prelude::DataFrame;
use polars::runtime::THREAD_POOL as POOL;
use std::path::Path;

/// Drop `rx` (disconnecting it) so workers blocked in `send` wake with an error.
/// Call this in `Drop` *before* joining worker threads: struct fields are only
/// dropped after `Drop::drop` returns, so a receiver left in place keeps the
/// channel open and the join waits forever on a worker stuck on a full channel.
pub(crate) fn disconnect_receiver<T>(rx: &mut std::sync::mpsc::Receiver<T>) {
    *rx = std::sync::mpsc::channel().1;
}

/// Default rows per batch for rows of `row_bytes` raw bytes: about 4MB of row data, the
/// range where batches were both fastest and lightest. Very wide rows still get batches
/// of up to ~32MB rather than one or two rows, whose per-column overhead dominates.
pub(crate) fn default_batch_rows(row_bytes: usize) -> usize {
    const TARGET_BYTES: usize = 4 << 20;
    const MAX_BYTES: usize = 32 << 20;
    let row_bytes = row_bytes.max(1);
    let min_rows = (MAX_BYTES / row_bytes).clamp(1, 1_000);
    (TARGET_BYTES / row_bytes).clamp(min_rows, 100_000)
}

pub(crate) fn default_thread_count() -> usize {
    let polars_threads = POOL.current_num_threads().max(1);
    let physical = num_cpus::get_physical().max(1);
    polars_threads.min(physical)
}

/// Which columns to track informative nulls for.
#[derive(Debug, Clone)]
pub enum InformativeNullColumns {
    /// All eligible columns (numeric for Stata/SAS; numeric + declared-missing strings for SPSS).
    All,
    /// Only the named columns.
    Selected(Vec<String>),
}

/// How to represent the null indicator in the output DataFrame.
#[derive(Debug, Clone)]
pub enum InformativeNullMode {
    /// Add a separate `String` column named `<col><suffix>` right after the original column.
    SeparateColumn { suffix: String },
    /// Combine each `(col, col_null)` pair into a `Struct{value, null_indicator}` column.
    Struct,
    /// Merge into a single `String` column via `coalesce(cast(col, Str), col_null)`.
    MergedString,
}

impl Default for InformativeNullMode {
    fn default() -> Self {
        InformativeNullMode::SeparateColumn {
            suffix: "_null".to_string(),
        }
    }
}

/// Options for capturing informative (user-defined) missing value indicators.
///
/// When present in `ScanOptions`, user-defined missing values in Stata, SAS, and SPSS
/// are represented as null in the data column AND as a string indicator in a parallel column
/// (or struct/merged string depending on `mode`).
///
/// System missing (`.`) always becomes a plain null (no indicator).
#[derive(Debug, Clone)]
pub struct InformativeNullOpts {
    /// Which columns to track. Required — there is no default (you must actively opt in).
    pub columns: InformativeNullColumns,
    /// How to expose the indicator in the output. Default: `SeparateColumn { suffix: "_null" }`.
    pub mode: InformativeNullMode,
    /// If true, prefer a value label for the indicator string when one is defined (default: true).
    pub use_value_labels: bool,
}

impl InformativeNullOpts {
    pub fn new(columns: InformativeNullColumns) -> Self {
        Self {
            columns,
            mode: InformativeNullMode::default(),
            use_value_labels: true,
        }
    }
}

#[derive(Debug, Clone)]
pub struct ScanOptions {
    pub threads: Option<usize>,
    pub chunk_size: Option<usize>,
    pub missing_string_as_null: Option<bool>,
    pub informative_nulls: Option<InformativeNullOpts>,
    pub value_labels_as_strings: Option<bool>,
    pub preserve_order: Option<bool>,
    pub row_index_name: Option<String>,
    pub compress_opts: CompressOptionsLite,
    /// Keep SPSS user-defined missing values as values instead of nulls.
    pub keep_user_missing: bool,
    /// A SAS format catalog (`.sas7bcat`) holding the value labels of SAS
    /// columns, applied when `value_labels_as_strings`.
    pub sas_catalog: Option<std::sync::Arc<CatalogMap>>,
    /// The text encoding of Stata files, instead of the format's default
    /// (UTF-8 from format 118, else Windows-1252, as formats before 118
    /// don't record theirs).
    pub stata_encoding: Option<&'static encoding_rs::Encoding>,
    /// Where the read records the problems it works around (see
    /// [`diagnostics`]); none are recorded without one.
    pub diagnostics: Option<std::sync::Arc<Diagnostics>>,
}

impl Default for ScanOptions {
    fn default() -> Self {
        Self {
            threads: None,
            chunk_size: None,
            missing_string_as_null: Some(true),
            informative_nulls: None,
            value_labels_as_strings: Some(true),
            preserve_order: Some(false),
            row_index_name: None,
            compress_opts: CompressOptionsLite::default(),
            keep_user_missing: false,
            sas_catalog: None,
            stata_encoding: None,
            diagnostics: None,
        }
    }
}

#[derive(Debug, Clone, Default)]
pub struct CompressOptionsLite {
    pub enabled: bool,
    pub cols: Option<Vec<String>>,
    pub compress_numeric: bool,
    pub datetime_to_date: bool,
    pub string_to_numeric: bool,
}

/// Check that adding informative null indicator columns won't collide with existing column names.
/// Called once before reading begins. `var_names` is the full list of column names in the file.
/// `indicator_col_names` is the set of `(main_col_name, indicator_col_name)` pairs that will be added.
pub fn check_informative_null_collisions(
    var_names: &[&str],
    indicator_col_names: &[(String, String)],
) -> polars::prelude::PolarsResult<()> {
    let existing: std::collections::HashSet<&str> = var_names.iter().copied().collect();
    for (main_name, indicator_name) in indicator_col_names {
        if existing.contains(indicator_name.as_str()) {
            return Err(polars::prelude::PolarsError::ComputeError(
                format!(
                    "can't add column '{indicator_name}' for the missing values of \
                     '{main_name}': the file already has a column of that name"
                )
                .into(),
            ));
        }
    }
    Ok(())
}

/// Build the list of `(main_col_name, indicator_col_name)` pairs for the informative null feature,
/// given the variable names in the file and the user's column selection.
/// `eligible_col_names` is the subset of `var_names` that are eligible (numeric for Stata/SAS,
/// numeric+declared-missing-strings for SPSS).
pub fn informative_null_pairs(
    var_names: &[&str],
    eligible_col_names: &[&str],
    opts: &InformativeNullOpts,
) -> Vec<(String, String)> {
    let suffix = match &opts.mode {
        InformativeNullMode::SeparateColumn { suffix } => suffix.as_str(),
        InformativeNullMode::Struct | InformativeNullMode::MergedString => "_null",
    };
    let eligible_set: std::collections::HashSet<&str> =
        eligible_col_names.iter().copied().collect();
    match &opts.columns {
        InformativeNullColumns::All => var_names
            .iter()
            .filter(|&&n| eligible_set.contains(n))
            .map(|&n| (n.to_string(), format!("{}{}", n, suffix)))
            .collect(),
        InformativeNullColumns::Selected(selected) => selected
            .iter()
            .filter(|n| eligible_set.contains(n.as_str()))
            .map(|n| (n.clone(), format!("{}{}", n, suffix)))
            .collect(),
    }
}

/// Build a schema that incorporates indicator columns (or struct / merged-string columns) for the
/// given `pairs` of (main_column, indicator_column) according to `mode`.
/// `base` is the schema without any indicator columns.
pub(crate) fn build_indicator_schema(
    base: polars::prelude::Schema,
    pairs: &[(String, String)],
    mode: &InformativeNullMode,
) -> polars::prelude::Schema {
    use polars::prelude::{DataType, Field, Schema};
    use std::collections::{HashMap, HashSet};

    if pairs.is_empty() {
        return base;
    }

    match mode {
        InformativeNullMode::SeparateColumn { .. } => {
            let pairs_map: HashMap<&str, &str> = pairs
                .iter()
                .map(|(m, i)| (m.as_str(), i.as_str()))
                .collect();
            let indicator_set: HashSet<&str> = pairs.iter().map(|(_, i)| i.as_str()).collect();
            let mut schema = Schema::with_capacity(base.len() + pairs.len());
            for (name, dtype) in base.iter() {
                if indicator_set.contains(name.as_str()) {
                    continue;
                }
                schema.with_column(name.clone(), dtype.clone());
                if let Some(&ind) = pairs_map.get(name.as_str()) {
                    schema.with_column(ind.into(), DataType::String);
                }
            }
            schema
        }
        InformativeNullMode::Struct => {
            let pair_set: HashSet<&str> = pairs.iter().map(|(m, _)| m.as_str()).collect();
            let mut schema = Schema::with_capacity(base.len());
            for (name, dtype) in base.iter() {
                if pair_set.contains(name.as_str()) {
                    let struct_dtype = DataType::Struct(vec![
                        Field::new(name.clone(), dtype.clone()),
                        Field::new("null_indicator".into(), DataType::String),
                    ]);
                    schema.with_column(name.clone(), struct_dtype);
                } else {
                    schema.with_column(name.clone(), dtype.clone());
                }
            }
            schema
        }
        InformativeNullMode::MergedString => {
            let pair_set: HashSet<&str> = pairs.iter().map(|(m, _)| m.as_str()).collect();
            let mut schema = Schema::with_capacity(base.len());
            for (name, dtype) in base.iter() {
                if pair_set.contains(name.as_str()) {
                    schema.with_column(name.clone(), DataType::String);
                } else {
                    schema.with_column(name.clone(), dtype.clone());
                }
            }
            schema
        }
    }
}

/// Apply the informative null output mode to a DataFrame that already contains separate indicator
/// columns (named per `pairs`). Called at the end of each batch.
pub fn apply_informative_null_mode(
    df: polars::prelude::DataFrame,
    mode: &InformativeNullMode,
    pairs: &[(String, String)],
) -> polars::prelude::PolarsResult<polars::prelude::DataFrame> {
    use polars::prelude::*;

    if pairs.is_empty() {
        return Ok(df);
    }

    match mode {
        InformativeNullMode::SeparateColumn { .. } => {
            // Columns are already separate; just ensure indicator cols are interleaved
            // right after their main col. Build the desired column order.
            let orig_names: Vec<&PlSmallStr> = df.get_column_names();
            let indicator_set: std::collections::HashSet<&str> =
                pairs.iter().map(|(_, ind)| ind.as_str()).collect();
            let main_to_ind: std::collections::HashMap<&str, &str> = pairs
                .iter()
                .map(|(m, i)| (m.as_str(), i.as_str()))
                .collect();

            // Build interleaved order: for each col, emit it, then its indicator if any
            let mut ordered: Vec<String> = Vec::with_capacity(orig_names.len());
            for name in &orig_names {
                let name_str: &str = name.as_str();
                if indicator_set.contains(name_str) {
                    continue; // will be inserted after the main col
                }
                ordered.push(name_str.to_string());
                if let Some(&ind) = main_to_ind.get(name_str) {
                    if indicator_set.contains(ind) {
                        ordered.push(ind.to_string());
                    }
                }
            }
            let ordered_refs: Vec<&str> = ordered.iter().map(|s| s.as_str()).collect();
            df.select(ordered_refs)
        }
        InformativeNullMode::Struct => {
            // Combine each (main, indicator) pair into a Struct column, replacing the main
            let mut df = df;
            let height = df.height();
            for (main, ind) in pairs {
                let main_s = df.column(main)?.as_materialized_series().clone();
                let ind_s = df
                    .column(ind)?
                    .as_materialized_series()
                    .clone()
                    .with_name("null_indicator".into());
                let st = StructChunked::from_series(
                    main.as_str().into(),
                    height,
                    [main_s, ind_s].iter(),
                )?;
                df.with_column(st.into_series().into_column())?;
            }
            Ok(df.drop_many(pairs.iter().map(|(_, ind)| ind.as_str())))
        }
        InformativeNullMode::MergedString => {
            // coalesce(cast(main, String), indicator) → replaces main column
            let mut df = df;
            for (main, ind) in pairs {
                let main_s = df.column(main)?.cast(&DataType::String)?;
                let ind_s = df.column(ind)?.cast(&DataType::String)?;
                let main_ca = main_s.str()?;
                let merged = main_ca
                    .zip_with(&main_ca.is_not_null(), ind_s.str()?)?
                    .with_name(main.as_str().into());
                df.with_column(merged.into_series().into_column())?;
            }
            Ok(df.drop_many(pairs.iter().map(|(_, ind)| ind.as_str())))
        }
    }
}

/// Error if `row_index_name` matches one of the file's column names.
pub(crate) fn check_row_index_collision<'a>(
    row_index_name: Option<&str>,
    mut column_names: impl Iterator<Item = &'a str>,
) -> polars::prelude::PolarsResult<()> {
    if let Some(name) = row_index_name {
        if column_names.any(|c| c == name) {
            return Err(polars::prelude::PolarsError::ComputeError(
                format!("row_index_name '{name}' collides with existing column").into(),
            ));
        }
    }
    Ok(())
}

/// Map requested column names to their positions in `all_names`.
pub(crate) fn resolve_column_indices<'a>(
    all_names: impl Iterator<Item = &'a str>,
    cols: Option<&[String]>,
) -> polars::prelude::PolarsResult<Option<Vec<usize>>> {
    let Some(cols) = cols else { return Ok(None) };
    let lookup: std::collections::HashMap<&str, usize> =
        all_names.enumerate().map(|(i, n)| (n, i)).collect();
    cols.iter()
        .map(|name| {
            lookup
                .get(name.as_str())
                .copied()
                .ok_or_else(|| polars::prelude::PolarsError::ColumnNotFound(name.clone().into()))
        })
        .collect::<polars::prelude::PolarsResult<Vec<_>>>()
        .map(Some)
}

pub(crate) fn append_row_index(
    df: polars::prelude::DataFrame,
    name: &str,
    start: usize,
) -> polars::prelude::PolarsResult<polars::prelude::DataFrame> {
    use polars::prelude::IdxSize;

    df.with_row_index(name.into(), Some(start as IdxSize))
}

fn row_index_dtype() -> polars::prelude::DataType {
    use polars::prelude::{DataType, IdxSize};

    if std::mem::size_of::<IdxSize>() == std::mem::size_of::<u32>() {
        DataType::UInt32
    } else {
        DataType::UInt64
    }
}

pub(crate) fn append_row_index_schema(
    mut schema: polars::prelude::Schema,
    name: &str,
) -> polars::prelude::PolarsResult<polars::prelude::Schema> {
    use polars::prelude::PolarsError;

    if schema.get(name).is_some() {
        return Err(PolarsError::ComputeError(
            format!("row_index_name '{name}' collides with existing column").into(),
        ));
    }
    schema.with_column(name.into(), row_index_dtype());
    Ok(schema)
}

pub fn compress_df_if_enabled(
    df: &DataFrame,
    opts: &CompressOptionsLite,
) -> std::result::Result<DataFrame, String> {
    if !opts.enabled {
        return Ok(df.clone());
    }
    let compress_opts = CompressOptions {
        compress_numeric: opts.compress_numeric,
        check_date_time: opts.datetime_to_date,
        check_string: opts.string_to_numeric,
        check_string_only: false,
        cast_all_null_to_boolean: true,
        no_boolean: false,
        cols: opts.cols.clone(),
        use_stata_bounds: false,
    };
    compress_df(df, compress_opts).map_err(|e| e.to_string())
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReadStatFormat {
    Sas,
    SasXpt,
    Stata,
    Spss,
    Por,
}

fn detect_format(path: &Path) -> Option<ReadStatFormat> {
    let ext = path
        .extension()
        .and_then(|s| s.to_str())?
        .to_ascii_lowercase();
    match ext.as_str() {
        "sas7bdat" | "sas7bcat" => Some(ReadStatFormat::Sas),
        "xpt" | "xpt5" | "xpt8" => Some(ReadStatFormat::SasXpt),
        "dta" => Some(ReadStatFormat::Stata),
        "sav" | "zsav" => Some(ReadStatFormat::Spss),
        "por" => Some(ReadStatFormat::Por),
        _ => None,
    }
}

/// Format-agnostic output schema, built from the file's metadata (no data is read).
pub fn readstat_schema(
    path: impl AsRef<Path>,
    opts: Option<ScanOptions>,
    format: Option<ReadStatFormat>,
) -> polars::prelude::PolarsResult<polars::prelude::SchemaRef> {
    use polars::prelude::PolarsError;
    let path = path.as_ref();
    let opts = opts.unwrap_or_default();
    let format = format
        .or_else(|| detect_format(path))
        .ok_or_else(|| PolarsError::ComputeError("unknown file extension".into()))?;
    let err = |e: &dyn std::fmt::Display| PolarsError::ComputeError(e.to_string().into());
    let informative_nulls = opts.informative_nulls.as_ref();
    let row_index_name = opts.row_index_name.as_deref();
    let value_labels_as_strings = opts.value_labels_as_strings.unwrap_or(true);
    let schema = match format {
        ReadStatFormat::Sas => {
            let reader = sas::Sas7bdatReader::open(path).map_err(|e| err(&e))?;
            let schema = sas::polars_output::schema_from_sas_metadata(
                reader.metadata(),
                informative_nulls,
                row_index_name,
            )?;
            match (&opts.sas_catalog, value_labels_as_strings) {
                (Some(catalog), true) => {
                    sas::value_labels::SasValueLabels::new(&reader.metadata().columns, catalog)
                        .apply_schema(schema)
                }
                _ => schema,
            }
        }
        ReadStatFormat::SasXpt => {
            let meta = sas::read_xpt_metadata(path)?;
            sas::schema_from_xpt_metadata(&meta, None, row_index_name)?
        }
        ReadStatFormat::Stata => {
            let reader = stata::StataReader::open_with_encoding(path, opts.stata_encoding)
                .map_err(|e| err(&e))?;
            stata::polars_output::schema_from_stata_metadata(
                reader.metadata(),
                reader.header().version,
                value_labels_as_strings,
                informative_nulls,
                row_index_name,
            )?
        }
        ReadStatFormat::Spss => {
            let reader = spss::SpssReader::open(path).map_err(|e| err(&e))?;
            spss::polars_output::schema_from_spss_metadata(
                reader.metadata(),
                value_labels_as_strings,
                informative_nulls,
                row_index_name,
            )?
        }
        ReadStatFormat::Por => {
            let meta = spss::metadata_por(path).map_err(|e| err(&e))?;
            let opts = spss::PorReadOptions {
                value_labels_as_strings,
                ..spss::PorReadOptions::default()
            };
            let schema = spss::schema_from_por_metadata(&meta, opts);
            match row_index_name {
                Some(name) => append_row_index_schema(schema, name)?,
                None => schema,
            }
        }
    };
    Ok(std::sync::Arc::new(schema))
}

/// File-level metadata of a file and its per-variable metadata table.
#[derive(Debug, Clone)]
pub struct ReadStatMetadata {
    /// Rows the data has, if the file records it (`.xpt` and `.por` don't).
    pub row_count: Option<u64>,
    /// The dataset's label.
    pub file_label: Option<String>,
    /// The character encoding of the file's text, if it records one.
    pub encoding: Option<String>,
    /// One row per variable, with the columns of
    /// [`metadata_df::MetadataAccumulator::into_dataframe`].
    pub variables: DataFrame,
}

/// Format-agnostic metadata, read without decoding any data.
///
/// Of `opts`, only `sas_catalog` (the value labels of a SAS file, which the
/// data file doesn't hold) and `stata_encoding` apply.
pub fn readstat_metadata(
    path: impl AsRef<Path>,
    format: Option<ReadStatFormat>,
    opts: &ScanOptions,
) -> polars::prelude::PolarsResult<ReadStatMetadata> {
    use polars::prelude::PolarsError;
    let path = path.as_ref();
    let format = format
        .or_else(|| detect_format(path))
        .ok_or_else(|| PolarsError::ComputeError("unknown file extension".into()))?;
    let err = |e: &dyn std::fmt::Display| PolarsError::ComputeError(e.to_string().into());
    let non_empty = |s: &str| (!s.trim().is_empty()).then(|| s.trim().to_string());
    let meta = match format {
        ReadStatFormat::Sas => {
            let reader = sas::Sas7bdatReader::open(path).map_err(|e| err(&e))?;
            let meta = reader.metadata();
            let mut variables = meta.metadata_df.clone();
            if let Some(catalog) = opts.sas_catalog.as_deref() {
                let (codes, labels) = meta
                    .columns
                    .iter()
                    .map(|col| {
                        sas::value_labels::catalog_format(catalog, &col.format)
                            .map(|entries| {
                                entries
                                    .iter()
                                    .map(|(key, label)| {
                                        (sas::value_labels::catalog_key_text(key), label.clone())
                                    })
                                    .unzip()
                            })
                            .unzip()
                    })
                    .unzip();
                variables.with_column(
                    metadata_df::string_list_series("value_label_codes", codes)?.into(),
                )?;
                variables.with_column(
                    metadata_df::string_list_series("value_label_labels", labels)?.into(),
                )?;
            }
            ReadStatMetadata {
                row_count: Some(meta.row_count as u64),
                file_label: non_empty(&meta.file_label),
                encoding: Some(sas::encoding::get_encoding_name(meta.encoding_byte).to_string()),
                variables,
            }
        }
        ReadStatFormat::SasXpt => {
            let meta = sas::read_xpt_metadata(path)?;
            ReadStatMetadata {
                row_count: None,
                file_label: non_empty(&meta.file_label),
                encoding: None,
                variables: meta.metadata_df,
            }
        }
        ReadStatFormat::Stata => {
            let reader = stata::StataReader::open_with_encoding(path, opts.stata_encoding)
                .map_err(|e| err(&e))?;
            let meta = reader.metadata();
            ReadStatMetadata {
                row_count: Some(meta.row_count),
                file_label: meta.data_label.as_deref().and_then(non_empty),
                encoding: Some(meta.encoding.name().to_string()),
                variables: meta.metadata_df.clone(),
            }
        }
        ReadStatFormat::Spss => {
            let reader = spss::SpssReader::open(path).map_err(|e| err(&e))?;
            let meta = reader.metadata();
            // Counted from the data when the header doesn't record it.
            ReadStatMetadata {
                row_count: Some(meta.row_count),
                file_label: reader.header().data_label.as_deref().and_then(non_empty),
                encoding: Some(meta.encoding.name().to_string()),
                variables: meta.metadata_df.clone(),
            }
        }
        ReadStatFormat::Por => {
            let meta = spss::metadata_por(path).map_err(|e| err(&e))?;
            ReadStatMetadata {
                row_count: None,
                file_label: non_empty(&meta.file_label),
                encoding: None,
                variables: meta.metadata_df,
            }
        }
    };
    Ok(meta)
}

/// Format-agnostic metadata JSON (dispatches by extension).
pub fn readstat_metadata_json(
    path: impl AsRef<Path>,
    format: Option<ReadStatFormat>,
) -> std::result::Result<String, String> {
    let path = path.as_ref();
    let format = format
        .or_else(|| detect_format(path))
        .ok_or("unknown file extension".to_string())?;
    match format {
        ReadStatFormat::Sas => sas::metadata_json(path).map_err(|e| e.to_string()),
        ReadStatFormat::SasXpt => sas::xpt::xpt_metadata_json(path).map_err(|e| e.to_string()),
        ReadStatFormat::Stata => stata::metadata_json(path).map_err(|e| e.to_string()),
        ReadStatFormat::Spss => spss::metadata_json(path).map_err(|e| e.to_string()),
        ReadStatFormat::Por => spss::metadata_json_por(path).map_err(|e| e.to_string()),
    }
}
