//! Bridge from polars-readstat-rs batch iterators to an Arrow C stream.
//!
//! r-polars is a separately compiled library with its own polars version, so
//! data crosses over through the Arrow C Stream interface: we fill an
//! `ArrowArrayStream` that R allocated (via nanoarrow), and r-polars imports it
//! with `as_polars_series()`. Each stream element is a struct array whose
//! fields are the selected columns.

use std::any::Any;
use std::panic::{AssertUnwindSafe, catch_unwind};

use polars::prelude::{
    CompatLevel, DataFrame, DataType, IntoColumn, PolarsError, PolarsResult, Schema, SchemaExt,
    TimeZone,
};
use polars_arrow::array::{Array, StructArray};
use polars_arrow::datatypes::{ArrowDataType, Field as ArrowField};
use polars_arrow::ffi::{ArrowArrayStream, export_iterator};
use polars_readstat_rs::{
    PorReadOptions, ReadStatFormat, ScanOptions, read_por, readstat_batch_iter_with_offset,
    readstat_schema, schema_from_por_metadata,
};

/// A file format: one the crate streams in batches, or SPSS portable (.por),
/// which it reads whole.
#[derive(Clone, Copy)]
pub enum Format {
    Batched(ReadStatFormat),
    Por,
}

pub struct ReadArgs {
    pub path: String,
    pub format: Format,
    pub columns: Option<Vec<String>>,
    pub skip: usize,
    pub n_max: Option<usize>,
    pub threads: Option<usize>,
    pub value_labels: bool,
    pub empty_string_as_null: bool,
}

pub fn parse_format(format: &str) -> savvy::Result<Format> {
    match format {
        "sas" => Ok(Format::Batched(ReadStatFormat::Sas)),
        "xpt" => Ok(Format::Batched(ReadStatFormat::SasXpt)),
        "stata" => Ok(Format::Batched(ReadStatFormat::Stata)),
        "spss" => Ok(Format::Batched(ReadStatFormat::Spss)),
        "por" => Ok(Format::Por),
        other => Err(savvy::Error::new(format!("unknown format: {other:?}"))),
    }
}

/// Decoded batches of all the file's columns.
type Batches = Box<dyn Iterator<Item = PolarsResult<DataFrame>> + Send>;

fn polars_err(e: PolarsError) -> savvy::Error {
    savvy::Error::new(e.to_string())
}

fn panic_err(payload: Box<dyn Any + Send>) -> PolarsError {
    let msg = payload
        .downcast_ref::<&str>()
        .map(|s| s.to_string())
        .or_else(|| payload.downcast_ref::<String>().cloned())
        .unwrap_or_else(|| "unknown panic".to_string());
    PolarsError::ComputeError(format!("reader panicked: {msg}").into())
}

/// Parse an address produced by `nanoarrow_pointer_addr_chr()`.
fn parse_addr(s: &str) -> savvy::Result<usize> {
    let parsed = match s.strip_prefix("0x") {
        Some(hex) => usize::from_str_radix(hex, 16),
        None => s.parse::<usize>(),
    };
    match parsed {
        Ok(0) | Err(_) => Err(savvy::Error::new(format!("invalid stream address: {s:?}"))),
        Ok(addr) => Ok(addr),
    }
}

/// Keep only `columns` (in the requested order) from `base`.
fn project_schema(base: &Schema, columns: Option<&[String]>) -> PolarsResult<Schema> {
    let Some(columns) = columns else {
        return Ok(base.clone());
    };
    let mut out = Schema::with_capacity(columns.len());
    for name in columns {
        let dtype = base
            .get(name)
            .ok_or_else(|| PolarsError::ColumnNotFound(name.clone().into()))?;
        out.with_column(name.as_str().into(), dtype.clone());
    }
    Ok(out)
}

/// SAS, Stata and SPSS datetimes have no time zone. Declare them UTC, like
/// haven, so R shows the stored clock time instead of reading it as local
/// time. Relabelling a column with the same time unit doesn't copy its data.
fn with_utc_datetimes(mut schema: Schema) -> Schema {
    for dtype in schema.iter_values_mut() {
        if let DataType::Datetime(unit, None) = dtype {
            *dtype = DataType::Datetime(*unit, Some(TimeZone::UTC));
        }
    }
    schema
}

fn struct_field(schema: &Schema) -> ArrowField {
    let fields: Vec<ArrowField> = schema
        .to_arrow(CompatLevel::newest())
        .iter_values()
        .cloned()
        .collect();
    ArrowField::new("readstat".into(), ArrowDataType::Struct(fields), false)
}

/// Convert one batch to a struct array matching `schema`, casting any column
/// whose decoded type drifted from the declared one.
fn df_to_struct_array(
    df: &DataFrame,
    schema: &Schema,
    field: &ArrowField,
) -> PolarsResult<Box<dyn Array>> {
    let arrays = schema
        .iter()
        .map(|(name, dtype)| {
            let col = df.column(name.as_str())?;
            let col = match (col.dtype(), dtype) {
                (from, to) if from == to => col.clone(),
                // Naive -> UTC (see `with_utc_datetimes`): same values, new label.
                (DataType::Datetime(from, None), DataType::Datetime(to, tz @ Some(_)))
                    if from == to =>
                {
                    let ca = col.datetime()?;
                    ca.physical()
                        .clone()
                        .into_datetime(*to, tz.clone())
                        .into_column()
                }
                _ => col.cast(dtype)?,
            };
            Ok(col.rechunk_to_arrow(CompatLevel::newest()))
        })
        .collect::<PolarsResult<Vec<_>>>()?;
    let array = StructArray::try_new(field.dtype().clone(), df.height(), arrays, None)?;
    Ok(Box::new(array))
}

/// Batches of a file the crate streams, and the schema of its columns.
fn batched(args: &ReadArgs, format: ReadStatFormat) -> savvy::Result<(Batches, Schema)> {
    let opts = ScanOptions {
        threads: args.threads,
        value_labels_as_strings: Some(args.value_labels),
        missing_string_as_null: Some(args.empty_string_as_null),
        preserve_order: Some(true),
        ..ScanOptions::default()
    };

    let mut batches = readstat_batch_iter_with_offset(
        &args.path,
        Some(opts.clone()),
        Some(format),
        args.columns.clone(),
        args.skip,
        args.n_max,
        None,
    )
    .map_err(polars_err)?;

    // Take the output schema from the first decoded batch so the declared
    // stream type always matches the data; fall back to the file schema when
    // there are no rows.
    let first = batches.next().transpose().map_err(polars_err)?;
    let base: Schema = match &first {
        Some(df) => df.schema().as_ref().clone(),
        None => readstat_schema(&args.path, Some(opts), Some(format))
            .map_err(polars_err)?
            .as_ref()
            .clone(),
    };
    Ok((Box::new(first.map(Ok).into_iter().chain(batches)), base))
}

/// An SPSS portable file as one batch, and the schema of its columns. The
/// crate has no streaming reader for it, so it's read whole, up to the last
/// row wanted.
fn por(args: &ReadArgs) -> savvy::Result<(Batches, Schema)> {
    let opts = PorReadOptions {
        value_labels_as_strings: args.value_labels,
        missing_string_as_null: args.empty_string_as_null,
        max_rows: args.n_max.map(|n| args.skip.saturating_add(n)),
    };
    let (meta, df) = read_por(&args.path, opts).map_err(|e| savvy::Error::new(e.to_string()))?;
    let base = schema_from_por_metadata(&meta, opts);
    let offset = i64::try_from(args.skip).unwrap_or(i64::MAX);
    let df = df.slice(offset, usize::MAX);
    let batch = (df.height() > 0).then_some(Ok(df));
    Ok((Box::new(batch.into_iter()), base))
}

pub fn export_to(args: ReadArgs, stream_addr: &str) -> savvy::Result<()> {
    let addr = parse_addr(stream_addr)?;

    let (mut batches, base) = match args.format {
        Format::Batched(format) => batched(&args, format)?,
        Format::Por => por(&args)?,
    };
    let schema = project_schema(&base, args.columns.as_deref()).map_err(polars_err)?;
    let schema = with_utc_datetimes(schema);
    let field = struct_field(&schema);
    let iter_field = field.clone();

    let iter = std::iter::from_fn(move || {
        // The consumer (r-polars) calls this through a C callback, outside of
        // savvy's own panic guard, so a panic must not unwind past here.
        let step = catch_unwind(AssertUnwindSafe(|| {
            let next = batches.next()?;
            Some(next.and_then(|df| df_to_struct_array(&df, &schema, &iter_field)))
        }));
        step.unwrap_or_else(|p| Some(Err(panic_err(p))))
    });

    let stream = export_iterator(Box::new(iter), field);

    // SAFETY: `addr` points to a live, empty ArrowArrayStream allocated by
    // nanoarrow on the R side. Writing without dropping the old value is
    // correct because an empty stream owns nothing (its release is NULL).
    unsafe { std::ptr::write(addr as *mut ArrowArrayStream, stream) };
    Ok(())
}
