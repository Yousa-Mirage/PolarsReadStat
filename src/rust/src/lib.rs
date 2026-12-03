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
    path: &str,
    skip: f64,
    value_labels: bool,
    empty_string_as_null: bool,
    stream_addr: &str,
    format: Option<&str>,
    columns: Option<StringSexp>,
    n_max: Option<f64>,
    threads: Option<i32>,
) -> savvy::Result<()> {
    let opts = stream::ReadArgs {
        path: path.to_string(),
        format: format.map(stream::parse_format).transpose()?,
        columns: columns.map(|c| c.iter().map(String::from).collect()),
        skip: stream::to_count(skip, "skip")?,
        n_max: n_max.map(|n| stream::to_count(n, "n_max")).transpose()?,
        threads: threads
            .map(|t| stream::to_count(f64::from(t), "threads"))
            .transpose()?,
        value_labels,
        empty_string_as_null,
    };
    stream::export_to(opts, stream_addr)
}
