//! Turning Rust errors into R errors.

use std::fmt::Display;

pub trait ResultExt<T> {
    /// Convert the error into an R error carrying its message.
    fn r_err(self) -> savvy::Result<T>;
}

impl<T, E: Display> ResultExt<T> for Result<T, E> {
    fn r_err(self) -> savvy::Result<T> {
        self.map_err(|e| savvy::Error::new(e.to_string()))
    }
}
