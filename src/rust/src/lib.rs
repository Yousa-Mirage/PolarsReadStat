mod arrow;
mod error;
mod metadata;
mod options;
mod read;

use savvy::{ListSexp, NotAvailableValue, OwnedStringSexp, savvy};

use crate::read::Batches;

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
/// `encoding` the text encoding of a Stata file, or `NULL`. Returns the file-level fields as a named list and fills the two empty
/// `ArrowArrayStream`s with the variables table and the value labels table.
/// @noRd
#[savvy]
fn readstat_metadata(
    path: &str,
    format: &str,
    variables_addr: &str,
    value_labels_addr: &str,
    catalog_file: Option<&str>,
    encoding: Option<&str>,
) -> savvy::Result<savvy::Sexp> {
    let format = options::parse_format(format)?;
    let meta = metadata::read_metadata(path, format, catalog_file, encoding)?;

    for (df, addr) in [
        (meta.variables, variables_addr),
        (meta.value_labels, value_labels_addr),
    ] {
        let schema = df.schema().as_ref().clone();
        let batches: Batches = Box::new(std::iter::once(Ok(df)));
        arrow::export_stream(batches, schema, addr)?;
    }
    metadata::file_fields(&meta.file)
}

/// The canonical name of the encoding `label` names (e.g. `"windows-1252"`
/// for `"latin1"`), or `NA` if it names none text can be read in.
/// @noRd
#[savvy]
fn readstat_encoding_name(label: &str) -> savvy::Result<savvy::Sexp> {
    let name = options::encoding_for_label(label).map_or(<&str>::na(), |e| e.name());
    OwnedStringSexp::try_from_scalar(name)?.into()
}
