//! The warnings of a read as an R value, for `read_impl()` to raise once the
//! data is read: the stream decodes most batches after
//! `readstat_to_arrow_stream()` has returned, inside r-polars and on worker
//! threads, where R can't be called.

use polars_readstat_rs::WarningReport;
use savvy::{OwnedListSexp, OwnedRealSexp, OwnedStringSexp, Sexp};

/// `reports` as an unnamed list with a named list per report: `id` (the
/// kind, e.g. `"corrupt_row_length"`), `count`, `locations` (its first
/// places) and `details` (a named character vector of the kind's fields,
/// e.g. the column of `"invalid_text"`). Counts and places are doubles: R
/// has no 64-bit integer.
pub fn reports_list(reports: &[WarningReport]) -> savvy::Result<Sexp> {
    let mut out = OwnedListSexp::new(reports.len(), false)?;
    for (i, report) in reports.iter().enumerate() {
        out.set_value(i, report_list(report)?)?;
    }
    Ok(out.into())
}

fn report_list(report: &WarningReport) -> savvy::Result<OwnedListSexp> {
    let locations: Vec<f64> = report.locations.iter().map(|&l| l as f64).collect();
    let fields = report.kind.details();
    let mut details = OwnedStringSexp::new(fields.len())?;
    let mut names = Vec::with_capacity(fields.len());
    for (i, (name, value)) in fields.iter().enumerate() {
        details.set_elt(i, value)?;
        names.push(*name);
    }
    details.set_names(names)?;

    let mut out = OwnedListSexp::new(4, true)?;
    out.set_name_and_value(0, "id", OwnedStringSexp::try_from_scalar(report.kind.id())?)?;
    out.set_name_and_value(
        1,
        "count",
        OwnedRealSexp::try_from_scalar(report.count as f64)?,
    )?;
    out.set_name_and_value(2, "locations", OwnedRealSexp::try_from_slice(locations)?)?;
    out.set_name_and_value(3, "details", details)?;
    Ok(out)
}
