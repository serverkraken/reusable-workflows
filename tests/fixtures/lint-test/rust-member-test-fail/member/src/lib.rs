//! Member crate with a red test.

/// Return one.
pub fn one() -> i32 {
    1
}

#[cfg(test)]
mod tests {
    #[test]
    fn red() {
        assert_eq!(1, 2);
    }
}
