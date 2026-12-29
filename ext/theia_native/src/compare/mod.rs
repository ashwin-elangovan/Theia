//! Decode and align both images first so each algorithm sees the same pixel grid.
//! Score the unmasked pixels on that grid, then render a PNG preview on request.

mod ciede2000;
mod phash;
mod pixel;
mod ssim;

use crate::error::NativeError;
use crate::loader::{self, MismatchStrategy};
use crate::mask::{self, Rect};
use image::{codecs::png::PngEncoder, ExtendedColorType, ImageEncoder, RgbaImage};
use rayon::prelude::*;

/// Comparison algorithms use different units for their thresholds.
#[derive(Clone, Copy)]
pub enum Algorithm {
    /// Minimum structural similarity on a scale of 0 to 1.
    Ssim,
    /// Maximum per-pixel CIEDE2000 color difference in Delta E units.
    Ciede2000,
    /// Per-pixel YIQ distance tolerance on a scale of 0 to 1.
    Pixel,
    /// Minimum similarity between the two perceptual hashes on a scale of 0 to 1.
    Phash,
}

pub struct Options {
    pub algorithm: Algorithm,
    pub threshold: f64,
    pub mismatch_strategy: MismatchStrategy,
    pub regions: Vec<Rect>,
    pub include_aa: bool,
    pub generate_diff: bool,
    pub diff_color: [u8; 3],
}

pub struct Output {
    /// Image similarity on a scale of 0 to 1.
    pub score: f64,
    pub passed: bool,
    /// Pixels flagged as different. pHash returns `None` because it scores the pair as a whole.
    pub mismatched_pixels: Option<usize>,
    /// Number of pixel positions outside the ignore regions, including anti-aliased pixels.
    pub total_pixels: usize,
    pub diff: Option<Vec<u8>>,
}

/// Two equally sized RGBA images with a shared row-major ignore mask.
pub struct Pair {
    pub left: RgbaImage,
    pub right: RgbaImage,
    pub mask: Vec<bool>,
    pub total: usize,
}

#[derive(Clone, Copy)]
enum PixelResult {
    Same,
    /// Use the value as the opacity of the highlight in the diff preview.
    Different(f64),
    Antialiased,
}

pub fn compare(left: &[u8], right: &[u8], options: Options) -> Result<Output, NativeError> {
    let (left, right) = rayon::join(|| loader::load(left, false), || loader::load(right, false));
    let (left, right) = loader::align(left?.pixels, right?.pixels, options.mismatch_strategy)?;
    let mask = mask::mask(left.width(), left.height(), &options.regions);
    let total = mask.iter().filter(|masked| !**masked).count();
    let pair = Pair {
        left,
        right,
        mask,
        total,
    };
    let (score, flags) = match options.algorithm {
        Algorithm::Ssim => {
            let (score, flags) = ssim::compare(&pair, options.threshold);
            (score, Some(flags))
        }
        Algorithm::Ciede2000 => (0.0, Some(ciede2000::compare(&pair, options.threshold))),
        Algorithm::Pixel => (
            0.0,
            Some(pixel::compare(&pair, options.threshold, options.include_aa)),
        ),
        Algorithm::Phash => (phash::compare(&pair)?, None),
    };
    let mismatched_pixels = flags.as_ref().map(|flags| {
        flags
            .par_iter()
            .filter(|flag| matches!(flag, PixelResult::Different(_)))
            .count()
    });
    // SSIM and pHash set a minimum score for the image. Pixel and CIEDE2000
    // set a tolerance per pixel and pass when every included pixel meets it.
    let (score, passed) = match options.algorithm {
        Algorithm::Ssim | Algorithm::Phash => (score, score >= options.threshold),
        Algorithm::Pixel | Algorithm::Ciede2000 => {
            let different = mismatched_pixels.unwrap_or_default();
            let score = if total == 0 {
                // A fully masked image has no eligible differences and passes with a perfect score.
                1.0
            } else {
                // For these algorithms the score is the fraction of pixels
                // that stayed within tolerance or qualified for the AA exemption.
                1.0 - different as f64 / total as f64
            };
            (score, different == 0)
        }
    };
    let diff = if options.generate_diff {
        Some(diff_image(&pair, flags.as_deref(), options.diff_color)?)
    } else {
        None
    };

    Ok(Output {
        score,
        passed,
        mismatched_pixels,
        total_pixels: total,
        diff,
    })
}

fn diff_image(
    pair: &Pair,
    flags: Option<&[PixelResult]>,
    color: [u8; 3],
) -> Result<Vec<u8>, NativeError> {
    let bytes: Vec<u8> = pair
        .left
        .as_raw()
        .par_chunks_exact(4)
        .zip(pair.right.as_raw().par_chunks_exact(4))
        .enumerate()
        .flat_map_iter(|(index, (left, right))| {
            // Dim the baseline so the preview shows context behind the highlights.
            let gray = (luminance(left) * 0.4).round() as u8;
            let flag = match flags {
                Some(flags) => flags[index],
                // pHash gives a single score for the image pair. The preview
                // marks raw RGBA changes when there are no per-pixel results.
                None if !pair.mask[index] && left != right => PixelResult::Different(1.0),
                None => PixelResult::Same,
            };
            let [r, g, b] = match flag {
                PixelResult::Same => [gray; 3],
                PixelResult::Antialiased => [255, 255, 0],
                PixelResult::Different(intensity) => color.map(|channel| {
                    (f64::from(channel) * intensity + f64::from(gray) * (1.0 - intensity)).round()
                        as u8
                }),
            };
            [r, g, b, 255]
        })
        .collect();
    let mut png = Vec::new();
    PngEncoder::new(&mut png)
        .write_image(
            &bytes,
            pair.left.width(),
            pair.left.height(),
            ExtendedColorType::Rgba8,
        )
        .map_err(|error| NativeError::ImageLoad(error.to_string()))?;
    Ok(png)
}

fn visible(pixel: &[u8]) -> [f64; 3] {
    // Compare each pixel as if it were composited over white. RGB values stored
    // under a fully transparent pixel then contribute zero to the difference.
    let alpha = f64::from(pixel[3]) / 255.0;
    [pixel[0], pixel[1], pixel[2]].map(|channel| f64::from(channel) * alpha + 255.0 * (1.0 - alpha))
}

fn luminance(pixel: &[u8]) -> f64 {
    let [r, g, b] = visible(pixel);
    // Use the rounded BT.601 luma weights wherever the algorithm needs a single
    // brightness value. The pixel metric uses its own YIQ transform for color differences.
    0.299 * r + 0.587 * g + 0.114 * b
}

#[cfg(test)]
mod tests {
    use super::*;

    fn png(rgba: [u8; 4]) -> Vec<u8> {
        let mut png = Vec::new();
        PngEncoder::new(&mut png)
            .write_image(&rgba, 1, 1, ExtendedColorType::Rgba8)
            .unwrap();
        png
    }

    #[test]
    fn perceptual_color_tolerance_accepts_a_small_change() {
        let baseline = png([120, 120, 120, 255]);
        let current = png([121, 120, 120, 255]);
        let options = |algorithm, threshold| Options {
            algorithm,
            threshold,
            mismatch_strategy: MismatchStrategy::Fail,
            regions: vec![],
            include_aa: false,
            generate_diff: true,
            diff_color: [255, 0, 128],
        };
        let result = compare(&baseline, &current, options(Algorithm::Pixel, 0.0)).unwrap();
        assert_eq!(result.mismatched_pixels, Some(1));
        assert!(!result.passed);
        assert!(result.diff.unwrap().starts_with(b"\x89PNG"));

        let perceptual = options(Algorithm::Ciede2000, 2.3);
        let result = compare(&baseline, &current, perceptual).unwrap();
        assert_eq!(result.mismatched_pixels, Some(0));
        assert!(result.passed);
    }
}
