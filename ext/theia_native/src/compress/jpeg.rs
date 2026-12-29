use super::encode_error;
use crate::error::NativeError;
use crate::loader::LoadedImage;
use jpeg_encoder::{ColorType, Encoder};
use rayon::prelude::*;

pub fn encode(image: &LoadedImage, quality: u8, progressive: bool) -> Result<Vec<u8>, NativeError> {
    // JPEG stores dimensions as 16-bit values. Reject oversized input before
    // allocating the RGB buffer or passing dimensions to the encoder.
    let width = u16::try_from(image.pixels.width()).map_err(encode_error)?;
    let height = u16::try_from(image.pixels.height()).map_err(encode_error)?;
    // JPEG has no alpha channel. Blend against white and add 127 to round the
    // integer division by 255 to the nearest channel value.
    let rgb: Vec<_> = image
        .pixels
        .as_raw()
        .par_chunks_exact(4)
        .flat_map_iter(|p| {
            let alpha = u16::from(p[3]);
            [p[0], p[1], p[2]]
                .map(|v| ((u16::from(v) * alpha + 255 * (255 - alpha) + 127) / 255) as u8)
        })
        .collect();

    let mut bytes = Vec::new();
    let mut encoder = Encoder::new(&mut bytes, quality);
    encoder.set_progressive(progressive);
    if let Some(icc) = &image.metadata.icc {
        encoder.add_icc_profile(icc).map_err(encode_error)?;
    }
    if let Some(exif) = &image.metadata.exif {
        // APP1 expects the Exif identifier before the metadata bytes.
        let mut payload = b"Exif\0\0".to_vec();
        payload.extend(exif);
        encoder.add_app_segment(1, &payload).map_err(encode_error)?;
    }
    encoder
        .encode(&rgb, width, height, ColorType::Rgb)
        .map_err(encode_error)?;
    Ok(bytes)
}
