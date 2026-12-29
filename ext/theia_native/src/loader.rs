use crate::error::NativeError;
use image::{DynamicImage, ImageDecoder, ImageFormat, ImageReader, RgbaImage};
use std::io::Cursor;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Format {
    Png,
    Jpeg,
    Webp,
    Avif,
}

impl Format {
    pub fn name(self) -> &'static str {
        match self {
            Self::Png => "png",
            Self::Jpeg => "jpeg",
            Self::Webp => "webp",
            Self::Avif => "avif",
        }
    }

    pub fn parse(name: &str) -> Result<Self, NativeError> {
        match name {
            "png" => Ok(Self::Png),
            "jpeg" | "jpg" => Ok(Self::Jpeg),
            "webp" => Ok(Self::Webp),
            "avif" => Ok(Self::Avif),
            _ => Err(NativeError::Format(name.to_owned())),
        }
    }
}

#[derive(Default)]
pub struct Metadata {
    pub icc: Option<Vec<u8>>,
    pub exif: Option<Vec<u8>>,
}

/// Decoded pixels in a common 8-bit RGBA layout, with source format and optional
/// metadata kept separately for encoders that can preserve them.
pub struct LoadedImage {
    pub pixels: RgbaImage,
    pub format: Format,
    pub metadata: Metadata,
}

fn detect_format(bytes: &[u8]) -> Result<Format, NativeError> {
    // The input might come from memory or have a misleading filename. Inspect the file signature.
    match image::guess_format(bytes).map_err(load_error)? {
        ImageFormat::Png => Ok(Format::Png),
        ImageFormat::Jpeg => Ok(Format::Jpeg),
        ImageFormat::WebP => Ok(Format::Webp),
        ImageFormat::Avif => Ok(Format::Avif),
        other => Err(NativeError::Format(format!("{other:?}"))),
    }
}

fn reader(bytes: &[u8]) -> Result<ImageReader<Cursor<&[u8]>>, NativeError> {
    ImageReader::new(Cursor::new(bytes))
        .with_guessed_format()
        .map_err(load_error)
}

pub fn dimensions(bytes: &[u8]) -> Result<(u32, u32, Format), NativeError> {
    let format = detect_format(bytes)?;
    // Use the header-only dimensions API when available. The AVIF path
    // gets dimensions from the decoded frame.
    let (width, height) = if format == Format::Avif {
        decode_avif(bytes)?.dimensions()
    } else {
        reader(bytes)?.into_dimensions().map_err(load_error)?
    };
    Ok((width, height, format))
}

pub fn load(bytes: &[u8], read_metadata: bool) -> Result<LoadedImage, NativeError> {
    let format = detect_format(bytes)?;

    if format == Format::Avif {
        return Ok(LoadedImage {
            pixels: decode_avif(bytes)?,
            format,
            metadata: Metadata::default(),
        });
    }

    let mut decoder = reader(bytes)?.into_decoder().map_err(load_error)?;
    let metadata = if read_metadata {
        Metadata {
            icc: decoder.icc_profile().map_err(load_error)?,
            exif: decoder.exif_metadata().map_err(load_error)?,
        }
    } else {
        Metadata::default()
    };
    let pixels = DynamicImage::from_decoder(decoder)
        .map_err(load_error)?
        .into_rgba8();
    Ok(LoadedImage {
        pixels,
        format,
        metadata,
    })
}

fn decode_avif(bytes: &[u8]) -> Result<RgbaImage, NativeError> {
    use avif_decode::{Decoder, Image};

    let decoded = Decoder::from_avif(bytes)
        .and_then(Decoder::to_image)
        .map_err(load_error)?;
    // Normalize the decoder's 16-bit samples to the shared 8-bit RGBA buffer.
    let samples = |value: u16| (value >> 8) as u8;

    macro_rules! rgba {
        ($image:expr, $map:expr) => {{
            let image = $image;
            let bytes = image.pixels().flat_map($map).collect();
            RgbaImage::from_raw(image.width() as u32, image.height() as u32, bytes)
                .ok_or_else(|| NativeError::ImageLoad("invalid AVIF dimensions".into()))
        }};
    }

    match decoded {
        Image::Rgb8(image) => rgba!(image, |p| [p.r, p.g, p.b, 255]),
        Image::Rgba8(image) => rgba!(image, |p| [p.r, p.g, p.b, p.a]),
        Image::Rgb16(image) => rgba!(image, |p| [samples(p.r), samples(p.g), samples(p.b), 255]),
        Image::Rgba16(image) => rgba!(image, |p| [
            samples(p.r),
            samples(p.g),
            samples(p.b),
            samples(p.a)
        ]),
        Image::Gray8(image) => rgba!(image, |p| {
            let value = p.value();
            [value, value, value, 255]
        }),
        Image::Gray16(image) => rgba!(image, |p| {
            let value = samples(p.value());
            [value, value, value, 255]
        }),
    }
}

fn load_error(error: impl std::fmt::Display) -> NativeError {
    NativeError::ImageLoad(error.to_string())
}

#[derive(Clone, Copy)]
pub enum MismatchStrategy {
    Fail,
    Pad,
    Resize,
}

pub fn align(
    left: RgbaImage,
    right: RgbaImage,
    strategy: MismatchStrategy,
) -> Result<(RgbaImage, RgbaImage), NativeError> {
    if left.dimensions() == right.dimensions() {
        return Ok((left, right));
    }
    let (width, height) = left.dimensions();
    let (right_width, right_height) = right.dimensions();
    match strategy {
        MismatchStrategy::Fail => Err(NativeError::Dimensions(
            width,
            height,
            right_width,
            right_height,
        )),
        MismatchStrategy::Pad => {
            // Keep both images at their original scale and anchor their top-left
            // pixels to the same spot. New space is transparent.
            let width = width.max(right_width);
            let height = height.max(right_height);
            let extend = |source: &RgbaImage| {
                let mut canvas = RgbaImage::new(width, height);
                image::imageops::replace(&mut canvas, source, 0, 0);
                canvas
            };
            // The widest and tallest inputs can be different images, so their
            // combined canvas can be much larger than either input alone.
            if u64::from(width) * u64::from(height) > 128 * 1024 * 1024 {
                return Err(NativeError::ImageLoad(
                    "padded image exceeds the pixel limit".into(),
                ));
            }
            Ok((extend(&left), extend(&right)))
        }
        MismatchStrategy::Resize => {
            // Keep the baseline's pixel grid for both the diff and mask coordinates.
            let output = resize(
                right.as_raw(),
                right_width,
                right_height,
                width,
                height,
                fast_image_resize::PixelType::U8x4,
            )?;
            let output = RgbaImage::from_raw(width, height, output)
                .ok_or_else(|| NativeError::ImageLoad("invalid resized image dimensions".into()))?;
            Ok((left, output))
        }
    }
}

pub fn resize(
    bytes: &[u8],
    width: u32,
    height: u32,
    to_width: u32,
    to_height: u32,
    pixel_type: fast_image_resize::PixelType,
) -> Result<Vec<u8>, NativeError> {
    use fast_image_resize::{
        images::{Image, ImageRef},
        FilterType, ResizeAlg, ResizeOptions, Resizer,
    };

    let source = ImageRef::new(width, height, bytes, pixel_type).map_err(load_error)?;
    let mut output = Image::new(to_width, to_height, pixel_type);
    // The resizer's default alpha handling premultiplies RGBA for filtering and
    // converts back on output, keeping hidden colors out of transparent edges.
    let options = ResizeOptions::new().resize_alg(ResizeAlg::Convolution(FilterType::Lanczos3));
    Resizer::new()
        .resize(&source, &mut output, &options)
        .map_err(load_error)?;
    Ok(output.into_vec())
}
