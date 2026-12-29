mod avif;
mod jpeg;
mod png;
mod webp;

use crate::error::NativeError;
use crate::loader::{self, Format};

pub struct Options {
    /// Use the detected input format when the caller leaves the output format unset.
    pub format: Option<Format>,
    /// Encoder quality on a 1 to 100 scale. PNG uses `compression_level`.
    pub quality: u8,
    /// Preset for the lossless PNG optimizer.
    pub compression_level: u8,
    pub strip_metadata: bool,
    /// Write JPEG in multiple scans so a viewer can show it while it downloads.
    pub progressive: bool,
    pub lossless: bool,
    /// Maximum output size in units of 1,024 bytes.
    pub target_size_kb: Option<u64>,
}

pub fn compress(bytes: &[u8], options: Options) -> Result<(Vec<u8>, Format), NativeError> {
    if !(1..=100).contains(&options.quality) || options.compression_level > 9 {
        return Err(NativeError::Configuration(
            "quality must be 1..100 and compression_level must be 0..9".into(),
        ));
    }

    // Decode once so a size-budget search can reuse the same pixels for every attempt.
    let image = loader::load(bytes, !options.strip_metadata)?;
    let format = options.format.unwrap_or(image.format);
    if options.lossless && matches!(format, Format::Jpeg | Format::Avif) {
        return Err(NativeError::Configuration(format!(
            "lossless encoding is unavailable for {}",
            format.name()
        )));
    }

    let output = match format {
        Format::Png => png::encode(&image, bytes, &options)?,
        _ => {
            let encode = |quality| match format {
                Format::Jpeg => jpeg::encode(&image, quality, options.progressive),
                Format::Webp => webp::encode(&image, quality, options.lossless),
                Format::Avif => avif::encode(&image, quality),
                Format::Png => unreachable!("PNG is encoded above"),
            };
            match options.target_size_kb {
                Some(target) if !options.lossless => fit_target(encode, target)?,
                _ => encode(options.quality)?,
            }
        }
    };
    // PNG and lossless WebP are encoded once, so enforce the byte budget here too.
    if let Some(target) = options.target_size_kb {
        if output.len() as u64 > target.saturating_mul(1024) {
            return Err(target_error(target));
        }
    }
    Ok((output, format))
}

fn fit_target(
    encode: impl Fn(u8) -> Result<Vec<u8>, NativeError>,
    target: u64,
) -> Result<Vec<u8>, NativeError> {
    let budget = target.saturating_mul(1024);
    // Try quality 95 first. Then use up to four binary-search probes, assuming
    // higher quality generally makes larger files. Keep the best encode found
    // within the budget and fall back to quality 20 if none of the probes fit.
    let maximum = encode(95)?;
    if maximum.len() as u64 <= budget {
        return Ok(maximum);
    }

    let (mut low, mut high) = (21, 94);
    let mut best = None;
    for _ in 0..4 {
        let quality = low + (high - low) / 2;
        let candidate = encode(quality)?;
        if candidate.len() as u64 <= budget {
            best = Some(candidate);
            low = quality + 1;
        } else {
            high = quality - 1;
        }
    }
    if best.is_none() {
        let minimum = encode(20)?;
        if minimum.len() as u64 <= budget {
            best = Some(minimum);
        }
    }
    best.ok_or_else(|| target_error(target))
}

fn target_error(target: u64) -> NativeError {
    NativeError::Compression(format!("could not fit the image within {target} KiB"))
}

fn encode_error(error: impl std::fmt::Display) -> NativeError {
    NativeError::Compression(error.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn target_search_keeps_a_fitting_quality() {
        let bytes = fit_target(|quality| Ok(vec![quality; quality as usize * 16]), 1).unwrap();
        assert!(bytes.len() <= 1024);
        assert!(bytes[0] >= 60);
    }

    #[test]
    fn target_search_reports_an_impossible_budget() {
        assert!(fit_target(|_| Ok(vec![0; 2000]), 1).is_err());
    }
}
