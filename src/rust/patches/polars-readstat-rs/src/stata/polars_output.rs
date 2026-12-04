use crate::source::ReadSource;
use crate::stata::data::{
    build_shared_decode, read_data_frame_range, read_data_frame_range_with_indicators,
    read_data_frame_streaming, SharedDecode,
};
use crate::stata::reader::StataReader;
use crate::stata::types::{Endian, Metadata, NumericType, VarType};
use polars::prelude::*;
use std::collections::HashSet;
use std::path::PathBuf;
use std::sync::Arc;

#[cfg(test)]
mod tests {
    use super::stata_batch_iter;
    use std::path::PathBuf;

    fn small_stata_path() -> PathBuf {
        let base = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("tests")
            .join("stata")
            .join("data");
        let candidates = [
            base.join("sample.dta"),
            base.join("missing_test.dta"),
            base.join("sample_pyreadstat.dta"),
        ];
        for path in candidates {
            if path.exists() {
                return path;
            }
        }
        base.join("sample.dta")
    }

    #[test]
    fn test_stata_batch_streaming() {
        let path = small_stata_path();
        if !path.exists() {
            return;
        }
        let mut iter = stata_batch_iter(
            path,
            None,
            true,
            true,
            Some(10),
            false,
            None,
            None,
            0,
            Some(25),
            None,
        )
        .expect("batch iter");
        let mut batches = 0usize;
        let mut rows = 0usize;
        while let Some(batch) = iter.next() {
            let df = batch.expect("batch");
            rows += df.height();
            batches += 1;
        }
        assert!(batches >= 1);
        assert!(rows <= 25);
    }
}

pub(crate) type StataBatchIter = Box<dyn Iterator<Item = PolarsResult<DataFrame>> + Send>;

struct SerialStataBatchIter {
    source: Arc<dyn ReadSource>,
    metadata: Arc<Metadata>,
    endian: Endian,
    version: u16,
    col_indices: Option<Vec<usize>>,
    formats: Arc<Vec<(String, ColumnConversion)>>,
    missing_null: bool,
    labels: bool,
    shared: SharedDecode,
    cur_offset: usize,
    remaining: usize,
    batch_size: usize,
    row_index_name: Option<String>,
    null_opts: Option<crate::InformativeNullOpts>,
    pairs: Vec<(String, String)>,
    indicator_set: HashSet<String>,
    suffix: String,
}

impl Iterator for SerialStataBatchIter {
    type Item = PolarsResult<DataFrame>;

    fn next(&mut self) -> Option<Self::Item> {
        if self.remaining == 0 {
            return None;
        }
        let take = self.batch_size.min(self.remaining);
        let row_start = self.cur_offset;
        let result = if let Some(ref null_opts) = self.null_opts {
            read_data_frame_range_with_indicators(
                self.source.as_ref(),
                &self.metadata,
                self.endian,
                self.version,
                self.col_indices.as_deref(),
                self.cur_offset,
                take,
                self.missing_null,
                self.labels,
                &self.shared,
                &self.indicator_set,
                null_opts.use_value_labels,
                &self.suffix,
            )
            .map_err(|e| PolarsError::ComputeError(e.to_string().into()))
            .and_then(|mut df| {
                apply_stata_conversions(&mut df, &self.formats)?;
                Ok(df)
            })
            .and_then(|df| crate::apply_informative_null_mode(df, &null_opts.mode, &self.pairs))
            .and_then(|df| {
                if let Some(ref name) = self.row_index_name {
                    crate::append_row_index(df, name.as_str(), row_start)
                } else {
                    Ok(df)
                }
            })
        } else {
            read_data_frame_range(
                self.source.as_ref(),
                &self.metadata,
                self.endian,
                self.version,
                self.col_indices.as_deref(),
                self.cur_offset,
                take,
                self.missing_null,
                self.labels,
                &self.shared,
            )
            .map_err(|e| PolarsError::ComputeError(e.to_string().into()))
            .and_then(|mut df| {
                apply_stata_conversions(&mut df, &self.formats)?;
                Ok(df)
            })
            .and_then(|df| {
                if let Some(ref name) = self.row_index_name {
                    crate::append_row_index(df, name.as_str(), row_start)
                } else {
                    Ok(df)
                }
            })
        };
        self.cur_offset += take;
        self.remaining -= take;
        Some(result)
    }
}

pub(crate) fn stata_batch_iter(
    path: PathBuf,
    threads: Option<usize>,
    missing_string_as_null: bool,
    value_labels_as_strings: bool,
    chunk_size: Option<usize>,
    preserve_order: bool,
    row_index_name: Option<String>,
    cols: Option<Vec<String>>,
    offset: usize,
    n_rows: Option<usize>,
    informative_nulls: Option<crate::InformativeNullOpts>,
) -> PolarsResult<StataBatchIter> {
    let reader =
        StataReader::open(&path).map_err(|e| PolarsError::ComputeError(e.to_string().into()))?;
    let source = reader.source();
    stata_batch_iter_with_reader(
        &reader,
        source,
        threads,
        missing_string_as_null,
        value_labels_as_strings,
        chunk_size,
        preserve_order,
        row_index_name,
        cols,
        offset,
        n_rows,
        informative_nulls,
    )
}

pub(crate) fn stata_batch_iter_with_reader(
    reader: &StataReader,
    source: Arc<dyn ReadSource>,
    threads: Option<usize>,
    missing_string_as_null: bool,
    value_labels_as_strings: bool,
    chunk_size: Option<usize>,
    preserve_order: bool,
    row_index_name: Option<String>,
    cols: Option<Vec<String>>,
    offset: usize,
    n_rows: Option<usize>,
    informative_nulls: Option<crate::InformativeNullOpts>,
) -> PolarsResult<StataBatchIter> {
    let max_rows = reader.metadata().row_count.saturating_sub(offset as u64) as usize;
    let total = n_rows.unwrap_or(max_rows).min(max_rows);
    let batch_size = chunk_size.map(|n| n.max(1)).unwrap_or_else(|| {
        let row_bytes = reader
            .metadata()
            .storage_widths
            .iter()
            .map(|w| *w as usize)
            .sum();
        crate::default_batch_rows(row_bytes)
    });

    if total == 0 {
        return Ok(Box::new(std::iter::empty()));
    }

    let selected = cols
        .as_ref()
        .map(|c| c.iter().cloned().collect::<HashSet<_>>());
    let col_indices = crate::resolve_column_indices(
        reader.metadata().variables.iter().map(|v| v.name.as_str()),
        cols.as_deref(),
    )?;
    crate::check_row_index_collision(
        row_index_name.as_deref(),
        reader.metadata().variables.iter().map(|v| v.name.as_str()),
    )?;
    let conversions = column_conversions(
        reader.metadata(),
        reader.header().version,
        selected.as_ref(),
    );

    let n_threads = threads.unwrap_or(crate::default_thread_count()).max(1);
    if informative_nulls.is_none() && n_threads > 1 && total >= 1000 {
        let total_chunks = (total + batch_size - 1) / batch_size;
        let metadata = Arc::new(reader.metadata().clone());
        let endian = reader.header().endian;
        let version = reader.header().version;
        let formats = Arc::new(conversions);
        let shared = build_shared_decode(
            source.as_ref(),
            &metadata,
            endian,
            version,
            value_labels_as_strings,
        )
        .map_err(|e| PolarsError::ComputeError(e.to_string().into()))?;

        // One job per batch: rows [start_row, start_row + batch_size).
        let job = move |chunk: usize| -> PolarsResult<Vec<DataFrame>> {
            let start_row = offset + chunk * batch_size;
            let rows = batch_size.min(offset + total - start_row);
            let mut batches = Vec::with_capacity(1);
            read_data_frame_streaming(
                source.as_ref(),
                &metadata,
                endian,
                version,
                col_indices.as_deref(),
                start_row,
                rows,
                missing_string_as_null,
                value_labels_as_strings,
                &shared,
                batch_size,
                &mut |df| {
                    batches.push(df);
                    true
                },
            )
            .map_err(|e| PolarsError::ComputeError(e.to_string().into()))?;
            let mut row_start = start_row;
            batches
                .into_iter()
                .map(|mut df| {
                    apply_stata_conversions(&mut df, &formats)
                        .map_err(|e| PolarsError::ComputeError(e.to_string().into()))?;
                    let height = df.height();
                    let df = match row_index_name.as_deref() {
                        Some(name) => crate::append_row_index(df, name, row_start)?,
                        None => df,
                    };
                    row_start += height;
                    Ok(df)
                })
                .collect()
        };

        return Ok(Box::new(crate::parallel::ParallelBatches::new(
            total_chunks,
            n_threads,
            preserve_order,
            Arc::new(job),
        )));
    }

    let _ = preserve_order;

    let metadata = Arc::new(reader.metadata().clone());
    let endian = reader.header().endian;
    let version = reader.header().version;
    let formats = Arc::new(conversions);
    let missing_null = missing_string_as_null;
    let labels = value_labels_as_strings;

    if let Some(null_opts) = informative_nulls {
        let var_names: Vec<String> = metadata.variables.iter().map(|v| v.name.clone()).collect();
        let var_name_refs: Vec<&str> = var_names.iter().map(|s| s.as_str()).collect();
        let eligible: Vec<&str> = metadata
            .variables
            .iter()
            .filter(|v| matches!(v.var_type, VarType::Numeric(_)))
            .map(|v| v.name.as_str())
            .collect();
        let pairs = crate::informative_null_pairs(&var_name_refs, &eligible, &null_opts);
        crate::check_informative_null_collisions(&var_name_refs, &pairs)?;
        if let Some(ref name) = row_index_name {
            if pairs.iter().any(|(m, i)| m == name || i == name) {
                return Err(PolarsError::ComputeError(
                    format!("row_index_name '{name}' collides with informative-null column").into(),
                ));
            }
        }
        let indicator_set: HashSet<String> = pairs.iter().map(|(m, _)| m.clone()).collect();
        let suffix = match &null_opts.mode {
            crate::InformativeNullMode::SeparateColumn { suffix } => suffix.clone(),
            _ => "_null".to_string(),
        };
        let load_value_labels = labels || null_opts.use_value_labels;
        let shared = build_shared_decode(
            source.as_ref(),
            &metadata,
            endian,
            version,
            load_value_labels,
        )
        .map_err(|e| PolarsError::ComputeError(e.to_string().into()))?;
        return Ok(Box::new(SerialStataBatchIter {
            source,
            metadata,
            endian,
            version,
            col_indices,
            formats,
            missing_null,
            labels,
            shared,
            cur_offset: offset,
            remaining: total,
            batch_size,
            row_index_name,
            null_opts: Some(null_opts),
            pairs,
            indicator_set,
            suffix,
        }));
    }

    let shared = build_shared_decode(source.as_ref(), &metadata, endian, version, labels)
        .map_err(|e| PolarsError::ComputeError(e.to_string().into()))?;
    Ok(Box::new(SerialStataBatchIter {
        source,
        metadata,
        endian,
        version,
        col_indices,
        formats,
        missing_null,
        labels,
        shared,
        cur_offset: offset,
        remaining: total,
        batch_size,
        row_index_name,
        null_opts: None,
        pairs: Vec::new(),
        indicator_set: HashSet::new(),
        suffix: String::new(),
    }))
}

/// Build the output `Schema` for a Stata .dta file directly from its
/// metadata — no data is read, so this is correct even for a zero-row file.
/// Shared by [`StataScan::schema`] (lazy, path-based) and callers that only
/// have an already-open [`StataReader`] (e.g. a bytes-backed one, which has
/// no lazy-scan equivalent).
pub fn schema_from_stata_metadata(
    metadata: &Metadata,
    ds_format: u16,
    value_labels_as_strings: bool,
    informative_nulls: Option<&crate::InformativeNullOpts>,
    row_index_name: Option<&str>,
) -> PolarsResult<Schema> {
    let long_dtype = if long_needs_int64(ds_format) {
        DataType::Int64
    } else {
        DataType::Int32
    };
    let mut schema = Schema::with_capacity(metadata.variables.len());
    for var in &metadata.variables {
        let dtype = if value_labels_as_strings && var.value_label_name.is_some() {
            DataType::String
        } else {
            if let Some(kind) = stata_time_format_kind(var.format.as_deref(), &var.var_type) {
                match kind {
                    StataTimeFormatKind::Date(_) => DataType::Date,
                    StataTimeFormatKind::DateTime => {
                        DataType::Datetime(TimeUnit::Milliseconds, None)
                    }
                }
            } else {
                match var.var_type {
                    VarType::Numeric(NumericType::Byte) => DataType::Int8,
                    VarType::Numeric(NumericType::Int) => DataType::Int16,
                    VarType::Numeric(NumericType::Long) => long_dtype.clone(),
                    VarType::Numeric(NumericType::Float) => DataType::Float32,
                    VarType::Numeric(NumericType::Double) => DataType::Float64,
                    VarType::Str(_) | VarType::StrL => DataType::String,
                }
            }
        };
        schema.with_column(var.name.as_str().into(), dtype);
    }

    if let Some(null_opts) = informative_nulls {
        let var_names: Vec<&str> = metadata.variables.iter().map(|v| v.name.as_str()).collect();
        let eligible: Vec<&str> = metadata
            .variables
            .iter()
            .filter(|v| matches!(v.var_type, VarType::Numeric(_)))
            .map(|v| v.name.as_str())
            .collect();
        let pairs = crate::informative_null_pairs(&var_names, &eligible, null_opts);
        crate::check_informative_null_collisions(&var_names, &pairs)?;
        let mut schema = crate::build_indicator_schema(schema, &pairs, &null_opts.mode);
        if let Some(name) = row_index_name {
            schema = crate::append_row_index_schema(schema, name)?;
        }
        return Ok(schema);
    }

    if let Some(name) = row_index_name {
        schema = crate::append_row_index_schema(schema, name)?;
    }
    Ok(schema)
}

#[derive(Debug, Clone, Copy)]
pub(crate) enum StataTimeFormatKind {
    Date(StataDateUnit),
    DateTime,
}

/// A conversion applied to a column of every decoded batch.
#[derive(Debug, Clone, Copy)]
pub(crate) enum ColumnConversion {
    /// A date or datetime display format.
    Temporal(StataTimeFormatKind),
    /// A `long` from a format older than 113, read as Int32: see
    /// [`long_needs_int64`].
    LongToInt64,
}

/// Before format 113, only the largest value of each integer type is
/// missing, so a `long` can hold -2147483648. R uses that number for
/// `NA_integer_`, so such columns are widened to Int64 to keep the value when
/// converted to R.
fn long_needs_int64(ds_format: u16) -> bool {
    ds_format < 113
}

/// The conversions for the variables in `selected` (all if `None`).
fn column_conversions(
    metadata: &Metadata,
    ds_format: u16,
    selected: Option<&HashSet<String>>,
) -> Vec<(String, ColumnConversion)> {
    metadata
        .variables
        .iter()
        .filter(|var| selected.is_none_or(|s| s.contains(&var.name)))
        .filter_map(|var| {
            let conversion = match stata_time_format_kind(var.format.as_deref(), &var.var_type) {
                Some(kind) => ColumnConversion::Temporal(kind),
                None if long_needs_int64(ds_format)
                    && matches!(var.var_type, VarType::Numeric(NumericType::Long)) =>
                {
                    ColumnConversion::LongToInt64
                }
                None => return None,
            };
            Some((var.name.clone(), conversion))
        })
        .collect()
}

/// Unit of a Stata date-like display format. Only `Day` (`%td`) counts days
/// since 1960-01-01; the others count periods since 1960 (`%ty` holds the
/// calendar year itself) and are mapped to the first day of the period.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum StataDateUnit {
    Day,
    Week,
    Month,
    Quarter,
    Half,
    Year,
}

impl StataDateUnit {
    fn from_char(c: char) -> Option<Self> {
        match c {
            'd' => Some(Self::Day),
            'w' => Some(Self::Week),
            'm' => Some(Self::Month),
            'q' => Some(Self::Quarter),
            'h' => Some(Self::Half),
            'y' => Some(Self::Year),
            _ => None,
        }
    }
}

/// Days from 1970-01-01 to the given proleptic Gregorian date
/// (Howard Hinnant's `days_from_civil`).
fn days_from_civil(year: i64, month: i64, day: i64) -> i64 {
    let y = if month <= 2 { year - 1 } else { year };
    let era = y.div_euclid(400);
    let yoe = y - era * 400;
    let mp = (month + 9) % 12;
    let doy = (153 * mp + 2) / 5 + day - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146_097 + doe - 719_468
}

/// Convert a Stata period value (`%tw/%tm/%tq/%th/%ty`) to days since
/// 1970-01-01, i.e. the first day of that period. Stata weeks are 52 per
/// year, starting on Jan 1 (week 52 absorbs the remaining 1–2 days).
fn stata_period_to_days(value: f64, unit: StataDateUnit) -> Option<i32> {
    if !value.is_finite() {
        return None;
    }
    let v = value.floor();
    // Far outside any representable date; avoids i64 overflow below.
    if v.abs() > 1e12 {
        return None;
    }
    let v = v as i64;
    let (year, month, extra_days) = match unit {
        StataDateUnit::Day => return i32::try_from(v - 3653).ok(),
        StataDateUnit::Week => (1960 + v.div_euclid(52), 1, 7 * v.rem_euclid(52)),
        StataDateUnit::Month => (1960 + v.div_euclid(12), v.rem_euclid(12) + 1, 0),
        StataDateUnit::Quarter => (1960 + v.div_euclid(4), 3 * v.rem_euclid(4) + 1, 0),
        StataDateUnit::Half => (1960 + v.div_euclid(2), 6 * v.rem_euclid(2) + 1, 0),
        StataDateUnit::Year => (v, 1, 0),
    };
    i32::try_from(days_from_civil(year, month, 1) + extra_days).ok()
}

fn allow_date(var_type: &VarType) -> bool {
    matches!(
        var_type,
        VarType::Numeric(NumericType::Byte)
            | VarType::Numeric(NumericType::Int)
            | VarType::Numeric(NumericType::Long)
            | VarType::Numeric(NumericType::Float)
            | VarType::Numeric(NumericType::Double)
    )
}

fn allow_datetime(var_type: &VarType) -> bool {
    matches!(
        var_type,
        VarType::Numeric(NumericType::Long)
            | VarType::Numeric(NumericType::Float)
            | VarType::Numeric(NumericType::Double)
    )
}

pub(crate) fn stata_time_format_kind(
    format: Option<&str>,
    var_type: &VarType,
) -> Option<StataTimeFormatKind> {
    // `%[-]t<unit>...`, or the older `%[-]<unit>...`; `-` only left-aligns.
    let body = format?.trim().strip_prefix('%')?;
    let body = body.strip_prefix('-').unwrap_or(body);
    let body = body.strip_prefix('t').unwrap_or(body);
    match body.chars().next()? {
        // `%tc`/`%tC` values are milliseconds since 1960-01-01 00:00 whatever
        // the display format shows, so a time-only display is still a datetime.
        'c' | 'C' => allow_datetime(var_type).then_some(StataTimeFormatKind::DateTime),
        unit @ ('d' | 'w' | 'm' | 'q' | 'h' | 'y') => {
            if allow_date(var_type) {
                StataDateUnit::from_char(unit).map(StataTimeFormatKind::Date)
            } else {
                None
            }
        }
        _ => None,
    }
}

pub(crate) fn apply_stata_conversions(
    df: &mut DataFrame,
    conversions: &[(String, ColumnConversion)],
) -> PolarsResult<()> {
    const OFFSET_DAYS: i64 = 3653;
    const DAY_MS: i64 = 86_400_000;
    const OFFSET_MS: i64 = OFFSET_DAYS * DAY_MS;

    // Cast the column to Int64 (truncating, null on failure) and map each value.
    fn map_i64(
        df: &DataFrame,
        name: &str,
        f: impl Fn(i64) -> Option<i64>,
    ) -> PolarsResult<Int64Chunked> {
        let values = df.column(name)?.cast(&DataType::Int64)?;
        Ok(values
            .i64()?
            .iter()
            .map(|v| v.and_then(&f))
            .collect::<Int64Chunked>()
            .with_name(name.into()))
    }

    for (name, conversion) in conversions {
        // Labelled columns read as their labels are strings: leave them alone.
        let Ok(dtype) = df.column(name).map(|s| s.dtype().clone()) else {
            continue;
        };
        let kind = match conversion {
            ColumnConversion::LongToInt64 => {
                if dtype == DataType::Int32 {
                    let out = df.column(name)?.cast(&DataType::Int64)?;
                    df.with_column(out)?;
                }
                continue;
            }
            ColumnConversion::Temporal(_) if !dtype.is_numeric() => continue,
            ColumnConversion::Temporal(kind) => kind,
        };
        let out: Series = match kind {
            StataTimeFormatKind::Date(StataDateUnit::Day) => map_i64(df, name, |v| {
                v.checked_sub(OFFSET_DAYS)
                    .filter(|d| i32::try_from(*d).is_ok())
            })?
            .into_series()
            .cast(&DataType::Int32)?
            .cast(&DataType::Date)?,
            StataTimeFormatKind::Date(unit) => {
                // Calendar arithmetic (variable-length months/years).
                let unit = *unit;
                let values = df.column(name)?.cast(&DataType::Float64)?;
                values
                    .f64()?
                    .iter()
                    .map(|v| v.and_then(|v| stata_period_to_days(v, unit)))
                    .collect::<Int32Chunked>()
                    .with_name(name.as_str().into())
                    .into_series()
                    .cast(&DataType::Date)?
            }
            StataTimeFormatKind::DateTime => map_i64(df, name, |v| v.checked_sub(OFFSET_MS))?
                .into_series()
                .cast(&DataType::Datetime(TimeUnit::Milliseconds, None))?,
        };
        df.with_column(out.into_column())?;
    }
    Ok(())
}

#[cfg(test)]
mod period_tests {
    use super::{days_from_civil, stata_period_to_days, StataDateUnit};

    fn days(y: i64, m: i64, d: i64) -> Option<i32> {
        i32::try_from(days_from_civil(y, m, d)).ok()
    }

    #[test]
    fn civil_epoch() {
        assert_eq!(days_from_civil(1970, 1, 1), 0);
        assert_eq!(days_from_civil(1960, 1, 1), -3653);
        assert_eq!(days_from_civil(2000, 3, 1), 11_017);
    }

    #[test]
    fn every_tc_format_is_a_datetime() {
        use super::{stata_time_format_kind, StataTimeFormatKind as K};
        use crate::stata::types::{NumericType, VarType};
        let dbl = VarType::Numeric(NumericType::Double);
        let kind = |f: &str| stata_time_format_kind(Some(f), &dbl);
        assert!(matches!(kind("%tc"), Some(K::DateTime)));
        assert!(matches!(kind("%tC"), Some(K::DateTime)));
        assert!(matches!(kind("%tcCCYY-NN-DD_HH:MM:SS"), Some(K::DateTime)));
        assert!(matches!(kind("%tcDD_Mon_CCYY"), Some(K::DateTime)));
        // A time-only display still stores a full datetime.
        assert!(matches!(kind("%tcHH:MM:SS"), Some(K::DateTime)));
        assert!(matches!(kind("%tchh:MM_am"), Some(K::DateTime)));
    }

    #[test]
    fn left_aligned_and_old_style_formats_are_recognised() {
        use super::{stata_time_format_kind, StataDateUnit as U, StataTimeFormatKind as K};
        use crate::stata::types::{NumericType, VarType};
        let dbl = VarType::Numeric(NumericType::Double);
        let kind = |f: &str| stata_time_format_kind(Some(f), &dbl);
        assert!(matches!(kind("%-td"), Some(K::Date(U::Day))));
        assert!(matches!(kind("%-tdDD/NN/CCYY"), Some(K::Date(U::Day))));
        assert!(matches!(kind("%-tm"), Some(K::Date(U::Month))));
        assert!(matches!(kind("%-tcHH:MM"), Some(K::DateTime)));
        assert!(matches!(kind("%d"), Some(K::Date(U::Day))));
        assert!(matches!(kind("%-d"), Some(K::Date(U::Day))));
        assert!(kind("%9.0g").is_none());
        assert!(kind("%-9.0g").is_none());
        assert!(kind("%-12s").is_none());
        assert!(kind("%tb").is_none());
        assert!(
            stata_time_format_kind(Some("%-tc"), &VarType::Numeric(NumericType::Int)).is_none()
        );
    }

    #[test]
    fn only_longs_before_format_113_are_widened() {
        use super::{column_conversions, long_needs_int64, ColumnConversion as C};
        use crate::stata::types::{Metadata, NumericType, VarType, Variable};
        assert!(long_needs_int64(112));
        assert!(!long_needs_int64(113));
        let var = |name: &str, t: NumericType, format: &str| Variable {
            name: name.to_string(),
            var_type: VarType::Numeric(t),
            format: Some(format.to_string()),
            value_label_name: None,
        };
        let metadata = Metadata {
            variables: vec![
                var("l", NumericType::Long, "%12.0g"),
                var("ld", NumericType::Long, "%td"),
                var("i", NumericType::Int, "%8.0g"),
            ],
            ..Metadata::default()
        };
        let old = column_conversions(&metadata, 111, None);
        assert_eq!(old.len(), 2);
        assert!(matches!(old[0], (ref n, C::LongToInt64) if n == "l"));
        assert!(matches!(old[1], (ref n, C::Temporal(_)) if n == "ld"));
        let new = column_conversions(&metadata, 113, None);
        assert_eq!(new.len(), 1);
        assert!(matches!(new[0], (ref n, C::Temporal(_)) if n == "ld"));
    }

    #[test]
    fn stata_periods_map_to_period_start() {
        use StataDateUnit::*;
        assert_eq!(stata_period_to_days(0.0, Day), days(1960, 1, 1));
        assert_eq!(stata_period_to_days(600.0, Month), days(2010, 1, 1));
        assert_eq!(stata_period_to_days(-1.0, Month), days(1959, 12, 1));
        assert_eq!(stata_period_to_days(201.0, Quarter), days(2010, 4, 1));
        assert_eq!(stata_period_to_days(101.0, Half), days(2010, 7, 1));
        assert_eq!(stata_period_to_days(2010.0, Year), days(2010, 1, 1));
        assert_eq!(
            stata_period_to_days(52.0 * 50.0 + 1.0, Week),
            days(2010, 1, 8)
        );
        assert_eq!(stata_period_to_days(f64::NAN, Month), None);
    }
}
