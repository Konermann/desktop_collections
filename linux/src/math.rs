//! Math functions for older Linux systems.
//!
//! glibc 2.43 and 2.44 contain new versions of these functions. If the program used them, it would
//! not start with an older glibc. So it brings its own, which the linker prefers.

macro_rules! provide {
    ($($name:ident($($argument:ident),+) -> $number:ty;)+) => {$(
        #[unsafe(no_mangle)]
        extern "C" fn $name($($argument: $number),+) -> $number {
            libm::$name($($argument),+)
        }
    )+};
}

provide! {
    cosh(x) -> f64;
    sinh(x) -> f64;
    acosf(x) -> f32;
    acoshf(x) -> f32;
    asinf(x) -> f32;
    atan2f(y, x) -> f32;
    coshf(x) -> f32;
    sinhf(x) -> f32;
}
