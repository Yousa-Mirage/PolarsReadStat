//! Export of decoded batches as an Arrow C stream.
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
};
use polars_arrow::array::{Array, StructArray};
use polars_arrow::datatypes::{ArrowDataType, Field as ArrowField};
use polars_arrow::ffi::{ArrowArrayStream, export_iterator};

use crate::read::Batches;

/// Write a stream of `batches`, typed by `schema`, into the empty
/// `ArrowArrayStream` at `stream_addr`. Batches are converted lazily, as the
/// consumer pulls them.
pub fn export_stream(mut batches: Batches, schema: Schema, stream_addr: &str) -> savvy::Result<()> {
    let addr = parse_addr(stream_addr)?;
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

fn panic_err(payload: Box<dyn Any + Send>) -> PolarsError {
    let msg = payload
        .downcast_ref::<&str>()
        .map(|s| s.to_string())
        .or_else(|| payload.downcast_ref::<String>().cloned())
        .unwrap_or_else(|| "unknown panic".to_string());
    PolarsError::ComputeError(format!("reader panicked: {msg}").into())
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
                // Naive -> UTC (see `read::with_utc_datetimes`): same values,
                // new label.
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
