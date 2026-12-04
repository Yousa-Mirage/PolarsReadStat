//! Decoding a file into batches with the schema they're exported with.

use polars::prelude::{DataFrame, DataType, PolarsError, PolarsResult, Schema, TimeZone};
use polars_readstat_rs::{ReadStatFormat, readstat_batch_iter_with_offset, readstat_schema};

use crate::error::ResultExt;
use crate::options::ReadOptions;

/// Decoded batches of the selected columns.
pub type Batches = Box<dyn Iterator<Item = PolarsResult<DataFrame>> + Send>;

/// The batches of `path` and the schema of the selected columns, in the
/// requested order.
pub fn read_batches(
    path: &str,
    format: ReadStatFormat,
    opts: &ReadOptions,
) -> savvy::Result<(Batches, Schema)> {
    let scan = opts.scan_options()?;
    let mut batches = readstat_batch_iter_with_offset(
        path,
        Some(scan.clone()),
        Some(format),
        opts.columns.clone(),
        opts.skip,
        opts.n_max,
        None,
    )
    .r_err()?;

    // Take the output schema from the first decoded batch so the declared
    // stream type always matches the data; fall back to the file schema when
    // there are no rows.
    let first = batches.next().transpose().r_err()?;
    let base: Schema = match &first {
        Some(df) => df.schema().as_ref().clone(),
        None => readstat_schema(path, Some(scan), Some(format))
            .r_err()?
            .as_ref()
            .clone(),
    };
    let schema = project_schema(&base, opts.columns.as_deref()).r_err()?;
    let batches = Box::new(first.map(Ok).into_iter().chain(batches));
    Ok((batches, with_utc_datetimes(schema)))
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
/// time. Relabelling a column with the same time unit doesn't copy its data
/// (see `arrow::df_to_struct_array`).
fn with_utc_datetimes(mut schema: Schema) -> Schema {
    for dtype in schema.iter_values_mut() {
        if let DataType::Datetime(unit, None) = dtype {
            *dtype = DataType::Datetime(*unit, Some(TimeZone::UTC));
        }
    }
    schema
}
