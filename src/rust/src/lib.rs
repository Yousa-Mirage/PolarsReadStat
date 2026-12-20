mod arrow;
mod error;
mod metadata;
mod options;
mod read;
mod warnings;

use std::sync::Arc;

use polars_readstat_rs::Diagnostics;
use savvy::{ListSexp, NotAvailableValue, OwnedStringSexp, savvy};

/// Read a SAS/Stata/SPSS file into an Arrow C stream allocated on the R side.
///
/// `stream_addr` is the address of an empty `ArrowArrayStream` (as returned by
/// `nanoarrow::nanoarrow_pointer_addr_chr()`); it is filled in place.
/// `options` is the named list of read options built by `read_impl()`.
/// Batches are decoded lazily as the consumer pulls them. The read records
/// its warnings in `warnings`, which R creates first so that it has them even
/// when this call fails.
/// @noRd
#[savvy]
fn readstat_to_arrow_stream(
    stream_addr: &str,
    path: &str,
    format: &str,
    options: ListSexp,
    warnings: &ReadWarnings,
) -> savvy::Result<()> {
    let format = options::parse_format(format)?;
    let options = options::ReadOptions::try_from(options)?;
    let diagnostics = warnings.diagnostics.clone();
    let (batches, schema) = read::read_batches(path, format, &options, diagnostics)?;
    arrow::export_stream(batches, schema, stream_addr)
}

/// The warnings of a read, recorded while its stream is decoded.
/// @noRd
#[savvy]
struct ReadWarnings {
    diagnostics: Arc<Diagnostics>,
}

#[savvy]
impl ReadWarnings {
    fn new() -> savvy::Result<Self> {
        Ok(Self {
            diagnostics: Arc::new(Diagnostics::new()),
        })
    }

    /// The warnings recorded so far, leaving none: a list of columns `id`,
    /// `count` and `locations`, a warning kind per element.
    fn take(&self) -> savvy::Result<savvy::Sexp> {
        warnings::reports_list(&self.diagnostics.take())
    }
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
