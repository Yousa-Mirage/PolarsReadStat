//! Decoding a file into batches with the schema they're exported with.

use polars::prelude::{DataFrame, DataType, PolarsError, PolarsResult, Schema, TimeZone};
use std::sync::Arc;

use polars_readstat_rs::{
    Diagnostics, ReadStatFormat, ScanOptions, readstat_batch_iter_with_offset, readstat_schema,
};

use crate::error::ResultExt;
use crate::options::{MISSING_CODES_SUFFIX, MissingCodes, ReadOptions};

/// Decoded batches of the selected columns.
pub type Batches = Box<dyn Iterator<Item = PolarsResult<DataFrame>> + Send>;

/// The batches of `path` and the schema of the selected columns, in the
/// requested order. The read records its warnings in `diagnostics`.
pub fn read_batches(
    path: &str,
    format: ReadStatFormat,
    opts: &ReadOptions,
    diagnostics: Arc<Diagnostics>,
) -> savvy::Result<(Batches, Schema)> {
    let scan = ScanOptions {
        diagnostics: Some(diagnostics),
        ..opts.scan_options()?
    };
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
    if let Some(MissingCodes::Columns(names)) = &opts.missing_codes {
        check_missing_code_columns(&base, names)?;
    }
    let with_codes = opts.missing_codes.is_some();
    let schema = project_schema(&base, opts.columns.as_deref(), with_codes).r_err()?;
    let batches = Box::new(first.map(Ok).into_iter().chain(batches));
    Ok((batches, with_utc_datetimes(schema)))
}

/// The column holding the missing codes of column `name`.
fn missing_codes_column(name: &str) -> String {
    format!("{name}{MISSING_CODES_SUFFIX}")
}

/// Error unless each of `names` got a column of missing codes: the parser
/// leaves out columns that can't have special or user-defined missing values.
fn check_missing_code_columns(base: &Schema, names: &[String]) -> savvy::Result<()> {
    for name in names {
        if base.get(name).is_none() {
            return Err(savvy::Error::new(format!(
                "`missing_codes` names column {name:?}, which doesn't exist"
            )));
        }
        if base.get(&missing_codes_column(name)).is_none() {
            return Err(savvy::Error::new(format!(
                "`missing_codes` names column {name:?}, which can't have special or \
                 user-defined missing values: only numeric Stata and SAS columns and SPSS \
                 columns with user-defined missing values can"
            )));
        }
    }
    Ok(())
}

/// Keep only `columns` (in the requested order) from `base`, each followed by
/// its column of missing codes if `with_codes` and it has one.
fn project_schema(
    base: &Schema,
    columns: Option<&[String]>,
    with_codes: bool,
) -> PolarsResult<Schema> {
    let Some(columns) = columns else {
        return Ok(base.clone());
    };
    let mut out = Schema::with_capacity(columns.len());
    for name in columns {
        let dtype = base
            .get(name)
            .ok_or_else(|| PolarsError::ColumnNotFound(name.clone().into()))?;
        out.with_column(name.as_str().into(), dtype.clone());
        let codes = missing_codes_column(name);
        if with_codes
            && !columns.contains(&codes)
            && let Some(dtype) = base.get(&codes)
        {
            out.with_column(codes.into(), dtype.clone());
        }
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
