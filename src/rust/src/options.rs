//! Read options passed from R.

use std::path::Path;
use std::sync::Arc;

use polars_readstat_rs::{CatalogMap, ReadStatFormat, ScanOptions, read_sas7bcat};
use savvy::{ListSexp, NumericScalar, Sexp, StringSexp};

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
}

const NAMES: [&str; 8] = [
    "columns",
    "skip",
    "n_max",
    "threads",
    "value_labels",
    "empty_string_as_null",
    "user_na",
    "catalog_file",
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
            catalog_file: get(&list, "catalog_file")?
                .map(|x| <&str>::try_from(x).map(String::from))
                .transpose()?,
        };
        Ok(options)
    }
}

impl ReadOptions {
    pub fn scan_options(&self) -> savvy::Result<ScanOptions> {
        Ok(ScanOptions {
            threads: self.threads,
            value_labels_as_strings: Some(self.value_labels),
            missing_string_as_null: Some(self.empty_string_as_null),
            // Rows come out in file order whatever the number of threads.
            preserve_order: Some(true),
            keep_user_missing: self.user_na,
            sas_catalog: read_catalog(self.catalog_file.as_deref())?.map(Arc::new),
            ..ScanOptions::default()
        })
    }
}

/// The SAS format catalog at `path`, if one is given.
pub fn read_catalog(path: Option<&str>) -> savvy::Result<Option<CatalogMap>> {
    path.map(|path| {
        read_sas7bcat(Path::new(path))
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

fn count(list: &ListSexp, name: &str) -> savvy::Result<Option<usize>> {
    get(list, name)?
        .map(|x| NumericScalar::try_from(x)?.as_usize())
        .transpose()
}

fn flag(list: &ListSexp, name: &str) -> savvy::Result<bool> {
    let value = get(list, name)?
        .ok_or_else(|| savvy::Error::new(format!("read option `{name}` can't be NULL")))?;
    bool::try_from(value)
}
