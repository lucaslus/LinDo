use std::convert::Infallible;
use std::fmt;
use std::sync::{Mutex as StdMutex, MutexGuard, TryLockError};

/// Poison-immune wrapper around `std::sync::Mutex`.
///
/// If a thread ever panics while holding a lock, subsequent callers recover the inner guard
/// instead of cascading into `PoisonError` panics across FFI / JNI / N-API boundaries.
pub struct SafeMutex<T>(StdMutex<T>);

impl<T> SafeMutex<T> {
    #[inline]
    pub const fn new(value: T) -> Self {
        Self(StdMutex::new(value))
    }

    #[inline]
    pub fn lock(&self) -> Result<MutexGuard<'_, T>, Infallible> {
        Ok(self.0.lock().unwrap_or_else(|e| e.into_inner()))
    }

    #[inline]
    pub fn try_lock(&self) -> Result<MutexGuard<'_, T>, ()> {
        match self.0.try_lock() {
            Ok(guard) => Ok(guard),
            Err(TryLockError::Poisoned(e)) => Ok(e.into_inner()),
            Err(TryLockError::WouldBlock) => Err(()),
        }
    }
}

impl<T: Default> Default for SafeMutex<T> {
    #[inline]
    fn default() -> Self {
        Self::new(T::default())
    }
}

impl<T: fmt::Debug> fmt::Debug for SafeMutex<T> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        self.0.fmt(f)
    }
}
