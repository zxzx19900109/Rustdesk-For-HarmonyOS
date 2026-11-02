// HarmonyOS backend. A store-distributable OHOS build is a controller only: the OS sandbox
// grants an app neither screen capture nor input injection, so there is nothing here to
// implement. But `scrap`'s platform-neutral code -- `Frame`, `convert_to_yuv`, the vpx/aom
// encoders, the bitrate presets -- is written against the *types* a backend supplies, so this
// module provides those types with no way to actually produce a frame. `Capturer::frame` fails
// rather than pretending; the host side is gated out separately.
use crate::{Frame, Pixfmt, TraitCapturer, TraitPixelBuffer};
use lazy_static::lazy_static;
use std::sync::Mutex;
use std::{io, time::Duration};

lazy_static! {
    pub(crate) static ref SCREEN_SIZE: Mutex<(u16, u16, u16)> = Mutex::new((0, 0, 0)); // (width, height, scale)
}

pub struct Capturer {
    display: Display,
}

impl Capturer {
    pub fn new(display: Display) -> io::Result<Capturer> {
        Ok(Capturer { display })
    }

    pub fn width(&self) -> usize {
        self.display.width()
    }

    pub fn height(&self) -> usize {
        self.display.height()
    }
}

impl TraitCapturer for Capturer {
    fn frame<'a>(&'a mut self, _timeout: Duration) -> io::Result<Frame<'a>> {
        Err(io::Error::new(
            io::ErrorKind::Unsupported,
            "HarmonyOS does not allow an app to capture the screen",
        ))
    }
}

pub struct PixelBuffer<'a> {
    data: &'a [u8],
    width: usize,
    height: usize,
    stride: Vec<usize>,
}

impl<'a> PixelBuffer<'a> {
    pub fn new(data: &'a [u8], width: usize, height: usize) -> Self {
        let stride0 = data.len() / height;
        let mut stride = Vec::new();
        stride.push(stride0);
        PixelBuffer {
            data,
            width,
            height,
            stride,
        }
    }
}

impl<'a> TraitPixelBuffer for PixelBuffer<'a> {
    fn data(&self) -> &[u8] {
        self.data
    }

    fn width(&self) -> usize {
        self.width
    }

    fn height(&self) -> usize {
        self.height
    }

    fn stride(&self) -> Vec<usize> {
        self.stride.clone()
    }

    fn pixfmt(&self) -> Pixfmt {
        Pixfmt::RGBA
    }
}

pub struct Display {
    default: bool,
    rect: Rect,
}

#[derive(Copy, Clone, Debug, Hash, Eq, PartialEq)]
struct Rect {
    pub x: i16,
    pub y: i16,
    pub w: u16,
    pub h: u16,
}

impl Display {
    pub fn primary() -> io::Result<Display> {
        let size = SCREEN_SIZE.lock().unwrap().clone();
        Ok(Display {
            default: true,
            rect: Rect {
                x: 0,
                y: 0,
                w: size.0,
                h: size.1,
            },
        })
    }

    pub fn all() -> io::Result<Vec<Display>> {
        Ok(vec![Display::primary()?])
    }

    pub fn width(&self) -> usize {
        self.rect.w as usize
    }

    pub fn height(&self) -> usize {
        self.rect.h as usize
    }

    pub fn origin(&self) -> (i32, i32) {
        let r = self.rect;
        (r.x as _, r.y as _)
    }

    pub fn is_online(&self) -> bool {
        false
    }

    pub fn is_primary(&self) -> bool {
        self.default
    }

    pub fn name(&self) -> String {
        "HarmonyOS".into()
    }

    pub fn refresh_size() {}

    // Android shrinks the captured screen and returns a `scale`, so the bitrate preset has to be
    // multiplied back up. OHOS never captures, so nothing is ever shrunk and the factor is 1.
    pub fn fix_quality() -> u16 {
        1
    }
}

pub fn is_start() -> Option<bool> {
    Some(false)
}
