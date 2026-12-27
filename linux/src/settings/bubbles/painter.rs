//! Draws clouds into a small picture, which the graphics card then enlarges. That is enough for soft
//! shapes, and takes about a millisecond.
use super::cloud::{Cloud, EDGE};
use super::geometry::Size;

pub const POINTS_PER_PIXEL: f32 = 3.0;

/// How visible a cloud is at one pixel, and in which color.
#[derive(Clone, Copy)]
struct Mix {
    /// The sum of all colors, weighted with how visible each one is there.
    color: [f32; 3],
    /// The sum of the weights.
    weight: f32,
    /// How much of the background still shines through.
    clear: f32,
}

const NOTHING: Mix = Mix {
    color: [0.0; 3],
    weight: 0.0,
    clear: 1.0,
};

pub struct Painter {
    width: usize,
    height: usize,
    depths: Vec<f32>,
    pixels: Vec<Mix>,
}

/// Blue, green, red and opacity of every pixel. Around the clouds is one transparent pixel on each
/// side, because the graphics card would otherwise mix in whatever it keeps next to the picture.
pub struct Picture {
    pub width: usize,
    pub height: usize,
    pub bytes: Vec<u8>,
}

impl Painter {
    pub fn new(size: Size) -> Self {
        let pixels = |length: f64| (length as f32 / POINTS_PER_PIXEL).ceil().max(1.0) as usize;
        let (width, height) = (pixels(size.width), pixels(size.height));
        Self {
            width,
            height,
            depths: vec![0.0; width],
            pixels: vec![NOTHING; width * height],
        }
    }

    /// Where clouds overlap, their colors mix evenly, no matter which one comes first.
    pub fn picture(&mut self, clouds: &[Cloud]) -> Picture {
        self.pixels.fill(NOTHING);
        for cloud in clouds {
            if cloud.strength + cloud.rim > 0.0 {
                self.add(cloud);
            }
        }
        let (width, height) = (self.width + 2, self.height + 2);
        let mut bytes = vec![0; width * height * 4];
        for (row, pixels) in self.pixels.chunks_exact(self.width).enumerate() {
            let start = ((row + 1) * width + 1) * 4;
            let line = &mut bytes[start..start + self.width * 4];
            let (line, _) = line.as_chunks_mut::<4>();
            for (mix, bytes) in pixels.iter().zip(line) {
                if mix.weight > 0.0 {
                    let [red, green, blue] = mix.color.map(|part| part / mix.weight);
                    let parts = [blue, green, red, 1.0 - mix.clear];
                    *bytes = parts.map(|part| (part * 255.0 + 0.5) as u8);
                }
            }
        }
        Picture {
            width,
            height,
            bytes,
        }
    }

    fn add(&mut self, cloud: &Cloud) {
        // A cloud can also be beside the picture.
        let pixels = |start: f64, end: f64, count: usize| {
            let pixel = |place: f64| (place as f32 / POINTS_PER_PIXEL) as usize;
            let first = pixel(start).min(count);
            first..(pixel(end) + 1).clamp(first, count)
        };
        let frame = cloud.frame();
        let columns = pixels(frame.x, frame.right(), self.width);
        let depths = &mut self.depths[..columns.len()];
        let middle = |pixel: usize| (pixel as f32 + 0.5) * POINTS_PER_PIXEL;
        for row in pixels(frame.y, frame.bottom(), self.height) {
            cloud.measure(depths, middle(columns.start), POINTS_PER_PIXEL, middle(row));
            let line = &mut self.pixels[row * self.width..][columns.clone()];
            for (depth, pixel) in depths.iter().zip(line) {
                if *depth <= -EDGE {
                    continue;
                }
                let t = ((depth + EDGE) / (2.0 * EDGE)).min(1.0);
                let visible = t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
                let inside = (depth - 2.0).max(0.0) / 16.0;
                let strength = cloud.strength + cloud.rim / (1.0 + inside * inside);
                let weight = visible * strength.min(1.0);
                for (sum, part) in pixel.color.iter_mut().zip(cloud.color) {
                    *sum += part * weight;
                }
                pixel.weight += weight;
                pixel.clear *= 1.0 - weight;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::super::cloud::Waves;
    use super::super::geometry::Point;
    use super::super::layout::Disc;
    use super::*;

    fn cloud(x: f64, color: [f32; 3]) -> Cloud {
        let mut cloud = Cloud::default();
        cloud.color = color;
        cloud.strength = 0.5;
        let disc = Disc {
            center: Point::new(x, 60.0),
            radius: 40.0,
        };
        cloud.add(disc, Waves::new(1.0, 2.0));
        cloud
    }

    #[test]
    fn overlapping_colors_mix_evenly() {
        let mut painter = Painter::new(Size::new(200.0, 119.0));
        let (red, blue) = (cloud(80.0, [1.0, 0.0, 0.0]), cloud(120.0, [0.0, 0.0, 1.0]));
        let picture = painter.picture(&[red, blue]);
        assert_eq!((picture.width, picture.height), (67 + 2, 40 + 2));
        let pixel = |x: usize| {
            let start = ((60 / 3 + 1) * picture.width + x / 3 + 1) * 4;
            &picture.bytes[start..start + 4]
        };
        assert_eq!(pixel(66), [0, 0, 255, 128]);
        assert_eq!(pixel(135), [255, 0, 0, 128]);
        assert_eq!(pixel(100), [128, 0, 128, 191]);
        assert_eq!(pixel(9), [0, 0, 0, 0]);
        let edge = picture
            .bytes
            .chunks_exact(picture.width * 4)
            .next()
            .unwrap();
        assert!(edge.iter().all(|byte| *byte == 0));
    }

    #[test]
    fn a_cloud_can_be_beside_the_picture() {
        // For a moment, while somebody drags it.
        let mut painter = Painter::new(Size::new(60.0, 40.0));
        for x in [-300.0, -30.0, 90.0, 900.0] {
            painter.picture(&[cloud(x, [1.0, 0.0, 0.0])]);
        }
    }
}
