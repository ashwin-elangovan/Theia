use magnus::{eval, Error, ExceptionClass};
use thiserror::Error;

#[derive(Debug, Error)]
pub enum NativeError {
    #[error("native operation was interrupted or failed")]
    Worker,
    #[error("{0}")]
    ImageLoad(String),
    #[error("image dimensions differ: {0}x{1} and {2}x{3}")]
    Dimensions(u32, u32, u32, u32),
    #[error("unsupported image format: {0}")]
    Format(String),
    #[error("{0}")]
    Configuration(String),
    #[error("{0}")]
    Compression(String),
}

/// Resolve the exception classes defined in `lib/theia/errors.rb`. Call after
/// the worker returns and Ruby holds the VM lock, since `eval` uses Ruby's API.
pub fn into_ruby(error: NativeError) -> Error {
    let name = match error {
        NativeError::Worker => "Error",
        NativeError::ImageLoad(_) => "ImageLoadError",
        NativeError::Dimensions(..) => "DimensionMismatchError",
        NativeError::Format(_) => "UnsupportedFormatError",
        NativeError::Configuration(_) => "ConfigurationError",
        NativeError::Compression(_) => "CompressionError",
    };
    match eval::<ExceptionClass>(&format!("::Theia::{name}")) {
        Ok(class) => Error::new(class, error.to_string()),
        Err(error) => error,
    }
}
