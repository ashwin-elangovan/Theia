//! Ruby bindings for the image and rendering routines. Convert Ruby arguments to
//! owned Rust data before releasing the global VM lock (GVL), then build Ruby
//! results after Ruby reacquires the lock.

mod compare;
mod compress;
mod error;
mod gvl;
mod loader;
mod mask;
#[cfg(feature = "blitz")]
mod render;

use magnus::{function, prelude::*, Error, RArray, RString, Ruby, Symbol};

fn version() -> Result<&'static str, Error> {
    gvl::without_gvl(|| Ok(env!("CARGO_PKG_VERSION"))).map_err(error::into_ruby)
}

fn owned_bytes(string: RString) -> Vec<u8> {
    // Take a snapshot while the GVL protects the Ruby string. Other Ruby threads
    // can modify the original string while the worker reads this independent copy.
    unsafe { string.as_slice() }.to_vec()
}

// ImageCompress receives [encoded_bytes, output_format].
#[allow(clippy::too_many_arguments)]
fn encode(
    input: RString,
    format: Option<Symbol>,
    quality: u8,
    compression_level: u8,
    strip_metadata: bool,
    progressive: bool,
    lossless: bool,
    target_size_kb: Option<u64>,
) -> Result<RArray, Error> {
    let format = format
        .map(|value| loader::Format::parse(&value.name()?).map_err(error::into_ruby))
        .transpose()?;
    let bytes = owned_bytes(input);
    let options = compress::Options {
        format,
        quality,
        compression_level,
        strip_metadata,
        progressive,
        lossless,
        target_size_kb,
    };
    let (output, format) =
        gvl::without_gvl(move || compress::compress(&bytes, options)).map_err(error::into_ruby)?;
    let result = RArray::with_capacity(2);
    result.push(RString::from_slice(&output))?;
    result.push(Symbol::new(format.name()))?;
    Ok(result)
}

fn diff(
    left: RString,
    right: RString,
    algorithm: Symbol,
    threshold: f64,
    strategy: Symbol,
    regions: RArray,
    diff_options: RArray,
) -> Result<RArray, Error> {
    use compare::Algorithm;
    use error::NativeError;
    use loader::MismatchStrategy;

    let algorithm = match algorithm.name()?.as_ref() {
        "ssim" => Algorithm::Ssim,
        "ciede2000" => Algorithm::Ciede2000,
        "pixel" => Algorithm::Pixel,
        "phash" => Algorithm::Phash,
        name => {
            return Err(error::into_ruby(NativeError::Configuration(format!(
                "unknown algorithm: {name}"
            ))))
        }
    };
    let mismatch_strategy = match strategy.name()?.as_ref() {
        "fail" => MismatchStrategy::Fail,
        "pad" => MismatchStrategy::Pad,
        "resize" => MismatchStrategy::Resize,
        name => {
            return Err(error::into_ruby(NativeError::Configuration(format!(
                "unknown mismatch strategy: {name}"
            ))))
        }
    };
    // ImageCompare passes each mask as [x, y, width, height] and the display
    // options as [generate_diff, include_aa, [red, green, blue]].
    let regions = (0..regions.len())
        .map(|index| {
            let region: RArray = regions.entry(index as isize)?;
            Ok(mask::Rect {
                x: region.entry(0)?,
                y: region.entry(1)?,
                width: region.entry(2)?,
                height: region.entry(3)?,
            })
        })
        .collect::<Result<_, Error>>()?;
    let color: RArray = diff_options.entry(2)?;
    let options = compare::Options {
        algorithm,
        threshold,
        mismatch_strategy,
        regions,
        generate_diff: diff_options.entry(0)?,
        include_aa: diff_options.entry(1)?,
        diff_color: [color.entry(0)?, color.entry(1)?, color.entry(2)?],
    };

    let (left, right) = (owned_bytes(left), owned_bytes(right));
    let output = gvl::without_gvl(move || compare::compare(&left, &right, options))
        .map_err(error::into_ruby)?;
    // ImageCompare unpacks [passed, score, mismatches, total_pixels, diff_bytes].
    let result = RArray::with_capacity(5);
    result.push(output.passed)?;
    result.push(output.score)?;
    result.push(output.mismatched_pixels)?;
    result.push(output.total_pixels)?;
    result.push(output.diff.map(|bytes| RString::from_slice(&bytes)))?;
    Ok(result)
}

// Screenshot uses [width, height, format] to interpret the driver's encoded bytes.
fn dimensions(input: RString) -> Result<RArray, Error> {
    let bytes = owned_bytes(input);
    let (width, height, format) =
        gvl::without_gvl(move || loader::dimensions(&bytes)).map_err(error::into_ruby)?;
    let result = RArray::with_capacity(3);
    result.push(width)?;
    result.push(height)?;
    result.push(Symbol::new(format.name()))?;
    Ok(result)
}

#[cfg(feature = "blitz")]
fn render_html(
    input: String,
    width: u32,
    height: u32,
    scale: f64,
    full_page: bool,
) -> Result<RString, Error> {
    let bytes = gvl::without_gvl(move || render::render(&input, width, height, scale, full_page))
        .map_err(error::into_ruby)?;
    Ok(RString::from_slice(&bytes))
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    let theia = ruby.define_module("Theia")?;
    let native = theia.define_module("Native")?;
    native.define_singleton_method("dimensions", function!(dimensions, 1))?;
    #[cfg(feature = "blitz")]
    native.define_singleton_method("render_html", function!(render_html, 5))?;
    native.define_singleton_method("version", function!(version, 0))?;
    native.define_singleton_method("compress", function!(encode, 8))?;
    native.define_singleton_method("compare", function!(diff, 7))?;
    Ok(())
}
