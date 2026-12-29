use super::{luminance, Pair, PixelResult};
use rayon::prelude::*;

const RADIUS: usize = 5;
const KERNEL_SIZE: usize = 2 * RADIUS + 1;

/// Average local agreement in brightness, contrast, and structure. Also flag
/// individual windows below the threshold so they can be shown in the preview.
pub fn compare(pair: &Pair, threshold: f64) -> (f64, Vec<PixelResult>) {
    if pair.total == 0 || pair.left == pair.right {
        return (1.0, vec![PixelResult::Same; pair.mask.len()]);
    }
    let width = pair.left.width() as usize;
    let height = pair.left.height() as usize;
    // SSIM uses an 11x11 Gaussian window with a standard deviation of 1.5 pixels.
    // A horizontal pass followed by a vertical pass applies the same weights.
    let kernel: [f64; KERNEL_SIZE] = std::array::from_fn(|index| {
        let distance = index as f64 - RADIUS as f64;
        (-distance * distance / (2.0 * 1.5 * 1.5)).exp()
    });
    // Carry the sample weight, brightnesses, squares, and product through both
    // passes. A masked pixel has zero weight, even in its neighbors' windows.
    let samples: Vec<_> = pair
        .left
        .as_raw()
        .par_chunks_exact(4)
        .zip(pair.right.as_raw().par_chunks_exact(4))
        .zip(&pair.mask)
        .map(|((left, right), &masked)| {
            if masked {
                [0.0; 6]
            } else {
                let (a, b) = (luminance(left), luminance(right));
                [1.0, a, b, a * a, b * b, a * b]
            }
        })
        .collect();
    let horizontal: Vec<_> = (0..samples.len())
        .into_par_iter()
        .map(|i| {
            let (x, row) = (i % width, i / width * width);
            weighted(&kernel, |offset| {
                &samples[row + coordinate(x, offset, width)]
            })
        })
        .collect();
    drop(samples);

    let (sum, flags) = (0..horizontal.len())
        .into_par_iter()
        .map(|i| {
            if pair.mask[i] {
                return (0.0, PixelResult::Same);
            }
            let (x, y) = (i % width, i / width);
            let moments = weighted(&kernel, |offset| {
                &horizontal[coordinate(y, offset, height) * width + x]
            });
            let local = similarity(moments);
            let flag = if local < threshold {
                PixelResult::Different(1.0 - local)
            } else {
                PixelResult::Same
            };
            (local, flag)
        })
        .unzip::<_, _, Vec<_>, Vec<_>>();
    // Use a stable summation order so thresholds behave consistently across thread counts.
    (sum.into_iter().sum::<f64>() / pair.total as f64, flags)
}

fn coordinate(position: usize, offset: usize, length: usize) -> usize {
    // Extend the edge pixel when the Gaussian window reaches outside the image.
    (position + offset).saturating_sub(RADIUS).min(length - 1)
}

fn weighted<'a>(
    kernel: &[f64; KERNEL_SIZE],
    get_sample: impl Fn(usize) -> &'a [f64; 6],
) -> [f64; 6] {
    let mut sum = [0.0; 6];
    for (offset, &weight) in kernel.iter().enumerate() {
        for (total, &value) in sum.iter_mut().zip(get_sample(offset)) {
            *total += weight * value;
        }
    }
    sum
}

fn similarity([weight, a, b, aa, bb, ab]: [f64; 6]) -> f64 {
    // SSIM's (0.01 * 255)^2 and (0.03 * 255)^2 keep the brightness and
    // contrast terms well-defined for dark or flat windows.
    const C1: f64 = 6.5025;
    const C2: f64 = 58.5225;
    // Divide by the remaining weight to recover the means and moments after masking.
    let (a, b) = (a / weight, b / weight);
    // Variance is the mean of the squares minus the square of the mean.
    // Roundoff can make the difference slightly negative in a flat window.
    let var_a = (aa / weight - a * a).max(0.0);
    let var_b = (bb / weight - b * b).max(0.0);
    // Covariance records whether brightness changes in both windows move together.
    let covariance = ab / weight - a * b;
    let score = (2.0 * a * b + C1) * (2.0 * covariance + C2)
        / ((a * a + b * b + C1) * (var_a + var_b + C2));
    // Snap tiny rounding errors near 1.0 to an exact match for strict comparisons.
    if (1.0 - score).abs() < 1e-10 {
        1.0
    } else {
        score.clamp(0.0, 1.0)
    }
}
