use super::{visible, Pair, PixelResult};
use palette::{color_difference::Ciede2000, IntoColor, Lab, Srgb};
use rayon::prelude::*;

fn lab(pixel: &[u8]) -> Lab<palette::white_point::D65, f64> {
    let [r, g, b] = visible(pixel).map(|c| c / 255.0);
    Srgb::new(r, g, b).into_color()
}

pub fn compare(pair: &Pair, threshold: f64) -> Vec<PixelResult> {
    pair.left
        .as_raw()
        .par_chunks_exact(4)
        .zip(pair.right.as_raw().par_chunks_exact(4))
        .zip(&pair.mask)
        .map(|((left, right), &masked)| {
            if masked || left == right {
                return PixelResult::Same;
            }
            let difference = lab(left).difference(lab(right));
            if difference > threshold {
                PixelResult::Different((difference / 20.0).min(1.0))
            } else {
                PixelResult::Same
            }
        })
        .collect()
}
