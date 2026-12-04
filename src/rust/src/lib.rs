mod stream;

use savvy::{StringSexp, savvy};

/// Read a SAS/Stata/SPSS file into an Arrow C stream allocated on the R side.
///
/// `stream_addr` is the address of an empty `ArrowArrayStream` (as returned by
/// `nanoarrow::nanoarrow_pointer_addr_chr()`); it is filled in place.
/// Batches are decoded lazily as the consumer pulls them.
/// @noRd
#[allow(clippy::too_many_arguments)]
#[savvy]
fn readstat_to_arrow_stream(
    stream_addr: &str,
    path: &str,
    skip: f64,
    value_labels: bool,
    empty_string_as_null: bool,
    format: &str,
    columns: Option<StringSexp>,
    n_max: Option<f64>,
    threads: Option<f64>,
) -> savvy::Result<()> {
    // The R side has checked that the counts are non-negative whole numbers.
    let opts = stream::ReadArgs {
        path: path.to_string(),
        format: stream::parse_format(format)?,
        columns: columns.map(|c| c.iter().map(String::from).collect()),
        skip: skip as usize,
        n_max: n_max.map(|n| n as usize),
        threads: threads.map(|t| t as usize),
        value_labels,
        empty_string_as_null,
    };
    stream::export_to(opts, stream_addr)
}
