mod arrow;
mod error;
mod options;
mod read;

use savvy::{ListSexp, savvy};

/// Read a SAS/Stata/SPSS file into an Arrow C stream allocated on the R side.
///
/// `stream_addr` is the address of an empty `ArrowArrayStream` (as returned by
/// `nanoarrow::nanoarrow_pointer_addr_chr()`); it is filled in place.
/// `options` is the named list of read options built by `read_impl()`.
/// Batches are decoded lazily as the consumer pulls them.
/// @noRd
#[savvy]
fn readstat_to_arrow_stream(
    stream_addr: &str,
    path: &str,
    format: &str,
    options: ListSexp,
) -> savvy::Result<()> {
    let format = options::parse_format(format)?;
    let options = options::ReadOptions::try_from(options)?;
    let (batches, schema) = read::read_batches(path, format, &options)?;
    arrow::export_stream(batches, schema, stream_addr)
}
