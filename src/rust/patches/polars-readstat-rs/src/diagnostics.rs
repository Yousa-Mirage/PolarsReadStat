//! Warnings about problems a read worked around: the data read may differ
//! from what the file meant to hold.
//!
//! A read collects them in the [`Diagnostics`] it is given
//! ([`crate::ScanOptions::diagnostics`]), from whichever thread decodes the
//! data, and the caller takes them once the read is done
//! ([`Diagnostics::take`]). Without one, nothing is collected.

use std::collections::{BTreeMap, BTreeSet};
use std::sync::{Arc, Mutex, PoisonError};

/// The kinds of problems a read warns about, in the order they are reported:
/// the file's first, then its data's. Kinds with fields are reported apart
/// for each value of them, e.g. [`Self::InvalidText`] for each column.
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash)]
#[non_exhaustive]
pub enum WarningKind {
    /// A SAS file's encoding, `code` in its header, can't be decoded:
    /// `name` is the SAS encoding it is, `None` if the code isn't one.
    /// Its text was decoded as `decoded_as` (an `encoding_rs` name) instead.
    SasEncoding {
        code: u8,
        name: Option<&'static str>,
        decoded_as: &'static str,
    },
    /// A SAS column's name, format or label, or the file label, points past
    /// the file's column text blocks, and was read from the last one, as
    /// ReadStat does. Counted by text, located by column (1-based; the file
    /// label has none).
    ColumnTextOutOfRange,
    /// Blocks of a SAS format catalog that couldn't be read in full: their
    /// value labels are missing, or some of them. Counted by block.
    UnreadableCatalogBlocks,
    /// A compressed SAS row records a length longer than a row. It was read
    /// as SAS reads such a row, up to the end of the row, but its values may
    /// be wrong. Located by its row in the file (1-based, rows SAS marked
    /// deleted not counted).
    CorruptRowLength,
    /// Values of the column at `column` (0-based, in the file) named `name`
    /// had bytes that aren't valid in `encoding` (an `encoding_rs` name),
    /// each malformed sequence read as U+FFFD. Counted by value.
    InvalidText {
        column: usize,
        name: String,
        encoding: &'static str,
    },
}

impl WarningKind {
    /// The kind's name, for callers that report it, e.g. as a condition class.
    pub fn id(&self) -> &'static str {
        match self {
            Self::CorruptRowLength => "corrupt_row_length",
            Self::InvalidText { .. } => "invalid_text",
            Self::SasEncoding { .. } => "sas_encoding",
            Self::ColumnTextOutOfRange => "column_text_out_of_range",
            Self::UnreadableCatalogBlocks => "unreadable_catalog_blocks",
        }
    }

    /// The kind's fields as `(name, value)` text, for callers that report
    /// them; a column is 1-based here. A field that is `None` is left out.
    pub fn details(&self) -> Vec<(&'static str, String)> {
        match self {
            Self::InvalidText {
                column,
                name,
                encoding,
            } => vec![
                ("column", (column + 1).to_string()),
                ("name", name.clone()),
                ("encoding", (*encoding).to_string()),
            ],
            Self::SasEncoding {
                code,
                name,
                decoded_as,
            } => {
                let mut details = vec![("code", code.to_string())];
                if let Some(name) = name {
                    details.push(("name", (*name).to_string()));
                }
                details.push(("decoded_as", (*decoded_as).to_string()));
                details
            }
            Self::CorruptRowLength | Self::ColumnTextOutOfRange | Self::UnreadableCatalogBlocks => {
                Vec::new()
            }
        }
    }
}

/// Each kind of warning a read had: how often, and where first.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct WarningReport {
    pub kind: WarningKind,
    /// How many times it happened.
    pub count: usize,
    /// The first [`Diagnostics::MAX_LOCATIONS`] places it happened, in
    /// increasing order; what a place is depends on the kind.
    pub locations: Vec<usize>,
}

/// The warnings of a read, collected from any thread.
#[derive(Debug, Default)]
pub struct Diagnostics {
    tallies: Mutex<BTreeMap<WarningKind, Tally>>,
}

#[derive(Debug, Default)]
struct Tally {
    count: usize,
    locations: BTreeSet<usize>,
}

impl Diagnostics {
    /// The places kept per kind of warning. Only the first are kept, whatever
    /// order threads report them in, so reports don't depend on threading.
    pub const MAX_LOCATIONS: usize = 5;

    pub fn new() -> Self {
        Self::default()
    }

    /// Record a warning of `kind` at `location`.
    pub fn warn(&self, kind: WarningKind, location: usize) {
        self.record(kind, 1, std::iter::once(location));
    }

    /// Record `count` warnings of `kind` with no location.
    pub fn add(&self, kind: WarningKind, count: usize) {
        if count > 0 {
            self.record(kind, count, std::iter::empty());
        }
    }

    /// Record the warnings of `reports`, e.g. collected before this was
    /// given to a read.
    pub fn merge(&self, reports: Vec<WarningReport>) {
        for report in reports {
            self.record(report.kind, report.count, report.locations);
        }
    }

    fn record(&self, kind: WarningKind, count: usize, locations: impl IntoIterator<Item = usize>) {
        // A thread that panicked while holding the lock left the tallies
        // consistent (each update is a count and inserts), so keep them.
        let mut tallies = self.tallies.lock().unwrap_or_else(PoisonError::into_inner);
        let tally = tallies.entry(kind).or_default();
        tally.count += count;
        for location in locations {
            tally.locations.insert(location);
            if tally.locations.len() > Self::MAX_LOCATIONS {
                tally.locations.pop_last();
            }
        }
    }

    /// The warnings recorded so far, one report per kind in the order of
    /// [`WarningKind`], leaving none.
    pub fn take(&self) -> Vec<WarningReport> {
        let mut tallies = self.tallies.lock().unwrap_or_else(PoisonError::into_inner);
        std::mem::take(&mut *tallies)
            .into_iter()
            .map(|(kind, tally)| WarningReport {
                kind,
                count: tally.count,
                locations: tally.locations.into_iter().collect(),
            })
            .collect()
    }
}

/// Counts the values of one string column of a batch whose text had
/// malformed bytes, and reports them as [`WarningKind::InvalidText`] when
/// dropped, so a decoder reports however its batch ends.
#[derive(Debug)]
pub(crate) struct InvalidTextTally {
    /// `None` when the read collects no warnings: nothing to report.
    target: Option<(Arc<Diagnostics>, usize, String, &'static str)>,
    count: usize,
}

impl InvalidTextTally {
    /// A tally for the column at `column` (0-based, in the file) named
    /// `name`, decoded as `encoding`, reporting into `diagnostics`.
    pub(crate) fn new(
        diagnostics: Option<&Arc<Diagnostics>>,
        column: usize,
        name: &str,
        encoding: &'static encoding_rs::Encoding,
    ) -> Self {
        Self {
            target: diagnostics.map(|d| (Arc::clone(d), column, name.to_string(), encoding.name())),
            count: 0,
        }
    }

    /// Count a value if its text `had_errors`.
    #[inline]
    pub(crate) fn record(&mut self, had_errors: bool) {
        self.count += usize::from(had_errors);
    }
}

impl Drop for InvalidTextTally {
    fn drop(&mut self) {
        if self.count == 0 {
            return;
        }
        if let Some((diagnostics, column, name, encoding)) = self.target.take() {
            let kind = WarningKind::InvalidText {
                column,
                name,
                encoding,
            };
            diagnostics.add(kind, self.count);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{Diagnostics, InvalidTextTally, WarningKind, WarningReport};
    use std::sync::Arc;

    #[test]
    fn no_warnings_is_an_empty_report() {
        assert_eq!(Diagnostics::new().take(), Vec::new());
    }

    #[test]
    fn warnings_are_counted_with_their_first_locations_in_order() {
        let diagnostics = Diagnostics::new();
        for location in [9, 3, 7, 1, 8, 2, 5] {
            diagnostics.warn(WarningKind::CorruptRowLength, location);
        }
        assert_eq!(
            diagnostics.take(),
            vec![WarningReport {
                kind: WarningKind::CorruptRowLength,
                count: 7,
                locations: vec![1, 2, 3, 5, 7],
            }]
        );
    }

    #[test]
    fn take_leaves_no_warnings() {
        let diagnostics = Diagnostics::new();
        diagnostics.warn(WarningKind::CorruptRowLength, 1);
        diagnostics.take();
        assert_eq!(diagnostics.take(), Vec::new());
    }

    #[test]
    fn warnings_from_threads_are_all_counted_and_keep_the_first_locations() {
        let diagnostics = Diagnostics::new();
        std::thread::scope(|scope| {
            for thread in 0..4 {
                let diagnostics = &diagnostics;
                scope.spawn(move || {
                    for row in (thread..100).step_by(4) {
                        diagnostics.warn(WarningKind::CorruptRowLength, 100 - row);
                    }
                });
            }
        });
        assert_eq!(
            diagnostics.take(),
            vec![WarningReport {
                kind: WarningKind::CorruptRowLength,
                count: 100,
                locations: vec![1, 2, 3, 4, 5],
            }]
        );
    }

    #[test]
    fn counts_without_locations_add_up() {
        let diagnostics = Diagnostics::new();
        diagnostics.add(WarningKind::UnreadableCatalogBlocks, 2);
        diagnostics.add(WarningKind::UnreadableCatalogBlocks, 0);
        diagnostics.add(WarningKind::UnreadableCatalogBlocks, 3);
        assert_eq!(
            diagnostics.take(),
            vec![WarningReport {
                kind: WarningKind::UnreadableCatalogBlocks,
                count: 5,
                locations: Vec::new(),
            }]
        );
    }

    #[test]
    fn merged_reports_add_to_the_warnings_recorded() {
        let before = Diagnostics::new();
        for location in [4, 6, 8] {
            before.warn(WarningKind::ColumnTextOutOfRange, location);
        }
        let diagnostics = Diagnostics::new();
        for location in [1, 5, 7] {
            diagnostics.warn(WarningKind::ColumnTextOutOfRange, location);
        }
        diagnostics.merge(before.take());
        assert_eq!(
            diagnostics.take(),
            vec![WarningReport {
                kind: WarningKind::ColumnTextOutOfRange,
                count: 6,
                locations: vec![1, 4, 5, 6, 7],
            }]
        );
    }

    #[test]
    fn invalid_text_is_reported_by_column_when_the_tallies_are_dropped() {
        let diagnostics = Arc::new(Diagnostics::new());
        for (column, name, errors) in [
            (3, "b", [true, false, true]),
            (1, "a", [false, true, false]),
        ] {
            let mut tally =
                InvalidTextTally::new(Some(&diagnostics), column, name, encoding_rs::GBK);
            for had_errors in errors {
                tally.record(had_errors);
            }
        }
        let mut clean = InvalidTextTally::new(Some(&diagnostics), 0, "z", encoding_rs::GBK);
        clean.record(false);
        drop(clean);
        let report = |column: usize, name: &str, count| WarningReport {
            kind: WarningKind::InvalidText {
                column,
                name: name.to_string(),
                encoding: "GBK",
            },
            count,
            locations: Vec::new(),
        };
        assert_eq!(
            diagnostics.take(),
            vec![report(1, "a", 1), report(3, "b", 2)]
        );
    }
}
