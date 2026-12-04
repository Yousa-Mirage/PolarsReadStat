mod base30;
pub(crate) mod data;
pub(crate) mod error;
pub(crate) mod header;
pub(crate) mod metadata;
pub mod polars_output;
pub mod por;
pub(crate) mod reader;
pub(crate) mod types;

pub use error::{Error, Result};
pub use por::{
    metadata_json_por, metadata_json_por_from_source, metadata_por, metadata_por_from_source,
    read_por, read_por_from_source, schema_from_por_metadata, PorLabelKey, PorMetadata, PorMissing,
    PorReadOptions, PorVariable,
};
pub use reader::SpssReader;
pub use types::{Alignment, Endian, Header, Measure, Metadata, VarType};

/// SPSS display format names by format type code, as ReadStat lists them.
const FORMAT_NAMES: [&str; 42] = [
    "", "A", "AHEX", "COMMA", "DOLLAR", "F", "IB", "PIBHEX", "P", "PIB", "PK", "RB", "RBHEX", "",
    "", "Z", "N", "E", "", "", "DATE", "TIME", "DATETIME", "ADATE", "JDATE", "DTIME", "WKDAY",
    "MONTH", "MOYR", "QYR", "WKYR", "PCT", "DOT", "CCA", "CCB", "CCC", "CCD", "CCE", "EDATE",
    "SDATE", "MTIME", "YMDHMS",
];

/// A display format as SPSS writes it, e.g. `F8.2`, `A20` or `DATE11`, like
/// ReadStat (and so haven): `F` and formats with decimals always show them.
/// `None` for an unknown type code.
pub fn format_string(code: u32, width: u32, decimals: u32) -> Option<String> {
    let name = *FORMAT_NAMES.get(usize::try_from(code).ok()?)?;
    if name.is_empty() {
        return None;
    }
    Some(if decimals > 0 || name == "F" {
        format!("{name}{width}.{decimals}")
    } else if width > 0 {
        format!("{name}{width}")
    } else {
        name.to_string()
    })
}

const SPSS_DURATION_MICROS_PER_SECOND: f64 = 1_000_000.0;

/// Seconds from SPSS's epoch (1582-10-14) to 1970-01-01.
const SPSS_EPOCH_SHIFT_SECS: f64 = 12_219_379_200.0;

/// SPSS date (seconds since 1582-10-14) → days since 1970-01-01.
pub(crate) fn spss_date_to_days(seconds: f64) -> i32 {
    ((seconds - SPSS_EPOCH_SHIFT_SECS) / 86_400.0).floor() as i32
}

/// SPSS datetime (seconds since 1582-10-14) → milliseconds since 1970-01-01,
/// keeping fractional seconds.
pub(crate) fn spss_datetime_to_millis(seconds: f64) -> i64 {
    ((seconds - SPSS_EPOCH_SHIFT_SECS) * 1_000.0).round() as i64
}

/// SPSS time (seconds since midnight) → nanoseconds, keeping fractional seconds.
pub(crate) fn spss_time_to_nanos(seconds: f64) -> i64 {
    (seconds * 1_000_000_000.0).round() as i64
}

pub(crate) fn spss_duration_to_micros(seconds: f64) -> Result<i64> {
    let micros = (seconds * SPSS_DURATION_MICROS_PER_SECOND).round();
    let upper_exclusive = -(i64::MIN as f64);
    if !micros.is_finite() || micros < i64::MIN as f64 || micros >= upper_exclusive {
        return Err(Error::Unsupported(
            "SPSS DTIME value is outside the Polars Duration(us) range".to_string(),
        ));
    }
    Ok(micros as i64)
}

use serde_json::{json, Map, Value};
use std::collections::HashMap;
use std::path::Path;

/// Build SPSS metadata JSON from an already-parsed Metadata + Header (avoids re-reading the file).
pub fn metadata_json_from_meta(meta: &Metadata, hdr: &Header) -> Result<String> {
    let compression_str = match hdr.compression {
        0 => "None",
        2 => "ZLIB",
        _ => "RLE",
    };
    let mut value_labels_by_name: HashMap<String, Value> = HashMap::new();
    for label in &meta.value_labels {
        let mut mapping = Map::new();
        for (key, value) in &label.mapping {
            let key_str = match key {
                types::ValueLabelKey::Double(v) => v.to_string(),
                types::ValueLabelKey::Str(s) => s.clone(),
            };
            mapping.insert(key_str, json!(value));
        }
        value_labels_by_name.insert(label.name.clone(), Value::Object(mapping));
    }

    let df = &meta.metadata_df;

    let variables = meta
        .variables
        .iter()
        .enumerate()
        .map(|(i, v)| {
            let mut obj = Map::new();
            obj.insert("name".to_string(), json!(v.name));
            obj.insert("type".to_string(), json!(format!("{:?}", v.var_type)));
            obj.insert("string_len".to_string(), json!(v.string_len));
            obj.insert("storage_width_segments".to_string(), json!(v.width));
            obj.insert("storage_width_bytes".to_string(), json!(v.width * 8));
            let format_width = df_col_i32(df, "format_width", i);
            let display_width = df_col_i32(df, "display_width", i);
            obj.insert(
                "width".to_string(),
                json!(display_width.or(format_width).unwrap_or(0)),
            );
            obj.insert("display_width".to_string(), json!(display_width));
            obj.insert(
                "alignment".to_string(),
                json!(df_col_str(df, "alignment", i)),
            );
            obj.insert("measure".to_string(), json!(df_col_str(df, "measure", i)));
            obj.insert(
                "format_type".to_string(),
                json!(df_col_i32(df, "format_type", i)),
            );
            obj.insert("format_width".to_string(), json!(format_width));
            obj.insert(
                "decimal_places".to_string(),
                json!(df_col_i32(df, "format_decimals", i)),
            );
            obj.insert(
                "format_decimals".to_string(),
                json!(df_col_i32(df, "format_decimals", i)),
            );
            obj.insert("write_format_type".to_string(), json!(v.write_format_type));
            obj.insert(
                "write_format_width".to_string(),
                json!(v.write_format_width),
            );
            obj.insert(
                "write_format_decimals".to_string(),
                json!(v.write_format_decimals),
            );
            obj.insert(
                "format_class".to_string(),
                json!(v.format_class.map(|c| format!("{:?}", c))),
            );
            obj.insert("label".to_string(), json!(df_col_str(df, "label", i)));
            obj.insert("value_label".to_string(), json!(v.value_label));
            if let Some(label_name) = v.value_label.as_ref() {
                if let Some(labels) = value_labels_by_name.get(label_name) {
                    obj.insert("value_labels".to_string(), labels.clone());
                }
            }
            obj.insert("missing_range".to_string(), json!(v.missing_range));
            obj.insert("missing_doubles".to_string(), json!(v.missing_doubles));
            obj.insert("missing_strings".to_string(), json!(v.missing_strings));
            Value::Object(obj)
        })
        .collect::<Vec<_>>();
    let v = json!({
        "row_count": meta.row_count,
        "file_label": hdr.data_label,
        "compression": compression_str,
        "version": hdr.version,
        "data_offset": meta.data_offset,
        "encoding": meta.encoding.name(),
        "variables": variables,
    });
    Ok(v.to_string())
}

/// Export SPSS metadata as a JSON string.
pub fn metadata_json(path: impl AsRef<Path>) -> Result<String> {
    let reader = SpssReader::open(path)?;
    metadata_json_from_meta(reader.metadata(), reader.header())
}

fn df_col_str<'a>(df: &'a polars::prelude::DataFrame, col: &str, row: usize) -> Option<&'a str> {
    df.column(col).ok()?.str().ok()?.get(row)
}

fn df_col_i32(df: &polars::prelude::DataFrame, col: &str, row: usize) -> Option<i32> {
    df.column(col).ok()?.i32().ok()?.get(row)
}

#[cfg(test)]
mod format_string_tests {
    use super::format_string;

    #[test]
    fn formats_are_written_like_spss() {
        assert_eq!(format_string(5, 8, 2).as_deref(), Some("F8.2"));
        assert_eq!(format_string(5, 8, 0).as_deref(), Some("F8.0"));
        assert_eq!(format_string(1, 20, 0).as_deref(), Some("A20"));
        assert_eq!(format_string(20, 11, 0).as_deref(), Some("DATE11"));
        assert_eq!(format_string(3, 10, 2).as_deref(), Some("COMMA10.2"));
    }

    #[test]
    fn unknown_type_codes_have_no_format() {
        assert_eq!(format_string(0, 8, 0), None);
        assert_eq!(format_string(13, 8, 0), None);
        assert_eq!(format_string(42, 8, 0), None);
    }
}
