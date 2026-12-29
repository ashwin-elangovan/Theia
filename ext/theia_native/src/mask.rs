pub struct Rect {
    pub x: i64,
    pub y: i64,
    pub width: i64,
    pub height: i64,
}

/// Mark pixels to ignore, one flag per pixel in row-major order.
pub fn mask(width: u32, height: u32, regions: &[Rect]) -> Vec<bool> {
    let stride = width as usize;
    let mut masked = vec![false; stride * height as usize];
    let clip = |position: i64, limit: u32| position.clamp(0, i64::from(limit)) as usize;

    for rect in regions {
        // Clip both ends of each half-open range so masks may extend past the image.
        // Saturating addition avoids overflow for rectangles with extreme coordinates.
        let x0 = clip(rect.x, width);
        let x1 = clip(rect.x.saturating_add(rect.width), width);
        let y0 = clip(rect.y, height);
        let y1 = clip(rect.y.saturating_add(rect.height), height);
        if x0 < x1 {
            // Filling the same flag again is harmless when ignore regions overlap.
            for y in y0..y1 {
                masked[y * stride + x0..y * stride + x1].fill(true);
            }
        }
    }

    masked
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_region_is_clipped_to_the_image() {
        let regions = [Rect {
            x: -1,
            y: 1,
            width: 3,
            height: 20,
        }];
        assert_eq!(
            mask(3, 2, &regions),
            [false, false, false, true, true, false]
        );
    }
}
