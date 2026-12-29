use super::{encode_error, Options};
use crate::error::NativeError;
use crate::loader::{Format, LoadedImage};
use oxipng::{BitDepth, ColorType, RawImage, StripChunks};

pub fn encode(
    image: &LoadedImage,
    source: &[u8],
    options: &Options,
) -> Result<Vec<u8>, NativeError> {
    let mut png_options = oxipng::Options::from_preset(options.compression_level);
    if options.strip_metadata {
        // Emit the stripped PNG even when the optimizer finds no size savings.
        png_options.strip = StripChunks::Safe;
        png_options.force = true;
    }
    if image.format == Format::Png {
        // Optimize the original PNG so it needn't round-trip through 8-bit RGBA.
        return oxipng::optimize_from_memory(source, &png_options).map_err(encode_error);
    }

    // For conversions into PNG, start from decoded RGBA and attach any metadata
    // the loader retained for the encoder.
    let mut png = RawImage::new(
        image.pixels.width(),
        image.pixels.height(),
        ColorType::RGBA,
        BitDepth::Eight,
        image.pixels.as_raw().clone(),
    )
    .map_err(encode_error)?;
    if let Some(profile) = &image.metadata.icc {
        png.add_icc_profile(profile);
    }
    if let Some(exif) = &image.metadata.exif {
        png.add_png_chunk(*b"eXIf", exif.clone());
    }
    png.create_optimized_png(&png_options).map_err(encode_error)
}
