use crate::compress_df_if_enabled;
use crate::sas::polars_output::sas_batch_iter_with_reader;
use crate::source::LocalFileSource;
use crate::source::ReadSource;
use crate::spss::polars_output::spss_batch_iter_with_reader;
use crate::spss::por::{read_por_from_source, PorReadOptions};
use crate::stata::polars_output::stata_batch_iter_with_reader;
use crate::{ReadStatFormat, ScanOptions};
use polars::prelude::{DataFrame, PolarsError, PolarsResult};

type BatchIter = Box<dyn Iterator<Item = PolarsResult<DataFrame>> + Send>;
use std::path::Path;
use std::sync::Arc;

pub struct ReadstatBatchIter {
    inner: Box<dyn Iterator<Item = PolarsResult<DataFrame>> + Send>,
}

impl ReadstatBatchIter {
    fn new(inner: Box<dyn Iterator<Item = PolarsResult<DataFrame>> + Send>) -> Self {
        Self { inner }
    }
}

impl Iterator for ReadstatBatchIter {
    type Item = PolarsResult<DataFrame>;

    fn next(&mut self) -> Option<Self::Item> {
        self.inner.next()
    }
}

pub struct ReadstatBatchStream {
    iter: ReadstatBatchIter,
}

impl ReadstatBatchStream {
    pub fn new(
        path: impl AsRef<Path>,
        opts: Option<ScanOptions>,
        format: Option<ReadStatFormat>,
        columns: Option<Vec<String>>,
        n_rows: Option<usize>,
        batch_size: Option<usize>,
    ) -> PolarsResult<Self> {
        let iter = readstat_batch_iter(path, opts, format, columns, n_rows, batch_size)?;
        Ok(Self { iter })
    }

    pub fn next_batch(&mut self) -> PolarsResult<Option<DataFrame>> {
        match self.iter.next() {
            Some(result) => result.map(Some),
            None => Ok(None),
        }
    }
}

/// Format-agnostic batch iterator for streaming readstat files.
pub fn readstat_batch_iter(
    path: impl AsRef<Path>,
    opts: Option<ScanOptions>,
    format: Option<ReadStatFormat>,
    columns: Option<Vec<String>>,
    n_rows: Option<usize>,
    batch_size: Option<usize>,
) -> PolarsResult<ReadstatBatchIter> {
    readstat_batch_iter_with_offset(path, opts, format, columns, 0, n_rows, batch_size)
}

/// Same as [`readstat_batch_iter`] but starts at row `offset`. `n_rows` is the
/// number of rows to return *after* the offset (not an absolute end row).
pub fn readstat_batch_iter_with_offset(
    path: impl AsRef<Path>,
    opts: Option<ScanOptions>,
    format: Option<ReadStatFormat>,
    columns: Option<Vec<String>>,
    offset: usize,
    n_rows: Option<usize>,
    batch_size: Option<usize>,
) -> PolarsResult<ReadstatBatchIter> {
    let path = path.as_ref();
    let opts = opts.unwrap_or_default();
    let format = format
        .or_else(|| super::detect_format(path))
        .ok_or_else(|| PolarsError::ComputeError("unknown file extension".into()))?;

    let row_index_name = opts.row_index_name.clone();
    let mut columns = columns;
    if let Some(ref name) = row_index_name {
        if let Some(cols) = columns.as_mut() {
            cols.retain(|c| c != name);
        }
    }
    let columns = columns.filter(|cols| !cols.is_empty());

    let chunk_size = batch_size.or(opts.chunk_size);
    let missing_string_as_null = opts.missing_string_as_null.unwrap_or(true);
    let value_labels_as_strings = opts.value_labels_as_strings.unwrap_or(true);
    let preserve_order = opts.preserve_order.unwrap_or(false);
    let iter: BatchIter = match format {
        ReadStatFormat::Sas => {
            let mut reader = crate::sas::reader::Sas7bdatReader::open(path)
                .map_err(|e| PolarsError::ComputeError(e.to_string().into()))?;
            if let Some(diagnostics) = &opts.diagnostics {
                reader.set_diagnostics(diagnostics.clone());
            }
            let col_indices = columns
                .as_ref()
                .map(|cols| resolve_sas_column_indices(&reader, cols))
                .transpose()?;
            let iter = sas_batch_iter_with_reader(
                &reader,
                reader.source(),
                opts.threads,
                missing_string_as_null,
                chunk_size,
                col_indices,
                offset,
                n_rows,
                preserve_order,
                row_index_name.clone(),
                opts.informative_nulls.clone(),
            )?;
            sas_value_labels(Box::new(iter), &reader, &opts, value_labels_as_strings)
        }
        ReadStatFormat::SasXpt => crate::sas::xpt::xpt_batch_iter(
            std::sync::Arc::new(crate::source::LocalFileSource::new(path)),
            opts.threads,
            missing_string_as_null,
            chunk_size,
            preserve_order,
            row_index_name.clone(),
            columns,
            offset,
            n_rows,
            opts.diagnostics.clone(),
        )?,
        ReadStatFormat::Stata => {
            let mut reader =
                crate::stata::reader::StataReader::open_with_encoding(path, opts.stata_encoding)
                    .map_err(|e| PolarsError::ComputeError(e.to_string().into()))?;
            if let Some(diagnostics) = &opts.diagnostics {
                reader.set_diagnostics(diagnostics.clone());
            }
            let iter = stata_batch_iter_with_reader(
                &reader,
                reader.source(),
                opts.threads,
                missing_string_as_null,
                value_labels_as_strings,
                chunk_size,
                preserve_order,
                row_index_name.clone(),
                columns,
                offset,
                n_rows,
                opts.informative_nulls.clone(),
            )?;
            Box::new(iter)
        }
        ReadStatFormat::Spss => {
            let mut reader = crate::spss::reader::SpssReader::open(path)
                .map_err(|e| PolarsError::ComputeError(e.to_string().into()))?;
            if let Some(diagnostics) = &opts.diagnostics {
                reader.set_diagnostics(diagnostics.clone());
            }
            if opts.keep_user_missing {
                reader.keep_user_missing();
            }
            let iter = spss_batch_iter_with_reader(
                &reader,
                reader.source(),
                opts.threads,
                missing_string_as_null,
                value_labels_as_strings,
                chunk_size,
                preserve_order,
                row_index_name.clone(),
                columns,
                offset,
                n_rows,
                opts.informative_nulls.clone(),
            )?;
            Box::new(iter)
        }
        ReadStatFormat::Por => por_batch_iter(
            &LocalFileSource::new(path),
            missing_string_as_null,
            opts.keep_user_missing,
            value_labels_as_strings,
            columns.as_deref(),
            offset,
            n_rows,
            row_index_name.as_deref(),
        )?,
    };

    if opts.compress_opts.enabled {
        let compress_opts = opts.compress_opts;
        let mapped = iter.map(move |batch| {
            let df = batch?;
            compress_df_if_enabled(&df, &compress_opts)
                .map_err(|e| PolarsError::ComputeError(e.into()))
        });
        Ok(ReadstatBatchIter::new(Box::new(mapped)))
    } else {
        Ok(ReadstatBatchIter::new(iter))
    }
}

/// Same as [`readstat_batch_iter`] but backed by any [`ReadSource`] instead
/// of a local path — e.g. an in-memory buffer. Since there's no path to
/// sniff an extension from, `format` is required (unlike the path-based
/// version, where it's an optional override).
pub fn readstat_batch_iter_from_source(
    source: Arc<dyn ReadSource>,
    format: ReadStatFormat,
    opts: Option<ScanOptions>,
    columns: Option<Vec<String>>,
    n_rows: Option<usize>,
    batch_size: Option<usize>,
) -> PolarsResult<ReadstatBatchIter> {
    readstat_batch_iter_from_source_with_offset(
        source, format, opts, columns, 0, n_rows, batch_size,
    )
}

/// Same as [`readstat_batch_iter_from_source`] but starts at row `offset`.
pub fn readstat_batch_iter_from_source_with_offset(
    source: Arc<dyn ReadSource>,
    format: ReadStatFormat,
    opts: Option<ScanOptions>,
    columns: Option<Vec<String>>,
    offset: usize,
    n_rows: Option<usize>,
    batch_size: Option<usize>,
) -> PolarsResult<ReadstatBatchIter> {
    let opts = opts.unwrap_or_default();

    let row_index_name = opts.row_index_name.clone();
    let mut columns = columns;
    if let Some(ref name) = row_index_name {
        if let Some(cols) = columns.as_mut() {
            cols.retain(|c| c != name);
        }
    }
    let columns = columns.filter(|cols| !cols.is_empty());

    let chunk_size = batch_size.or(opts.chunk_size);
    let missing_string_as_null = opts.missing_string_as_null.unwrap_or(true);
    let value_labels_as_strings = opts.value_labels_as_strings.unwrap_or(true);
    let preserve_order = opts.preserve_order.unwrap_or(false);
    let iter: BatchIter = match format {
        ReadStatFormat::Sas => {
            let mut reader = crate::sas::reader::Sas7bdatReader::open_source(source)
                .map_err(|e| PolarsError::ComputeError(e.to_string().into()))?;
            if let Some(diagnostics) = &opts.diagnostics {
                reader.set_diagnostics(diagnostics.clone());
            }
            let col_indices = columns
                .as_ref()
                .map(|cols| resolve_sas_column_indices(&reader, cols))
                .transpose()?;
            let iter = sas_batch_iter_with_reader(
                &reader,
                reader.source(),
                opts.threads,
                missing_string_as_null,
                chunk_size,
                col_indices,
                offset,
                n_rows,
                preserve_order,
                row_index_name.clone(),
                opts.informative_nulls.clone(),
            )?;
            sas_value_labels(Box::new(iter), &reader, &opts, value_labels_as_strings)
        }
        ReadStatFormat::SasXpt => crate::sas::xpt::xpt_batch_iter(
            source,
            opts.threads,
            missing_string_as_null,
            chunk_size,
            preserve_order,
            row_index_name.clone(),
            columns,
            offset,
            n_rows,
            opts.diagnostics.clone(),
        )?,
        ReadStatFormat::Stata => {
            let mut reader = crate::stata::reader::StataReader::open_source_with_encoding(
                source,
                opts.stata_encoding,
            )
            .map_err(|e| PolarsError::ComputeError(e.to_string().into()))?;
            if let Some(diagnostics) = &opts.diagnostics {
                reader.set_diagnostics(diagnostics.clone());
            }
            let iter = stata_batch_iter_with_reader(
                &reader,
                reader.source(),
                opts.threads,
                missing_string_as_null,
                value_labels_as_strings,
                chunk_size,
                preserve_order,
                row_index_name.clone(),
                columns,
                offset,
                n_rows,
                opts.informative_nulls.clone(),
            )?;
            Box::new(iter)
        }
        ReadStatFormat::Spss => {
            let mut reader = crate::spss::reader::SpssReader::open_source(source)
                .map_err(|e| PolarsError::ComputeError(e.to_string().into()))?;
            if let Some(diagnostics) = &opts.diagnostics {
                reader.set_diagnostics(diagnostics.clone());
            }
            if opts.keep_user_missing {
                reader.keep_user_missing();
            }
            let iter = spss_batch_iter_with_reader(
                &reader,
                reader.source(),
                opts.threads,
                missing_string_as_null,
                value_labels_as_strings,
                chunk_size,
                preserve_order,
                row_index_name.clone(),
                columns,
                offset,
                n_rows,
                opts.informative_nulls.clone(),
            )?;
            Box::new(iter)
        }
        ReadStatFormat::Por => por_batch_iter(
            source.as_ref(),
            missing_string_as_null,
            opts.keep_user_missing,
            value_labels_as_strings,
            columns.as_deref(),
            offset,
            n_rows,
            row_index_name.as_deref(),
        )?,
    };

    if opts.compress_opts.enabled {
        let compress_opts = opts.compress_opts;
        let mapped = iter.map(move |batch| {
            let df = batch?;
            compress_df_if_enabled(&df, &compress_opts)
                .map_err(|e| PolarsError::ComputeError(e.into()))
        });
        Ok(ReadstatBatchIter::new(Box::new(mapped)))
    } else {
        Ok(ReadstatBatchIter::new(iter))
    }
}

/// A portable file has no chunked reader: it's read whole, up to the last row
/// wanted, and returned as one batch (none if no rows are left).
fn por_batch_iter(
    source: &dyn ReadSource,
    missing_string_as_null: bool,
    keep_user_missing: bool,
    value_labels_as_strings: bool,
    columns: Option<&[String]>,
    offset: usize,
    n_rows: Option<usize>,
    row_index_name: Option<&str>,
) -> PolarsResult<BatchIter> {
    let opts = PorReadOptions {
        value_labels_as_strings,
        missing_string_as_null,
        keep_user_missing,
        max_rows: n_rows.map(|n| offset.saturating_add(n)),
    };
    let (meta, df) = read_por_from_source(source, opts)
        .map_err(|e| PolarsError::ComputeError(e.to_string().into()))?;
    let names = meta.variables.iter().map(|v| v.name.as_str());
    crate::check_row_index_collision(row_index_name, names.clone())?;
    crate::resolve_column_indices(names, columns)?;

    let mut df = df.slice(i64::try_from(offset).unwrap_or(i64::MAX), usize::MAX);
    if let Some(columns) = columns {
        df = df.select(columns.iter().map(String::as_str))?;
    }
    if let Some(name) = row_index_name {
        df = crate::append_row_index(df, name, offset)?;
    }
    Ok(Box::new((df.height() > 0).then_some(Ok(df)).into_iter()))
}

/// `iter` with the value labels of `opts.sas_catalog` applied, if any.
fn sas_value_labels(
    iter: BatchIter,
    reader: &crate::sas::reader::Sas7bdatReader,
    opts: &ScanOptions,
    value_labels_as_strings: bool,
) -> BatchIter {
    let Some(catalog) = opts
        .sas_catalog
        .as_ref()
        .filter(|_| value_labels_as_strings)
    else {
        return iter;
    };
    let labels = crate::sas::value_labels::SasValueLabels::new(&reader.metadata().columns, catalog);
    if labels.is_empty() {
        return iter;
    }
    Box::new(iter.map(move |batch| labels.apply(batch?)))
}

fn resolve_sas_column_indices(
    reader: &crate::sas::reader::Sas7bdatReader,
    columns: &[String],
) -> PolarsResult<Vec<usize>> {
    let meta = reader.metadata();
    let mut indices = Vec::with_capacity(columns.len());
    for name in columns {
        let idx = meta
            .columns
            .iter()
            .position(|c| c.name == *name)
            .ok_or_else(|| PolarsError::ColumnNotFound(name.clone().into()))?;
        indices.push(idx);
    }
    Ok(indices)
}

#[cfg(test)]
mod diagnostics_tests {
    use super::readstat_batch_iter;
    use crate::{Diagnostics, ScanOptions, WarningKind, WarningReport};
    use std::path::Path;
    use std::sync::Arc;

    /// A Stata 118 file holding Latin-1 text: all 151 values of its one
    /// column have a byte that isn't valid UTF-8. In the R package's fixtures
    /// (gitignored): None when they haven't been downloaded.
    fn latin1_in_utf8_fixture() -> Option<std::path::PathBuf> {
        let path = Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../../../../tests/testthat/fixtures/stata/stata1_encoding_118.dta");
        path.exists().then_some(path)
    }

    #[test]
    fn invalid_text_is_counted_once_per_value_however_the_read_is_split() {
        let Some(path) = latin1_in_utf8_fixture() else {
            eprintln!("skipping: the fixtures haven't been downloaded");
            return;
        };
        for (threads, chunk_size) in [(1, None), (1, Some(7)), (4, Some(7)), (4, Some(50))] {
            let diagnostics = Arc::new(Diagnostics::new());
            let opts = ScanOptions {
                threads: Some(threads),
                chunk_size,
                diagnostics: Some(Arc::clone(&diagnostics)),
                ..ScanOptions::default()
            };
            let batches = readstat_batch_iter(&path, Some(opts), None, None, None, None).unwrap();
            let rows: usize = batches.map(|batch| batch.unwrap().height()).sum();
            assert_eq!(rows, 151);
            assert_eq!(
                diagnostics.take(),
                vec![WarningReport {
                    kind: WarningKind::InvalidText {
                        column: 0,
                        name: "kreis1849".to_string(),
                        encoding: "UTF-8",
                    },
                    count: 151,
                    locations: Vec::new(),
                }],
                "{threads} threads, chunks of {chunk_size:?}"
            );
        }
    }
}
