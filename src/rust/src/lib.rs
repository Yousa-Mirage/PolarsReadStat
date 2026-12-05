mod arrow;
mod error;
mod metadata;
mod options;
mod read;

use savvy::{ListSexp, NotAvailableValue, OwnedStringSexp, savvy};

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

/// Read a file's metadata without decoding its data.
///
/// `catalog_file` is a SAS format catalog with the value labels, or `NULL`;
/// `encoding` the text encoding of a Stata file, or `NULL`. Returns a named
/// list: the file-level fields, the variables table as a list of columns, and
/// the value labels and SPSS missing values as named lists keyed by variable.
/// @noRd
#[savvy]
fn readstat_metadata(
    path: &str,
    format: &str,
    catalog_file: Option<&str>,
    encoding: Option<&str>,
) -> savvy::Result<savvy::Sexp> {
    let format = options::parse_format(format)?;
    let meta = metadata::read_metadata(path, format, catalog_file, encoding)?;
    metadata::metadata_list(&meta)
}

/// The canonical name of the encoding `label` names (e.g. `"windows-1252"`
/// for `"latin1"`), or `NA` if it names none text can be read in.
/// @noRd
#[savvy]
fn readstat_encoding_name(label: &str) -> savvy::Result<savvy::Sexp> {
    let name = options::encoding_for_label(label).map_or(<&str>::na(), |e| e.name());
    OwnedStringSexp::try_from_scalar(name)?.into()
}
