//! Value labels for SAS columns from a format catalog (`.sas7bcat`).
//!
//! A SAS file only names each column's display format; the labels live in a
//! separate catalog. A column is labelled when the catalog has a format with
//! its format's name (compared as the catalog reader normalises names:
//! uppercase, without trailing dots), as in ReadStat and haven.

use std::collections::HashMap;

use polars::prelude::{
    DataFrame, DataType, IntoColumn, PolarsResult, Schema, StringChunkedBuilder,
};

use crate::sas::catalog::{CatalogKey, CatalogMap};
use crate::sas::types::{Column, ColumnType};

/// The labels of one column, keyed by its stored values.
#[derive(Debug, Clone)]
enum ColumnLabels {
    /// Keyed by the bits of the value (with -0 read as 0).
    Numeric(HashMap<u64, String>),
    Text(HashMap<String, String>),
}

/// The value labels a catalog gives a file's columns, by column name.
#[derive(Debug, Clone, Default)]
pub struct SasValueLabels {
    columns: HashMap<String, ColumnLabels>,
}

fn key_bits(v: f64) -> u64 {
    // -0.0 and 0.0 are the same value.
    (v + 0.0).to_bits()
}

/// A catalog key as text: the number, the string, or SAS's missing-value
/// notation (`.`, `.A` to `.Z`, `._`).
pub fn catalog_key_text(key: &CatalogKey) -> String {
    match key {
        CatalogKey::Numeric(v) => v.to_string(),
        CatalogKey::Text(s) => s.clone(),
        CatalogKey::Missing(None) => ".".to_string(),
        CatalogKey::Missing(Some(tag)) => format!(".{tag}"),
    }
}

/// The catalog format a column with display format `format` uses, if any.
pub fn catalog_format<'a>(
    catalog: &'a CatalogMap,
    format: &str,
) -> Option<&'a [(CatalogKey, String)]> {
    let name = format.trim_end_matches('.').to_uppercase();
    if name.is_empty() {
        return None;
    }
    catalog.get(&name).map(Vec::as_slice)
}

impl SasValueLabels {
    pub fn new(columns: &[Column], catalog: &CatalogMap) -> Self {
        let columns = columns
            .iter()
            .filter_map(|col| {
                let entries = catalog_format(catalog, &col.format)?;
                // Labels of missing values never apply: those values are null.
                let labels = match col.col_type {
                    ColumnType::Numeric => ColumnLabels::Numeric(
                        entries
                            .iter()
                            .filter_map(|(key, label)| match key {
                                CatalogKey::Numeric(v) => Some((key_bits(*v), label.clone())),
                                _ => None,
                            })
                            .collect(),
                    ),
                    ColumnType::Character => ColumnLabels::Text(
                        entries
                            .iter()
                            .filter_map(|(key, label)| match key {
                                CatalogKey::Text(s) => Some((s.clone(), label.clone())),
                                _ => None,
                            })
                            .collect(),
                    ),
                };
                Some((col.name.clone(), labels))
            })
            .collect();
        Self { columns }
    }

    pub fn is_empty(&self) -> bool {
        self.columns.is_empty()
    }

    /// `schema` with the labelled columns as `String`: those [`Self::apply`]
    /// converts.
    pub fn apply_schema(&self, mut schema: Schema) -> Schema {
        for (name, dtype) in schema.iter_mut() {
            if let Some(labels) = self.columns.get(name.as_str()) {
                if Self::converts(labels, dtype) {
                    *dtype = DataType::String;
                }
            }
        }
        schema
    }

    /// Whether `labels` apply to a column of type `dtype`: numbers or strings,
    /// not e.g. dates.
    fn converts(labels: &ColumnLabels, dtype: &DataType) -> bool {
        matches!(
            (labels, dtype),
            (ColumnLabels::Numeric(_), DataType::Float64)
                | (ColumnLabels::Text(_), DataType::String)
        )
    }

    /// Replace each labelled column of `df` by a `String` column of its
    /// labels; values without a label are written out as text (2 as "2").
    /// Columns that aren't plain numbers or strings (e.g. dates) are left
    /// alone.
    pub fn apply(&self, mut df: DataFrame) -> PolarsResult<DataFrame> {
        for (name, labels) in &self.columns {
            let Some(col) = df.column(name).ok() else {
                continue;
            };
            let mut out = StringChunkedBuilder::new(name.as_str().into(), col.len());
            match (labels, col.dtype()) {
                (ColumnLabels::Numeric(map), DataType::Float64) => {
                    for v in col.f64()?.iter() {
                        match v {
                            None => out.append_null(),
                            Some(v) => match map.get(&key_bits(v)) {
                                Some(label) => out.append_value(label),
                                None => out.append_value(v.to_string()),
                            },
                        }
                    }
                }
                (ColumnLabels::Text(map), DataType::String) => {
                    for s in col.str()?.iter() {
                        match s {
                            None => out.append_null(),
                            Some(s) => out.append_value(map.get(s).map_or(s, String::as_str)),
                        }
                    }
                }
                _ => continue,
            }
            df.with_column(out.finish().into_column())?;
        }
        Ok(df)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn missing_keys_use_sas_notation() {
        assert_eq!(catalog_key_text(&CatalogKey::Missing(None)), ".");
        assert_eq!(catalog_key_text(&CatalogKey::Missing(Some('A'))), ".A");
        assert_eq!(catalog_key_text(&CatalogKey::Numeric(2.0)), "2");
    }

    #[test]
    fn only_numbers_and_strings_are_labelled() {
        let labels = SasValueLabels {
            columns: HashMap::from([
                ("n".to_string(), ColumnLabels::Numeric(HashMap::new())),
                ("d".to_string(), ColumnLabels::Numeric(HashMap::new())),
            ]),
        };
        let schema = Schema::from_iter([
            ("n".into(), DataType::Float64),
            ("d".into(), DataType::Date),
        ]);
        let schema = labels.apply_schema(schema);
        assert_eq!(schema.get("n"), Some(&DataType::String));
        assert_eq!(schema.get("d"), Some(&DataType::Date));
    }

    #[test]
    fn formats_match_by_normalised_name() {
        let mut catalog = CatalogMap::new();
        catalog.insert("$GENDER".to_string(), vec![]);
        assert!(catalog_format(&catalog, "$gender.").is_some());
        assert!(catalog_format(&catalog, "GENDER").is_none());
        assert!(catalog_format(&catalog, "").is_none());
    }
}
