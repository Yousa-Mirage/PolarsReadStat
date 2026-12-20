use std::collections::HashMap;

/// Shared accumulator for building per-variable metadata DataFrames during file parsing.
///
/// All five formats (SPSS, Stata, SAS, XPT, POR) produce the same 16-column schema.
/// Each parser pushes rows as it reads variable records, updates fields via index-based
/// setters during extension/secondary passes, then calls `into_dataframe()` once at the
/// end of parsing — no separate conversion step needed.
///
/// `missing_discrete`/`missing_range_lo`/`missing_range_hi` capture SPSS user-declared
/// missing values (see the SPSS variable record's `n_missing`); only the SPSS parser
/// populates them today, other formats leave them null.
pub struct MetadataAccumulator {
    pub names: Vec<String>,
    labels: Vec<Option<String>>,
    /// Group name each variable belongs to; resolved to codes/labels in into_dataframe().
    var_value_label_names: Vec<Option<String>>,
    pub value_label_groups: HashMap<String, (Vec<String>, Vec<String>)>,
    formats: Vec<Option<String>>,
    format_types: Vec<Option<i32>>,
    format_widths: Vec<Option<i32>>,
    format_decimals: Vec<Option<i32>>,
    measures: Vec<Option<&'static str>>,
    display_widths: Vec<Option<i32>>,
    alignments: Vec<Option<&'static str>>,
    string_width_bytes: Vec<Option<i32>>,
    /// Whether each variable holds strings: those with a width, and Stata strLs.
    is_string: Vec<bool>,
    missing_discrete: Vec<Option<Vec<String>>>,
    missing_range_lo: Vec<Option<f64>>,
    missing_range_hi: Vec<Option<f64>>,
}

impl MetadataAccumulator {
    pub fn with_capacity(n: usize) -> Self {
        Self {
            names: Vec::with_capacity(n),
            labels: Vec::with_capacity(n),
            var_value_label_names: Vec::with_capacity(n),
            value_label_groups: HashMap::new(),
            formats: Vec::with_capacity(n),
            format_types: Vec::with_capacity(n),
            format_widths: Vec::with_capacity(n),
            format_decimals: Vec::with_capacity(n),
            measures: Vec::with_capacity(n),
            display_widths: Vec::with_capacity(n),
            alignments: Vec::with_capacity(n),
            string_width_bytes: Vec::with_capacity(n),
            is_string: Vec::with_capacity(n),
            missing_discrete: Vec::with_capacity(n),
            missing_range_lo: Vec::with_capacity(n),
            missing_range_hi: Vec::with_capacity(n),
        }
    }

    /// Append a new variable row.
    pub fn push(
        &mut self,
        name: String,
        label: Option<String>,
        format: Option<String>,
        format_type: Option<i32>,
        format_width: Option<i32>,
        format_decimals: Option<i32>,
    ) {
        self.names.push(name);
        self.labels.push(label);
        self.var_value_label_names.push(None);
        self.formats.push(format);
        self.format_types.push(format_type);
        self.format_widths.push(format_width);
        self.format_decimals.push(format_decimals);
        self.measures.push(None);
        self.display_widths.push(None);
        self.alignments.push(None);
        self.string_width_bytes.push(None);
        self.is_string.push(false);
        self.missing_discrete.push(None);
        self.missing_range_lo.push(None);
        self.missing_range_hi.push(None);
    }

    /// The width of a string variable; `None` for a numeric one.
    pub fn set_string_width_bytes(&mut self, idx: usize, width: Option<i32>) {
        self.string_width_bytes[idx] = width;
        self.is_string[idx] = width.is_some();
    }

    /// Mark a string variable that has no fixed width (a Stata strL).
    pub fn set_string_without_width(&mut self, idx: usize) {
        self.string_width_bytes[idx] = None;
        self.is_string[idx] = true;
    }

    pub fn set_format(&mut self, idx: usize, format: Option<String>) {
        self.formats[idx] = format;
    }

    pub fn set_label(&mut self, idx: usize, label: Option<String>) {
        self.labels[idx] = label;
    }

    pub fn set_measure(&mut self, idx: usize, measure: Option<&'static str>) {
        self.measures[idx] = measure;
    }

    pub fn set_display_width(&mut self, idx: usize, width: Option<i32>) {
        self.display_widths[idx] = width;
    }

    pub fn set_alignment(&mut self, idx: usize, alignment: Option<&'static str>) {
        self.alignments[idx] = alignment;
    }

    pub fn set_value_label_name(&mut self, idx: usize, name: String) {
        self.var_value_label_names[idx] = Some(name);
    }

    /// Up to 3 discrete user-declared missing values (formatted as decimal strings for
    /// numeric variables, or literal strings for string variables).
    pub fn set_missing_discrete(&mut self, idx: usize, values: Option<Vec<String>>) {
        self.missing_discrete[idx] = values;
    }

    /// A user-declared missing range (numeric only — SPSS doesn't support string ranges).
    pub fn set_missing_range(&mut self, idx: usize, lo: Option<f64>, hi: Option<f64>) {
        self.missing_range_lo[idx] = lo;
        self.missing_range_hi[idx] = hi;
    }

    pub fn add_value_label_group(&mut self, name: String, codes: Vec<String>, labels: Vec<String>) {
        self.value_label_groups.insert(name, (codes, labels));
    }

    /// Rename variable at `idx` (SPSS long-variable-name extension record).
    pub fn rename(&mut self, idx: usize, new_name: String) {
        self.names[idx] = new_name;
    }

    /// Remove variables in `range` (SPSS very-long-string segment coalescing).
    pub fn drain(&mut self, range: std::ops::Range<usize>) {
        self.names.drain(range.clone());
        self.labels.drain(range.clone());
        self.var_value_label_names.drain(range.clone());
        self.formats.drain(range.clone());
        self.format_types.drain(range.clone());
        self.format_widths.drain(range.clone());
        self.format_decimals.drain(range.clone());
        self.measures.drain(range.clone());
        self.display_widths.drain(range.clone());
        self.alignments.drain(range.clone());
        self.string_width_bytes.drain(range.clone());
        self.is_string.drain(range.clone());
        self.missing_discrete.drain(range.clone());
        self.missing_range_lo.drain(range.clone());
        self.missing_range_hi.drain(range.clone());
    }

    pub fn len(&self) -> usize {
        self.names.len()
    }

    pub fn is_empty(&self) -> bool {
        self.names.is_empty()
    }

    /// Re-encode string fields that were originally decoded with `from` encoding.
    /// Called when an SPSS file's encoding extension record overrides the initial assumption.
    pub fn redecode_strings(
        &mut self,
        from: &'static encoding_rs::Encoding,
        to: &'static encoding_rs::Encoding,
    ) {
        for s in self.labels.iter_mut().flatten() {
            *s = redecode(s, from, to);
        }
        for s in self.var_value_label_names.iter_mut().flatten() {
            *s = redecode(s, from, to);
        }
        let old_groups: HashMap<String, (Vec<String>, Vec<String>)> =
            std::mem::take(&mut self.value_label_groups);
        self.value_label_groups = old_groups
            .into_iter()
            .map(|(name, (codes, labels))| {
                let name2 = redecode(&name, from, to);
                let codes2 = codes.iter().map(|c| redecode(c, from, to)).collect();
                let labels2 = labels.iter().map(|l| redecode(l, from, to)).collect();
                (name2, (codes2, labels2))
            })
            .collect();
    }

    /// Consume the accumulator and produce the canonical 16-column metadata DataFrame.
    pub fn into_dataframe(self) -> polars::prelude::PolarsResult<polars::prelude::DataFrame> {
        use polars::prelude::*;

        let n = self.names.len();

        // Resolve var_value_label_names → (codes, labels) per variable.
        let mut vl_codes: Vec<Option<Vec<String>>> = Vec::with_capacity(n);
        let mut vl_lbls: Vec<Option<Vec<String>>> = Vec::with_capacity(n);
        for vl_name in &self.var_value_label_names {
            match vl_name
                .as_ref()
                .and_then(|n| self.value_label_groups.get(n))
            {
                Some((codes, labels)) => {
                    vl_codes.push(Some(codes.clone()));
                    vl_lbls.push(Some(labels.clone()));
                }
                None => {
                    vl_codes.push(None);
                    vl_lbls.push(None);
                }
            }
        }

        let make_list = string_list_series;

        DataFrame::new_infer_height(vec![
            Series::new("name".into(), self.names).into_column(),
            Series::new("label".into(), self.labels).into_column(),
            make_list("value_label_codes", vl_codes)?.into_column(),
            make_list("value_label_labels", vl_lbls)?.into_column(),
            Series::new("format".into(), self.formats).into_column(),
            Series::new("format_type".into(), self.format_types).into_column(),
            Series::new("format_width".into(), self.format_widths).into_column(),
            Series::new("format_decimals".into(), self.format_decimals).into_column(),
            Series::new("measure".into(), self.measures).into_column(),
            Series::new("display_width".into(), self.display_widths).into_column(),
            Series::new("alignment".into(), self.alignments).into_column(),
            Series::new("string_width_bytes".into(), self.string_width_bytes).into_column(),
            Series::new("is_string".into(), self.is_string).into_column(),
            make_list("missing_discrete", self.missing_discrete)?.into_column(),
            Series::new("missing_range_lo".into(), self.missing_range_lo).into_column(),
            Series::new("missing_range_hi".into(), self.missing_range_hi).into_column(),
        ])
    }
}

/// A `List(String)` series with one (possibly null) list per row.
pub(crate) fn string_list_series(
    name: &str,
    rows: Vec<Option<Vec<String>>>,
) -> polars::prelude::PolarsResult<polars::prelude::Series> {
    use polars::prelude::*;

    let dtype = DataType::List(Box::new(DataType::String));
    let values: Vec<AnyValue> = rows
        .into_iter()
        .map(|row| match row {
            None => AnyValue::Null,
            Some(v) => AnyValue::List(Series::new(PlSmallStr::EMPTY, v)),
        })
        .collect();
    Series::from_any_values_and_dtype(name.into(), &values, &dtype, true)
}

fn redecode(
    s: &str,
    from: &'static encoding_rs::Encoding,
    to: &'static encoding_rs::Encoding,
) -> String {
    let (bytes, _, _) = from.encode(s);
    crate::text_utils::decode_field(&bytes, to)
        .trim()
        .to_string()
}
