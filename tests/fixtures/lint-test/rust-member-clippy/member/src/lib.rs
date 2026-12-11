//! Member crate with a clippy::needless_return finding.

/// Return one.
pub fn f() -> i32 {
    return 1;
}
