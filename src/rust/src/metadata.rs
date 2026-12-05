//! File metadata as R values: the file-level fields, the variables table as a
//! list of columns, and each variable's value labels and SPSS user-defined
//! missing values as R vectors typed like the variable, as haven keeps them in
//! its "labels", "na_values" and "na_range" attributes.

use polars::prelude::{DataFrame, PolarsResult};
use std::sync::Arc;

use polars_readstat_rs::{ReadStatFormat, ReadStatMetadata, ScanOptions, readstat_metadata};
use savvy::{
    NotAvailableValue, OwnedIntegerSexp, OwnedListSexp, OwnedRealSexp, OwnedStringSexp, Sexp,
};

use crate::error::ResultExt;
use crate::options;

/// `catalog_file` and `encoding` as the read options of the same names.
pub fn read_metadata(
    path: &str,
    format: ReadStatFormat,
    catalog_file: Option<&str>,
    encoding: Option<&str>,
) -> savvy::Result<ReadStatMetadata> {
    let opts = ScanOptions {
        sas_catalog: options::read_catalog(catalog_file)?.map(Arc::new),
        stata_encoding: options::encoding(encoding)?,
        ..ScanOptions::default()
    };
    readstat_metadata(path, Some(format), &opts).r_err()
}

/// The metadata as a named R list: `n_rows`, `label`, `encoding`,
/// `variables` (a list of equal-length columns), and `value_labels`,
/// `na_values` and `na_range` (named lists with an element per variable that
/// has them). Unknown values are NA.
pub fn metadata_list(meta: &ReadStatMetadata) -> savvy::Result<Sexp> {
    let df = &meta.variables;
    let names: Vec<&str> = strings(df, "name")
        .r_err()?
        .into_iter()
        .map(Option::unwrap_or_default)
        .collect();
    let is_string: Vec<bool> = df
        .column("is_string")
        .r_err()?
        .bool()
        .r_err()?
        .iter()
        .map(Option::unwrap_or_default)
        .collect();

    // R has no 64-bit integer, so a count is a double, exact up to 2^53.
    let n_rows = meta.row_count.map_or_else(r_na, |n| n as f64);

    let mut out = OwnedListSexp::new(7, true)?;
    out.set_name_and_value(0, "n_rows", OwnedRealSexp::try_from_scalar(n_rows)?)?;
    out.set_name_and_value(1, "label", optional_string(meta.file_label.as_deref())?)?;
    out.set_name_and_value(2, "encoding", optional_string(meta.encoding.as_deref())?)?;
    out.set_name_and_value(3, "variables", variables(df, &is_string)?)?;
    out.set_name_and_value(4, "value_labels", value_labels(df, &names, &is_string)?)?;
    out.set_name_and_value(5, "na_values", na_values(df, &names, &is_string)?)?;
    out.set_name_and_value(6, "na_range", na_range(df, &names)?)?;
    Ok(out.into())
}

/// The variables table as a named list of columns.
fn variables(df: &DataFrame, is_string: &[bool]) -> savvy::Result<Sexp> {
    let types = is_string
        .iter()
        .map(|&s| if s { "character" } else { "numeric" });
    let display_widths = df
        .column("display_width")
        .r_err()?
        .i32()
        .r_err()?
        .iter()
        .map(|width| width.unwrap_or(i32::na()));

    let mut out = OwnedListSexp::new(7, true)?;
    for (i, column) in ["name", "label", "format"].into_iter().enumerate() {
        out.set_name_and_value(i, column, string_vector(&strings(df, column).r_err()?)?)?;
    }
    out.set_name_and_value(
        3,
        "type",
        OwnedStringSexp::try_from_slice(types.collect::<Vec<_>>())?,
    )?;
    out.set_name_and_value(4, "measure", lower_case_strings(df, "measure")?)?;
    out.set_name_and_value(
        5,
        "display_width",
        OwnedIntegerSexp::try_from_slice(display_widths.collect::<Vec<_>>())?,
    )?;
    out.set_name_and_value(6, "alignment", lower_case_strings(df, "alignment")?)?;
    Ok(out.into())
}

/// Each labelled variable's value labels: its values named by their labels.
fn value_labels(df: &DataFrame, names: &[&str], is_string: &[bool]) -> savvy::Result<Sexp> {
    let codes = df.column("value_label_codes").r_err()?.list().r_err()?;
    let labels = df.column("value_label_labels").r_err()?.list().r_err()?;

    let mut entries = Vec::new();
    for (i, name) in names.iter().enumerate() {
        let (Some(codes), Some(labels)) = (codes.get_as_series(i), labels.get_as_series(i)) else {
            continue;
        };
        let codes: Vec<Option<&str>> = codes.str().r_err()?.iter().collect();
        let labels: Vec<&str> = labels
            .str()
            .r_err()?
            .iter()
            .map(Option::unwrap_or_default)
            .collect();
        entries.push((*name, typed_values(&codes, is_string[i], Some(&labels))?));
    }
    named_list(entries)
}

/// Each variable's discrete SPSS user-defined missing values.
fn na_values(df: &DataFrame, names: &[&str], is_string: &[bool]) -> savvy::Result<Sexp> {
    let values = df.column("missing_discrete").r_err()?.list().r_err()?;

    let mut entries = Vec::new();
    for (i, name) in names.iter().enumerate() {
        let Some(values) = values.get_as_series(i) else {
            continue;
        };
        let values: Vec<Option<&str>> = values.str().r_err()?.iter().collect();
        entries.push((*name, typed_values(&values, is_string[i], None)?));
    }
    named_list(entries)
}

/// Each variable's SPSS user-defined missing range, as `c(low, high)`; open
/// ends are infinite.
fn na_range(df: &DataFrame, names: &[&str]) -> savvy::Result<Sexp> {
    let lows = df.column("missing_range_lo").r_err()?.f64().r_err()?;
    let highs = df.column("missing_range_hi").r_err()?.f64().r_err()?;

    let mut entries = Vec::new();
    for ((name, low), high) in names.iter().zip(lows.iter()).zip(highs.iter()) {
        if low.is_none() && high.is_none() {
            continue;
        }
        let range = [low.unwrap_or_else(r_na), high.unwrap_or_else(r_na)];
        entries.push((*name, OwnedRealSexp::try_from_slice(range)?.into()));
    }
    named_list(entries)
}

/// Column `name` in lower case, as haven reports SPSS measures and
/// alignments; an unknown measure (SPSS's 0) is NA, as in haven.
fn lower_case_strings(df: &DataFrame, name: &str) -> savvy::Result<OwnedStringSexp> {
    let values: Vec<Option<String>> = strings(df, name)
        .r_err()?
        .into_iter()
        .map(|value| value.map(str::to_lowercase).filter(|v| v != "unknown"))
        .collect();
    let values: Vec<Option<&str>> = values.iter().map(Option::as_deref).collect();
    string_vector(&values)
}

/// The non-null text of column `name`.
fn strings<'a>(df: &'a DataFrame, name: &str) -> PolarsResult<Vec<Option<&'a str>>> {
    Ok(df.column(name)?.str()?.iter().collect())
}

/// `values` (codes as text) as an R vector typed like their variable:
/// character for a string variable, else double (see `numeric_code`); named
/// by `labels` if given.
fn typed_values(
    values: &[Option<&str>],
    is_string: bool,
    labels: Option<&[&str]>,
) -> savvy::Result<Sexp> {
    if is_string {
        let mut out = string_vector(values)?;
        if let Some(labels) = labels {
            out.set_names(labels)?;
        }
        Ok(out.into())
    } else {
        let numbers = values
            .iter()
            .map(|value| value.map_or(r_na(), numeric_code));
        let mut out = OwnedRealSexp::try_from_slice(numbers.collect::<Vec<_>>())?;
        if let Some(labels) = labels {
            out.set_names(labels)?;
        }
        Ok(out.into())
    }
}

// savvy 0.11's `try_from_iter()` reads past the end of an empty iterator, so
// the vectors are built from slices.
fn string_vector(values: &[Option<&str>]) -> savvy::Result<OwnedStringSexp> {
    let values: Vec<&str> = values.iter().map(|v| v.unwrap_or(<&str>::na())).collect();
    OwnedStringSexp::try_from_slice(values)
}

fn optional_string(value: Option<&str>) -> savvy::Result<OwnedStringSexp> {
    OwnedStringSexp::try_from_scalar(value.unwrap_or(<&str>::na()))
}

fn named_list(entries: Vec<(&str, Sexp)>) -> savvy::Result<Sexp> {
    let mut out = OwnedListSexp::new(entries.len(), true)?;
    for (i, (name, value)) in entries.into_iter().enumerate() {
        out.set_name_and_value(i, name, value)?;
    }
    Ok(out.into())
}

/// The bits of R's `NA_real_`: a NaN whose lower 32 bits are 1954.
const R_NA_BITS: u64 = 0x7FF0_0000_0000_07A2;

fn r_na() -> f64 {
    f64::from_bits(R_NA_BITS)
}

/// The number a value-label code or SPSS missing value of a numeric variable
/// stands for. Stata's and SAS's missing values are NA: `.` plain, the others
/// (`.a` to `.z`, `.A` to `.Z`, `._`) tagged as `haven::tagged_na()` tags them,
/// in lower case.
fn numeric_code(code: &str) -> f64 {
    match code.as_bytes() {
        [b'.'] => r_na(),
        [b'.', tag] if tag.is_ascii_alphabetic() || *tag == b'_' => {
            tagged_na(tag.to_ascii_lowercase())
        }
        _ => code.parse().unwrap_or_else(|_| r_na()),
    }
}

/// R's NA with `tag` in the lowest byte of its upper 32 bits, where
/// `haven::tagged_na()` puts it and `haven::na_tag()` reads it.
fn tagged_na(tag: u8) -> f64 {
    f64::from_bits(R_NA_BITS | (u64::from(tag) << 32))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn numbers_are_parsed() {
        assert_eq!(numeric_code("1").to_bits(), 1.0f64.to_bits());
        assert_eq!(numeric_code("-2.5").to_bits(), (-2.5f64).to_bits());
        assert_eq!(numeric_code(".5").to_bits(), 0.5f64.to_bits());
    }

    #[test]
    fn system_missing_is_plain_na() {
        assert_eq!(numeric_code(".").to_bits(), R_NA_BITS);
    }

    #[test]
    fn missing_values_are_tagged_like_haven() {
        // haven::tagged_na("a") is 0x7FF00061000007A2, for ".A" too.
        assert_eq!(numeric_code(".a").to_bits(), 0x7FF0_0061_0000_07A2);
        assert_eq!(numeric_code(".A").to_bits(), 0x7FF0_0061_0000_07A2);
        assert_eq!(numeric_code("._").to_bits(), 0x7FF0_005F_0000_07A2);
    }
}
