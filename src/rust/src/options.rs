//! Read options passed from R.

use std::path::Path;
use std::sync::Arc;

use encoding_rs::Encoding;
use polars_readstat_rs::{
    CatalogMap, Diagnostics, InformativeNullColumns, InformativeNullMode, InformativeNullOpts,
    ReadStatFormat, ScanOptions, read_sas7bcat, read_sas7bcat_with_diagnostics,
};
use savvy::{ListSexp, NumericScalar, Sexp, StringSexp};

/// The suffix of the column that holds a column's missing codes.
pub const MISSING_CODES_SUFFIX: &str = "_missing";

pub fn parse_format(format: &str) -> savvy::Result<ReadStatFormat> {
    match format {
        "sas" => Ok(ReadStatFormat::Sas),
        "xpt" => Ok(ReadStatFormat::SasXpt),
        "stata" => Ok(ReadStatFormat::Stata),
        "spss" => Ok(ReadStatFormat::Spss),
        "por" => Ok(ReadStatFormat::Por),
        other => Err(savvy::Error::new(format!("unknown format: {other:?}"))),
    }
}

/// How to read a file: the named list `read_impl()` builds. The R side has
/// checked every value; NULL means "not set".
pub struct ReadOptions {
    pub columns: Option<Vec<String>>,
    pub skip: usize,
    pub n_max: Option<usize>,
    pub threads: Option<usize>,
    pub value_labels: bool,
    pub empty_string_as_null: bool,
    /// Keep SPSS user-defined missing values instead of reading them as null.
    pub user_na: bool,
    /// A SAS format catalog (`.sas7bcat`) with the value labels.
    pub catalog_file: Option<String>,
    /// The text encoding of a Stata file, as an encoding label.
    pub encoding: Option<String>,
    /// The columns to report the missing codes of, in a column after each.
    pub missing_codes: Option<MissingCodes>,
}

/// Which columns `missing_codes` asks for.
pub enum MissingCodes {
    /// Every column that can have special or user-defined missing values.
    All,
    /// These columns.
    Columns(Vec<String>),
}

const NAMES: [&str; 10] = [
    "columns",
    "skip",
    "n_max",
    "threads",
    "value_labels",
    "empty_string_as_null",
    "user_na",
    "catalog_file",
    "encoding",
    "missing_codes",
];

impl TryFrom<ListSexp> for ReadOptions {
    type Error = savvy::Error;

    fn try_from(list: ListSexp) -> savvy::Result<Self> {
        // Keep the two sides in sync: every option is passed, and only those.
        if let Some(name) = list.names_iter().find(|name| !NAMES.contains(name)) {
            return Err(savvy::Error::new(format!("unknown read option `{name}`")));
        }
        let options = Self {
            columns: get(&list, "columns")?
                .map(|x| StringSexp::try_from(x).map(|s| s.iter().map(String::from).collect()))
                .transpose()?,
            skip: count(&list, "skip")?.unwrap_or(0),
            n_max: count(&list, "n_max")?,
            threads: count(&list, "threads")?,
            value_labels: flag(&list, "value_labels")?,
            empty_string_as_null: flag(&list, "empty_string_as_null")?,
            user_na: flag(&list, "user_na")?,
            catalog_file: string(&list, "catalog_file")?,
            encoding: string(&list, "encoding")?,
            missing_codes: missing_codes(&list)?,
        };
        Ok(options)
    }
}

impl ReadOptions {
    /// The crate's options for this read, recording its warnings in
    /// `diagnostics`.
    pub fn scan_options(&self, diagnostics: Arc<Diagnostics>) -> savvy::Result<ScanOptions> {
        let catalog = read_catalog(self.catalog_file.as_deref(), Some(&diagnostics))?;
        Ok(ScanOptions {
            threads: self.threads,
            value_labels_as_strings: Some(self.value_labels),
            missing_string_as_null: Some(self.empty_string_as_null),
            // Rows come out in file order whatever the number of threads.
            preserve_order: Some(true),
            keep_user_missing: self.user_na,
            sas_catalog: catalog.map(Arc::new),
            stata_encoding: encoding(self.encoding.as_deref())?,
            informative_nulls: self
                .missing_codes
                .as_ref()
                .map(|codes| InformativeNullOpts {
                    columns: match codes {
                        MissingCodes::All => InformativeNullColumns::All,
                        MissingCodes::Columns(names) => {
                            InformativeNullColumns::Selected(names.clone())
                        }
                    },
                    mode: InformativeNullMode::SeparateColumn {
                        suffix: MISSING_CODES_SUFFIX.to_string(),
                    },
                    // The codes only: their labels are in the metadata.
                    use_value_labels: false,
                }),
            diagnostics: Some(diagnostics),
            ..ScanOptions::default()
        })
    }
}

/// The encoding an encoding label (e.g. `"latin1"`, `"GBK"`) names, if it's
/// one text can be read in: a WHATWG label of an ASCII-compatible encoding.
pub fn encoding_for_label(label: &str) -> Option<&'static Encoding> {
    Encoding::for_label_no_replacement(label.as_bytes()).filter(|e| e.is_ascii_compatible())
}

/// The encoding `label` names, if one is given. The R side has checked it.
pub fn encoding(label: Option<&str>) -> savvy::Result<Option<&'static Encoding>> {
    label
        .map(|label| {
            encoding_for_label(label)
                .ok_or_else(|| savvy::Error::new(format!("unknown encoding {label:?}")))
        })
        .transpose()
}

/// The SAS format catalog at `path`, if one is given, recording the blocks
/// it can't read in full in `diagnostics`, if given.
pub fn read_catalog(
    path: Option<&str>,
    diagnostics: Option<&Diagnostics>,
) -> savvy::Result<Option<CatalogMap>> {
    path.map(|path| {
        let path = Path::new(path);
        match diagnostics {
            Some(diagnostics) => read_sas7bcat_with_diagnostics(path, diagnostics),
            None => read_sas7bcat(path),
        }
        .map_err(|e| savvy::Error::new(format!("can't read the SAS format catalog: {e}")))
    })
    .transpose()
}

/// Option `name`, or `None` if it's NULL.
fn get(list: &ListSexp, name: &str) -> savvy::Result<Option<Sexp>> {
    let value = list
        .get(name)
        .ok_or_else(|| savvy::Error::new(format!("read option `{name}` is missing")))?;
    Ok((!value.is_null()).then_some(value))
}

fn string(list: &ListSexp, name: &str) -> savvy::Result<Option<String>> {
    get(list, name)?
        .map(|x| <&str>::try_from(x).map(String::from))
        .transpose()
}

fn count(list: &ListSexp, name: &str) -> savvy::Result<Option<usize>> {
    get(list, name)?
        .map(|x| NumericScalar::try_from(x)?.as_usize())
        .transpose()
}

/// `missing_codes`: NULL (none), TRUE (all) or a character vector of columns.
fn missing_codes(list: &ListSexp) -> savvy::Result<Option<MissingCodes>> {
    let Some(value) = get(list, "missing_codes")? else {
        return Ok(None);
    };
    if value.is_string() {
        let names = StringSexp::try_from(value)?
            .iter()
            .map(String::from)
            .collect();
        return Ok(Some(MissingCodes::Columns(names)));
    }
    Ok(bool::try_from(value)?.then_some(MissingCodes::All))
}

fn flag(list: &ListSexp, name: &str) -> savvy::Result<bool> {
    let value = get(list, name)?
        .ok_or_else(|| savvy::Error::new(format!("read option `{name}` can't be NULL")))?;
    bool::try_from(value)
}

#[cfg(test)]
mod tests {
    use super::encoding_for_label;

    #[test]
    fn encoding_labels_follow_whatwg() {
        let name = |label| encoding_for_label(label).map(|e| e.name());
        assert_eq!(name("latin1"), Some("windows-1252"));
        assert_eq!(name("GBK"), Some("GBK"));
        assert_eq!(name(" utf8 "), Some("UTF-8"));
        assert_eq!(name("klingon"), None);
    }

    #[test]
    fn only_ascii_compatible_encodings_are_accepted() {
        assert!(encoding_for_label("utf-16le").is_none());
        assert!(encoding_for_label("iso-2022-kr").is_none());
    }
}
