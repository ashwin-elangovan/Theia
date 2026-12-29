use crate::{error::NativeError, loader::LoadedImage};

pub fn encode(image: &LoadedImage, quality: u8, lossless: bool) -> Result<Vec<u8>, NativeError> {
    let encoder = webp::Encoder::from_rgba(
        image.pixels.as_raw(),
        image.pixels.width(),
        image.pixels.height(),
    );
    encoder
        .encode_simple(lossless, f32::from(quality))
        // Copy the bytes before the encoder's buffer is released by WebPFree.
        .map(|data| data.to_vec())
        .map_err(|error| NativeError::Compression(format!("WebP encoder: {error:?}")))
}
