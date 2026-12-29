use super::{luminance, visible, Pair, PixelResult};
use image::RgbaImage;
use rayon::prelude::*;

pub fn compare(pair: &Pair, threshold: f64, include_aa: bool) -> Vec<PixelResult> {
    // 35,215 is the rounded maximum squared YIQ distance for two 8-bit RGB pixels.
    // Square the normalized tolerance because distance() returns a squared distance.
    let max_delta = 35215.0 * threshold * threshold;
    pair.left
        .as_raw()
        .par_chunks_exact(4)
        .zip(pair.right.as_raw().par_chunks_exact(4))
        .enumerate()
        .map(|(index, (left, right))| {
            // Only inspect the surrounding pixels once a change exceeds the tolerance.
            if pair.mask[index] || left == right || distance(left, right) <= max_delta {
                return PixelResult::Same;
            }
            let width = pair.left.width() as usize;
            let (x, y) = ((index % width) as u32, (index / width) as u32);
            if !include_aa
                && (antialiased(&pair.left, &pair.right, &pair.mask, x, y)
                    || antialiased(&pair.right, &pair.left, &pair.mask, x, y))
            {
                PixelResult::Antialiased
            } else {
                PixelResult::Different(1.0)
            }
        })
        .collect()
}

fn distance(left: &[u8], right: &[u8]) -> f64 {
    let [r1, g1, b1] = visible(left);
    let [r2, g2, b2] = visible(right);
    // Transform the signed channel differences after compositing both pixels.
    let (r, g, b) = (r1 - r2, g1 - g2, b1 - b2);
    // Use the YIQ transform from Kotsarenko and Ramos (2010). Y is luma
    // (perceived brightness), while I and Q describe two axes of color difference.
    let y = 0.29889531 * r + 0.58662247 * g + 0.11448223 * b;
    let i = 0.59597799 * r - 0.27417610 * g - 0.32180189 * b;
    let q = 0.21147017 * r - 0.52261711 * g + 0.31114694 * b;
    // The metric weights luma most and squares each component so changes in
    // opposite directions still contribute to the distance.
    0.5053 * y * y + 0.299 * i * i + 0.1957 * q * q
}

fn neighbors(image: &RgbaImage, x: u32, y: u32) -> impl Iterator<Item = (u32, u32)> + '_ {
    (y.saturating_sub(1)..=y.saturating_add(1).min(image.height() - 1)).flat_map(move |row| {
        (x.saturating_sub(1)..=x.saturating_add(1).min(image.width() - 1))
            .filter_map(move |column| ((column, row) != (x, y)).then_some((column, row)))
    })
}

fn masked(image: &RgbaImage, mask: &[bool], x: u32, y: u32) -> bool {
    mask[y as usize * image.width() as usize + x as usize]
}

fn antialiased(image: &RgbaImage, other: &RgbaImage, mask: &[bool], x: u32, y: u32) -> bool {
    let center = luminance(&image.get_pixel(x, y).0);
    let (mut darkest, mut brightest) = (None, None);
    let (mut min_delta, mut max_delta) = (0.0, 0.0);
    let mut equal = 0;

    for (nx, ny) in neighbors(image, x, y).filter(|&(nx, ny)| !masked(image, mask, nx, ny)) {
        let delta = luminance(&image.get_pixel(nx, ny).0) - center;
        if delta == 0.0 {
            equal += 1;
        } else if delta < min_delta {
            (min_delta, darkest) = (delta, Some((nx, ny)));
        } else if delta > max_delta {
            (max_delta, brightest) = (delta, Some((nx, ny)));
        }
    }

    // A smoothed edge has a mix of lighter and darker neighbors. Require one
    // extreme to sit in a flat patch in both images before ignoring the change.
    equal < 3
        && darkest.is_some()
        && brightest.is_some()
        && [darkest, brightest]
            .into_iter()
            .flatten()
            .any(|(x, y)| on_flat_region(image, mask, x, y) && on_flat_region(other, mask, x, y))
}

fn on_flat_region(image: &RgbaImage, mask: &[bool], x: u32, y: u32) -> bool {
    let center = image.get_pixel(x, y);
    // Three identical neighbors are enough to treat this position as part of a solid patch.
    neighbors(image, x, y)
        .filter(|&(nx, ny)| !masked(image, mask, nx, ny) && image.get_pixel(nx, ny) == center)
        .take(3)
        .count()
        == 3
}
