use anyrender::ImageRenderer;
use anyrender_vello_cpu::VelloCpuImageRenderer;
use blitz_dom::DocumentConfig;
use blitz_html::HtmlDocument;
use blitz_traits::shell::{ColorScheme, Viewport};
use image::{codecs::png::PngEncoder, ExtendedColorType, ImageEncoder};

use crate::error::NativeError;

pub fn render(
    html: &str,
    width: u32,
    height: u32,
    scale: f64,
    full_page: bool,
) -> Result<Vec<u8>, NativeError> {
    if !scale.is_finite() || scale <= 0.0 {
        return Err(NativeError::Configuration("invalid device scale".into()));
    }
    // The request is in CSS pixels. The viewport and bitmap use physical pixels.
    let width = (f64::from(width) * scale).ceil() as u32;
    let height = (f64::from(height) * scale).ceil() as u32;
    validate_size(width, height)?;
    let config = DocumentConfig {
        viewport: Some(Viewport::new(
            width,
            height,
            scale as f32,
            ColorScheme::Light,
        )),
        ..Default::default()
    };
    let mut document = HtmlDocument::from_html(html, config);
    // Resolve styles and layout before reading geometry or painting the page.
    document.resolve(0.0);

    // Lay out the page at the requested viewport size, then grow the bitmap
    // to fit overflowing content without changing the layout.
    let (width, height) = if full_page {
        let layout = document.root_element().final_layout;
        (
            width.max(
                (f64::from(layout.content_size.width.max(layout.size.width)) * scale).ceil() as u32,
            ),
            height.max(
                (f64::from(layout.content_size.height.max(layout.size.height)) * scale).ceil()
                    as u32,
            ),
        )
    } else {
        (width, height)
    };
    validate_size(width, height)?;

    let mut renderer = VelloCpuImageRenderer::new(width, height);
    let mut pixels = Vec::new();
    renderer.render_to_vec(
        |scene| blitz_paint::paint_scene(scene, &document, scale, width, height),
        &mut pixels,
    );
    // Vello stores color already multiplied by alpha. Undo that multiplication
    // for partially transparent pixels because PNG stores color and alpha separately.
    for pixel in pixels.chunks_exact_mut(4) {
        let alpha = u32::from(pixel[3]);
        if alpha > 0 && alpha < 255 {
            for channel in &mut pixel[..3] {
                *channel = ((u32::from(*channel) * 255 + alpha / 2) / alpha).min(255) as u8;
            }
        }
    }
    let mut png = Vec::new();
    PngEncoder::new(&mut png)
        .write_image(&pixels, width, height, ExtendedColorType::Rgba8)
        .map_err(|error| NativeError::Compression(error.to_string()))?;
    Ok(png)
}

fn validate_size(width: u32, height: u32) -> Result<(), NativeError> {
    // Vello takes 16-bit dimensions. At four bytes per pixel, the area cap
    // also caps the raw RGBA buffer at 512 MiB.
    if width == 0
        || height == 0
        || width > u16::MAX.into()
        || height > u16::MAX.into()
        || u64::from(width) * u64::from(height) > 128 * 1024 * 1024
    {
        return Err(NativeError::Configuration(
            "Blitz screenshot dimensions exceed the renderer limits".into(),
        ));
    }
    Ok(())
}
