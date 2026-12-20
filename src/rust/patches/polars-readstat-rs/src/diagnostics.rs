//! Warnings about problems a read worked around: the data read may differ
//! from what the file meant to hold.
//!
//! A read collects them in the [`Diagnostics`] it is given
//! ([`crate::ScanOptions::diagnostics`]), from whichever thread decodes the
//! data, and the caller takes them once the read is done
//! ([`Diagnostics::take`]). Without one, nothing is collected.

use std::collections::{BTreeMap, BTreeSet};
use std::sync::{Mutex, PoisonError};

/// The kinds of problems a read warns about.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
#[non_exhaustive]
pub enum WarningKind {
    /// A compressed SAS row records a length longer than a row. It was read
    /// as SAS reads such a row, up to the end of the row, but its values may
    /// be wrong. Located by its row in the file (1-based, rows SAS marked
    /// deleted not counted).
    CorruptRowLength,
}

impl WarningKind {
    /// The kind's name, for callers that report it, e.g. as a condition class.
    pub fn id(self) -> &'static str {
        match self {
            Self::CorruptRowLength => "corrupt_row_length",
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
        // A thread that panicked while holding the lock left the tallies
        // consistent (each update is a count and an insert), so keep them.
        let mut tallies = self.tallies.lock().unwrap_or_else(PoisonError::into_inner);
        let tally = tallies.entry(kind).or_default();
        tally.count += 1;
        tally.locations.insert(location);
        if tally.locations.len() > Self::MAX_LOCATIONS {
            tally.locations.pop_last();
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

#[cfg(test)]
mod tests {
    use super::{Diagnostics, WarningKind, WarningReport};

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
}
