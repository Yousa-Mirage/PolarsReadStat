//! The warnings of a read as an R value, for `read_impl()` to raise once the
//! data is read: the stream decodes most batches after
//! `readstat_to_arrow_stream()` has returned, inside r-polars and on worker
//! threads, where R can't be called.

use polars_readstat_rs::WarningReport;
use savvy::{OwnedListSexp, OwnedRealSexp, OwnedStringSexp, Sexp};

/// `reports` as a named list of columns, a report per element: `id` (the
/// kind, e.g. `"corrupt_row_length"`), `count`, and `locations` (a list of
/// the first places of each). Counts and places are doubles: R has no 64-bit
/// integer.
pub fn reports_list(reports: &[WarningReport]) -> savvy::Result<Sexp> {
    let ids: Vec<&str> = reports.iter().map(|r| r.kind.id()).collect();
    let counts: Vec<f64> = reports.iter().map(|r| r.count as f64).collect();
    let mut locations = OwnedListSexp::new(reports.len(), false)?;
    for (i, report) in reports.iter().enumerate() {
        let places: Vec<f64> = report.locations.iter().map(|&l| l as f64).collect();
        locations.set_value(i, OwnedRealSexp::try_from_slice(places)?)?;
    }

    let mut out = OwnedListSexp::new(3, true)?;
    out.set_name_and_value(0, "id", OwnedStringSexp::try_from_slice(ids)?)?;
    out.set_name_and_value(1, "count", OwnedRealSexp::try_from_slice(counts)?)?;
    out.set_name_and_value(2, "locations", locations)?;
    Ok(out.into())
}
