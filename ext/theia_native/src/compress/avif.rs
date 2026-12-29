use super::encode_error;
use crate::{error::NativeError, loader::LoadedImage};
use ravif::{Encoder, Img};
use rgb::FromSlice;

pub fn encode(image: &LoadedImage, quality: u8) -> Result<Vec<u8>, NativeError> {
    Encoder::new()
        .with_quality(f32::from(quality))
        .with_alpha_quality(f32::from(quality))
        .with_speed(6)
        .encode_rgba(Img::new(
            image.pixels.as_raw().as_rgba(),
            image.pixels.width() as usize,
            image.pixels.height() as usize,
        ))
        .map(|encoded| encoded.avif_file)
        .map_err(encode_error)
}
