//! Trivial multiplication for the workspace member of the lint-test fixture.

/// Return the product of two integers.
pub fn multiply(a: i32, b: i32) -> i32 {
    a * b
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn multiply_positive() {
        assert_eq!(multiply(2, 3), 6);
    }
}
