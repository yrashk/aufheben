// Adapted from hegeldev/hegel d5c3c738, frontends/rust. MIT, see LICENSE.
use super::{Generator, TestCase, label_from_name};
use std::marker::PhantomData;

/// Trait bound for integer types usable with [`integers()`].
pub trait Integer: Copy + Ord {
    /// The minimum value of this type.
    const MIN: Self;
    /// The maximum value of this type.
    const MAX: Self;
    /// This value as an `i64`, when it fits.
    #[doc(hidden)]
    fn to_i64_checked(self) -> Option<i64>;
    /// This value's two's-complement little-endian encoding, sign-extended
    /// to 17 bytes (wide enough for any `i128` or `u128`).
    #[doc(hidden)]
    fn to_le17(self) -> [u8; 17];
    /// Decode a 17-byte sign-extended two's-complement little-endian
    /// encoding. The value is guaranteed by the caller to be in this type's
    /// range.
    #[doc(hidden)]
    fn from_le17(bytes: [u8; 17]) -> Self;
    /// Convert from an `i64` guaranteed by the caller to be in this type's
    /// range.
    #[doc(hidden)]
    fn from_i64(v: i64) -> Self;
}

macro_rules! impl_signed_integer_type {
    ($($t:ty),*) => { $(
        impl Integer for $t {
            const MIN: Self = <$t>::MIN;
            const MAX: Self = <$t>::MAX;
            fn to_i64_checked(self) -> Option<i64> {
                i64::try_from(self).ok()
            }
            fn to_le17(self) -> [u8; 17] {
                let v = self as i128;
                let fill = if v < 0 { 0xFF } else { 0x00 };
                let mut bytes = [fill; 17];
                bytes[..16].copy_from_slice(&v.to_le_bytes());
                bytes
            }
            fn from_le17(bytes: [u8; 17]) -> Self {
                i128::from_le_bytes(bytes[..16].try_into().unwrap()) as $t
            }
            fn from_i64(v: i64) -> Self {
                v as $t
            }
        }
    )* };
}

macro_rules! impl_unsigned_integer_type {
    ($($t:ty),*) => { $(
        impl Integer for $t {
            const MIN: Self = <$t>::MIN;
            const MAX: Self = <$t>::MAX;
            fn to_i64_checked(self) -> Option<i64> {
                i64::try_from(self).ok()
            }
            fn to_le17(self) -> [u8; 17] {
                let v = self as u128;
                let mut bytes = [0u8; 17];
                bytes[..16].copy_from_slice(&v.to_le_bytes());
                bytes
            }
            fn from_le17(bytes: [u8; 17]) -> Self {
                u128::from_le_bytes(bytes[..16].try_into().unwrap()) as $t
            }
            fn from_i64(v: i64) -> Self {
                v as $t
            }
        }
    )* };
}

impl_signed_integer_type!(i8, i16, i32, i64, i128, isize);
impl_unsigned_integer_type!(u8, u16, u32, u64, u128, usize);

/// Generator for integer values. Created by [`integers()`].
///
/// Bounds default to the type's full range.
pub struct IntegerGenerator<T> {
    min: Option<T>,
    max: Option<T>,
    label: u64,
    _phantom: PhantomData<T>,
}

impl<T> IntegerGenerator<T> {
    /// Set the minimum value (inclusive).
    pub fn min_value(mut self, min_value: T) -> Self {
        self.min = Some(min_value);
        self
    }

    /// Set the maximum value (inclusive).
    pub fn max_value(mut self, max_value: T) -> Self {
        self.max = Some(max_value);
        self
    }
}

impl<T: Integer> Generator<T> for IntegerGenerator<T> {
    fn label(&self) -> u64 {
        self.label
    }

    fn do_draw(&self, tc: &TestCase) -> T {
        let min = self.min.unwrap_or(T::MIN);
        let max = self.max.unwrap_or(T::MAX);
        if min > max {
            panic!("Cannot have max_value < min_value");
        }
        match (min.to_i64_checked(), max.to_i64_checked()) {
            (Some(lo), Some(hi)) => T::from_i64(tc.generate_integer_i64(lo, hi)),
            _ => T::from_le17(tc.generate_integer_le17(&min.to_le17(), &max.to_le17())),
        }
    }
}

/// Generate integers of type `T`.
///
/// Bounds default to the full range of `T`. Use the builder methods `min_value`
/// and `max_value` to constrain the range. See [`IntegerGenerator`] for more
/// details.
///
/// `T` is any of Rust's primitive integer types, up to `i128` and `u128`.
/// The engine can generate integers of any width, but the standard library
/// has no wider integer type, so there is no generator for wider integers.
pub fn integers<T: Integer>() -> IntegerGenerator<T> {
    IntegerGenerator {
        min: None,
        max: None,
        label: label_from_name(std::any::type_name::<IntegerGenerator<T>>()),
        _phantom: PhantomData,
    }
}
