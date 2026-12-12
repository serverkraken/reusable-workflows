//! Clean library; the clippy finding lives in the test module only.

/// Return the sum of two integers.
pub fn add(a: i64, b: i64) -> i64 {
    a + b
}

#[cfg(test)]
mod tests {
    use super::*;

    fn helper() -> i64 {
        return add(1, 1);
    }

    #[test]
    fn add_works() {
        assert_eq!(helper(), 2);
    }
}
