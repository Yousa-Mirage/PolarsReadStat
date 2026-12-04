//! File metadata: file-level fields as an R list, plus per-variable tables
//! exported like the data.

use polars::prelude::{Column, DataFrame, PolarsResult};
use std::sync::Arc;

use polars_readstat_rs::{ReadStatFormat, ReadStatMetadata, ScanOptions, readstat_metadata};
use savvy::{NotAvailableValue, OwnedListSexp, OwnedRealSexp, OwnedStringSexp};

use crate::error::ResultExt;
use crate::options;

pub struct Metadata {
    pub file: ReadStatMetadata,
    /// One row per variable.
    pub variables: DataFrame,
    /// One row per value label: variable, value (as text) and label.
    pub value_labels: DataFrame,
}

/// `catalog_file` and `encoding` as the read options of the same names.
pub fn read_metadata(
    path: &str,
    format: ReadStatFormat,
    catalog_file: Option<&str>,
    encoding: Option<&str>,
) -> savvy::Result<Metadata> {
    let opts = ScanOptions {
        sas_catalog: options::read_catalog(catalog_file)?.map(Arc::new),
        stata_encoding: options::encoding(encoding)?,
        ..ScanOptions::default()
    };
    let file = readstat_metadata(path, Some(format), &opts).r_err()?;
    let variables = variables_table(&file.variables).r_err()?;
    let value_labels = value_labels_table(&file.variables).r_err()?;
    Ok(Metadata {
        file,
        variables,
        value_labels,
    })
}

/// The file-level fields as a named R list; unknown values are NA.
pub fn file_fields(meta: &ReadStatMetadata) -> savvy::Result<savvy::Sexp> {
    let string = |s: &Option<String>| match s {
        Some(s) => OwnedStringSexp::try_from_scalar(s),
        None => OwnedStringSexp::try_from_scalar(<&str>::na()),
    };
    // R has no 64-bit integer, so a count is a double, exact up to 2^53.
    let n_rows = meta.row_count.map_or(f64::na(), |n| n as f64);

    let mut out = OwnedListSexp::new(3, true)?;
    out.set_name_and_value(0, "n_rows", OwnedRealSexp::try_from_scalar(n_rows)?)?;
    out.set_name_and_value(1, "label", string(&meta.file_label)?)?;
    out.set_name_and_value(2, "encoding", string(&meta.encoding)?)?;
    Ok(out.into())
}

/// The crate's metadata table without its value-label columns (see
/// `value_labels_table`) and the SPSS-internal format codes.
fn variables_table(df: &DataFrame) -> PolarsResult<DataFrame> {
    let mut out = df.select([
        "name",
        "label",
        "format",
        "missing_discrete",
        "missing_range_lo",
        "missing_range_hi",
        "measure",
        "display_width",
        "alignment",
    ])?;
    out.rename("missing_discrete", "missing_values".into())?;
    out.rename("missing_range_lo", "missing_range_low".into())?;
    out.rename("missing_range_hi", "missing_range_high".into())?;
    Ok(out)
}

/// The value labels of each variable, one row per (variable, value).
fn value_labels_table(df: &DataFrame) -> PolarsResult<DataFrame> {
    let names = df.column("name")?.str()?;
    let values = df.column("value_label_codes")?.list()?;
    let labels = df.column("value_label_labels")?.list()?;

    let mut out_names: Vec<&str> = Vec::new();
    let mut out_values: Vec<Option<String>> = Vec::new();
    let mut out_labels: Vec<Option<String>> = Vec::new();
    for (i, name) in names.iter().enumerate() {
        let (Some(name), Some(values), Some(labels)) =
            (name, values.get_as_series(i), labels.get_as_series(i))
        else {
            continue;
        };
        for (value, label) in values.str()?.iter().zip(labels.str()?.iter()) {
            out_names.push(name);
            out_values.push(value.map(str::to_string));
            out_labels.push(label.map(str::to_string));
        }
    }
    DataFrame::new_infer_height(vec![
        Column::new("variable".into(), out_names),
        Column::new("value".into(), out_values),
        Column::new("label".into(), out_labels),
    ])
}
