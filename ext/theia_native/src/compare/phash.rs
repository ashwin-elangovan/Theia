use super::{luminance, Pair};
use crate::{error::NativeError, loader};
use fast_image_resize::PixelType;
use image::RgbaImage;
use rustdct::DctPlanner;

const SIZE: usize = 32;

pub fn compare(pair: &Pair) -> Result<f64, NativeError> {
    if pair.total == 0 {
        return Ok(1.0);
    }
    let (left, right) = rayon::join(
        || hash(&pair.left, &pair.mask),
        || hash(&pair.right, &pair.mask),
    );
    // XOR marks coefficients that fell on different sides of their image's median.
    // Normalize the number of differing bits by the 64-bit storage width.
    Ok(1.0 - f64::from((left? ^ right?).count_ones()) / 64.0)
}

fn hash(image: &RgbaImage, mask: &[bool]) -> Result<u64, NativeError> {
    // Fill masked positions with the same gray value in both images so their
    // original content cannot affect the hash when the image is resized.
    let gray: Vec<_> = image
        .as_raw()
        .chunks_exact(4)
        .zip(mask)
        .map(|(pixel, &masked)| {
            if masked {
                0
            } else {
                luminance(pixel).round() as u8
            }
        })
        .collect();
    // A fixed 32x32 grid gives the transform the same frequency bins for each image.
    let resized = loader::resize(
        &gray,
        image.width(),
        image.height(),
        SIZE as u32,
        SIZE as u32,
        PixelType::U8,
    )?;
    let mut data: Vec<_> = resized.into_iter().map(f64::from).collect();
    let mut planner = DctPlanner::new();
    let dct = planner.plan_dct2(SIZE);
    for row in data.chunks_exact_mut(SIZE) {
        dct.process_dct2(row);
    }
    // The 2D cosine transform needs both row and column passes. Only the first
    // eight columns contribute to the low-frequency block we use.
    for x in 0..8 {
        let mut column: Vec<_> = (0..SIZE).map(|y| data[y * SIZE + x]).collect();
        dct.process_dct2(&mut column);
        for y in 0..8 {
            data[y * SIZE + x] = column[y];
        }
    }
    // Slow changes in brightness capture the overall layout. Skip the DC term,
    // which holds the average brightness, and encode 63 coefficients as bits.
    let coefficients: Vec<_> = data
        .chunks_exact(SIZE)
        .take(8)
        .flat_map(|row| &row[..8])
        .skip(1)
        .copied()
        .collect();
    let mut sorted = coefficients.clone();
    sorted.sort_unstable_by(f64::total_cmp);
    let median = sorted[sorted.len() / 2];
    // Set one bit per coefficient above the median. Use the original spatial
    // frequency order so the same bit describes the same feature in both images.
    Ok(coefficients
        .iter()
        .enumerate()
        .fold(0, |value, (index, &coefficient)| {
            value | (u64::from(coefficient > median) << index)
        }))
}
