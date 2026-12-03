/// Fixed-width decimal digit accumulator, `N` digits total.
pub(crate) struct DigitInput<const N: usize> {
    pub(crate) digits: [u8; N],
    pub(crate) len: usize,
}

impl<const N: usize> DigitInput<N> {
    pub(crate) const fn new() -> Self {
        DigitInput {
            digits: [0; N],
            len: 0,
        }
    }
    pub(crate) fn clear(&mut self) {
        self.len = 0;
    }
    pub(crate) fn push(&mut self, digit: u8) {
        if self.len < N {
            self.digits[self.len] = digit;
            self.len += 1;
        }
    }
    /// Decimal value of only the digits entered so far (no zero-padding).
    /// For a 6-digit input with len=3 and digits [4,3,9,…], returns 439.
    pub(crate) fn entered_value(&self) -> u32 {
        self.digits[..self.len]
            .iter()
            .fold(0u32, |acc, &d| acc * 10 + d as u32)
    }
}
