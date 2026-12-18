//! backend/spectrum.py. WASAPI render loopback only. Keep one rolling window.
use crate::win;
use std::{
    f64::consts::PI,
    sync::mpsc::Receiver,
    time::{Duration, Instant},
};
use windows::{
    core::Result,
    Win32::{Media::Audio::*, System::Com::*},
};
const N: usize = 2048;

struct Spectrum {
    samples: Vec<f64>,
    window: Vec<f64>,
    order: Vec<usize>,
    roots: Vec<(f64, f64)>,
    ranges: [(usize, usize); 64],
    peak: f64,
    data: Vec<(f64, f64)>,
}
impl Spectrum {
    fn new(rate: u32) -> Self {
        let rate = rate as f64;
        let hi = 12000f64.min(rate / 2.);
        let edge = |i: usize| {
            (40. * (hi / 40.).powf(i as f64 / 64.) * N as f64 / rate)
                .round_ties_even()
                .max(1.) as usize
        };
        let mut roots = vec![(0., 0.); N];
        for k in 0..11 {
            let h = 1 << k;
            for j in 0..h {
                let (sin, cos) = (-PI * j as f64 / h as f64).sin_cos();
                roots[h + j] = (cos, sin)
            }
        }
        Self {
            samples: vec![0.; N],
            window: (0..N)
                .map(|i| 0.5 - 0.5 * (2. * PI * i as f64 / (N - 1) as f64).cos())
                .collect(),
            order: (0..N)
                .map(|i| i.reverse_bits() >> (usize::BITS - 11))
                .collect(),
            roots,
            ranges: std::array::from_fn(|i| (edge(i), edge(i + 1).max(edge(i) + 1))),
            peak: 0.,
            data: vec![(0., 0.); N],
        }
    }
    fn push(&mut self, count: usize) -> &mut [f64] {
        let n = count.min(N);
        self.samples.copy_within(n.., 0);
        &mut self.samples[N - n..]
    }
    fn levels(&mut self) -> [u8; 64] {
        for (v, &i) in self.data.iter_mut().zip(&self.order) {
            *v = (self.samples[i] * self.window[i], 0.)
        }
        for k in 0..11 {
            let h = 1 << k;
            for row in self.data.chunks_exact_mut(2 * h) {
                for j in 0..h {
                    let (a, b) = row[j];
                    let (c, d) = row[j + h];
                    let (x, y) = self.roots[h + j];
                    let (u, v) = (c * x - d * y, c * y + d * x);
                    row[j] = (a + u, b + v);
                    row[j + h] = (a - u, b - v);
                }
            }
        }
        let bands = self.ranges.map(|(a, b)| {
            self.data[a..b]
                .iter()
                .map(|(r, i)| r.hypot(*i))
                .fold(0., f64::max)
        });
        self.peak = bands.iter().copied().fold(self.peak * 0.99, f64::max);
        if self.peak <= 0. {
            return [0; 64];
        }
        bands.map(|v| (120. * v / self.peak).round_ties_even().min(100.) as u8)
    }
}
pub(crate) struct Mix {
    tag: u32,
    width: usize,
    stride: usize,
    rate: u32,
}
impl Mix {
    pub(crate) unsafe fn read(p: *const WAVEFORMATEX) -> Option<Self> {
        let f = *p;
        let tag = if f.wFormatTag == 0xfffe && f.cbSize >= 22 {
            (*p.cast::<WAVEFORMATEXTENSIBLE>()).SubFormat.data1
        } else {
            f.wFormatTag as u32
        };
        let width = f.wBitsPerSample as usize / 8;
        let stride = f.nBlockAlign as usize;
        if !matches!((tag, f.wBitsPerSample), (3, 32) | (1, 16) | (1, 32))
            || stride == 0
            || stride != width * f.nChannels as usize
            || f.nSamplesPerSec < 8000
        {
            return None;
        }
        Some(Self {
            tag,
            width,
            stride,
            rate: f.nSamplesPerSec,
        })
    }
    pub(crate) fn pcm(&self) -> (&'static str, u32, usize, usize) {
        let format = match (self.tag, self.width) {
            (3, _) => "f32le",
            (_, 2) => "s16le",
            _ => "s32le",
        };
        (format, self.rate, self.stride / self.width, self.stride)
    }
    fn sample(&self, x: &[u8]) -> f64 {
        if self.width == 2 {
            return i16::from_le_bytes([x[0], x[1]]) as f64;
        }
        let b = [x[0], x[1], x[2], x[3]];
        if self.tag == 3 {
            f32::from_le_bytes(b) as f64
        } else {
            i32::from_le_bytes(b) as f64
        }
    }
    unsafe fn packets(&self, c: &IAudioCaptureClient, fft: &mut Spectrum) -> Result<bool> {
        let mut received = false;
        while c.GetNextPacketSize()? > 0 {
            let (mut p, mut count, mut flags) = (std::ptr::null_mut(), 0, 0);
            c.GetBuffer(&mut p, &mut count, &mut flags, None, None)?;
            let dst = fft.push(count as usize);
            if p.is_null() || flags & AUDCLNT_BUFFERFLAGS_SILENT.0 as u32 != 0 {
                dst.fill(0.)
            } else {
                let bytes =
                    std::slice::from_raw_parts(p.cast_const(), count as usize * self.stride);
                let skip = bytes.len() - dst.len() * self.stride;
                for (sample, row) in dst.iter_mut().zip(bytes[skip..].chunks_exact(self.stride)) {
                    let left = self.sample(row);
                    *sample = if self.stride == self.width {
                        left
                    } else {
                        (left + self.sample(&row[self.width..])) / 2.
                    };
                    received |= *sample != 0.;
                }
            }
            c.ReleaseBuffer(count)?;
            if count == 0 {
                break;
            }
        }
        Ok(received)
    }
}
pub fn watch(stop: Receiver<()>, fps: i32, publish: impl Fn([u8; 64])) -> Result<()> {
    let _apt = win::Apartment::mta();
    unsafe {
        let devices: IMMDeviceEnumerator =
            CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_INPROC_SERVER)?;
        let client: IAudioClient = devices
            .GetDefaultAudioEndpoint(eRender, eMultimedia)?
            .Activate(CLSCTX_ALL, None)?;
        let fmt = client.GetMixFormat()?;
        let mix = Mix::read(fmt);
        let init = mix.as_ref().map(|_| {
            client.Initialize(
                AUDCLNT_SHAREMODE_SHARED,
                AUDCLNT_STREAMFLAGS_LOOPBACK,
                10000000,
                0,
                fmt,
                None,
            )
        });
        CoTaskMemFree(Some(fmt.cast()));
        let (Some(mix), Some(init)) = (mix, init) else {
            return Ok(());
        };
        init?;
        let capture: IAudioCaptureClient = client.GetService()?;
        let mut fft = Spectrum::new(mix.rate);
        let period =
            Duration::from_secs_f64(1. / if fps <= 0 { 144. } else { fps.min(240) as f64 });
        let mut last = None;
        client.Start()?;
        while matches!(stop.try_recv(), Err(std::sync::mpsc::TryRecvError::Empty)) {
            let now = Instant::now();
            let Ok(signal) = mix.packets(&capture, &mut fft) else {
                break;
            };
            if signal {
                last = Some(now);
                publish(fft.levels())
            }
            let active = last.is_some_and(|t| now.duration_since(t) < Duration::from_secs(2));
            if !signal && active {
                fft.samples.fill(0.);
                publish([0; 64])
            }
            let delay = if active {
                period
            } else {
                period.max(Duration::from_millis(100))
            };
            if !matches!(
                stop.recv_timeout(delay.saturating_sub(now.elapsed())),
                Err(std::sync::mpsc::RecvTimeoutError::Timeout)
            ) {
                break;
            }
        }
        client.Stop()
    }
}
#[test]
fn tone() {
    let mut s = Spectrum::new(48000);
    assert_eq!(s.levels(), [0; 64]);
    for (i, val) in s.push(N).iter_mut().enumerate() {
        *val = (2. * PI * 1000. * i as f64 / 48000.).sin()
    }
    let bands = s.levels();
    assert_eq!(bands[36], 100);
    assert_eq!(bands[0], 0);
    s.push(N).fill(0.);
    assert_eq!(s.levels(), [0; 64])
}

#[test]
#[ignore = "requires PONIE_REFERENCE from native/tests/reference.py"]
fn python_pcm_packets() {
    type Packets = Vec<(Vec<i16>, Vec<u8>)>;
    let root = std::path::PathBuf::from(std::env::var_os("PONIE_REFERENCE").unwrap());
    let bytes = std::fs::read(root.join("spectrum.json")).unwrap();
    let streams: Vec<(u32, Packets)> = serde_json::from_slice(&bytes).unwrap();
    assert_eq!(streams.len(), 4);
    for (rate, packets) in streams {
        let mut fft = Spectrum::new(rate);
        assert_eq!(packets.len(), if rate == 48000 { 240 } else { 32 });
        for (index, (pcm, expected)) in packets.into_iter().enumerate() {
            let target = fft.push(pcm.len());
            let tail = &pcm[pcm.len() - target.len()..];
            for (dst, sample) in target.iter_mut().zip(tail) {
                *dst = f64::from(*sample);
            }
            assert_eq!(fft.levels().as_slice(), expected, "{rate}Hz packet {index}");
        }
    }
}
