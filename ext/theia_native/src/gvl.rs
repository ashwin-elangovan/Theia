use crate::error::NativeError;
use std::ffi::c_void;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::ptr;

struct Work<F, T> {
    // The C callback takes this closure once and writes its result back here.
    function: Option<F>,
    result: Option<Result<T, NativeError>>,
}

unsafe extern "C" fn run<F, T>(data: *mut c_void) -> *mut c_void
where
    F: FnOnce() -> Result<T, NativeError>,
{
    // Ruby calls this synchronously with the pointer passed by without_gvl.
    let work = unsafe { &mut *data.cast::<Work<F, T>>() };
    // Convert a Rust panic into a worker error so it cannot unwind through Ruby's C API.
    work.result = Some(
        catch_unwind(AssertUnwindSafe(|| {
            let function = work.function.take().ok_or(NativeError::Worker)?;
            function()
        }))
        .unwrap_or(Err(NativeError::Worker)),
    );
    // The typed result lives in Work, so the callback has no pointer to return to Ruby.
    ptr::null_mut()
}

/// Run native work while Ruby threads can continue. The closure and the result
/// use Rust-owned data and the closure leaves Ruby API calls to its caller.
pub fn without_gvl<F, T>(function: F) -> Result<T, NativeError>
where
    F: FnOnce() -> Result<T, NativeError> + Send,
    T: Send,
{
    let mut work = Work {
        function: Some(function),
        result: None,
    };
    // Only owned Rust values enter this callback. No Ruby API calls may occur there.
    // The callback writes its result into work before Ruby returns to this stack frame.
    // Avoid a Ruby non-local exit crossing the Rust frame on a pending interrupt.
    unsafe {
        rb_sys::rb_thread_call_without_gvl2(
            Some(run::<F, T>),
            (&mut work as *mut Work<F, T>).cast(),
            None,
            ptr::null_mut(),
        );
    }
    // Ruby can skip the callback when an interrupt is already pending.
    work.result.unwrap_or(Err(NativeError::Worker))
}
