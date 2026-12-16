// Deterministic, weighted opaque ellipse pursuit. Input is raw RGBA.
// Alpha is the importance mask. Recompute each candidate's best RGB analytically.
use std::io::{self, Read};
struct Rng(u32);
impl Rng {
    fn next(&mut self) -> f32 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 17;
        self.0 ^= self.0 << 5;
        (self.0 >> 8) as f32 / 16777216.
    }
    fn index(&mut self, n: usize) -> usize {
        (self.next() * n as f32) as usize % n
    }
}
struct Painter {
    w: usize,
    h: usize,
    src: Vec<[f32; 4]>,
    err: Vec<f32>,
    disc: bool,
    bounded: bool,
}
type Shape = [f32; 5];
impl Painter {
    fn score(&mut self, p: Shape, paint: Option<[u8; 3]>) -> (f64, [u8; 3]) {
        let [x, y, a, b, t] = p;
        let (sn, cs) = t.to_radians().sin_cos();
        let v = (sn * a).powi(2) + (cs * b).powi(2);
        let r = v.sqrt();
        if self.bounded {
            let dx = ((cs * a).powi(2) + (sn * b).powi(2)).sqrt();
            if x - dx < -1. || y - r < -1. || x + dx > self.w as f32 || y + r > self.h as f32 {
                return (0., [0; 3]);
            }
        }
        let m = (a * a - b * b) * sn * cs / v;
        let mut sum = [0f64; 5];
        let mut n = 0;
        for j in ((y - r).ceil() as i32).max(0)..=((y + r).floor() as i32).min(self.h as i32 - 1) {
            let dy = j as f32 - y;
            let mid = x + m * dy;
            let d = (a * b / r) * (1. - dy * dy / v).max(0.).sqrt();
            let row = j as usize * self.w;
            for i in
                ((mid - d).ceil() as i32).max(0)..=((mid + d).floor() as i32).min(self.w as i32 - 1)
            {
                let ix = row + i as usize;
                let [cr, cg, cb, alpha] = self.src[ix];
                if alpha == 0. && self.disc {
                    return (0., [0; 3]);
                }
                if let Some([u, v, w]) = paint {
                    self.err[ix] = ((u as f32 - cr).powi(2)
                        + (v as f32 - cg).powi(2)
                        + (w as f32 - cb).powi(2))
                        - (cr * cr + cg * cg + cb * cb);
                } else {
                    sum[0] += (cr * alpha) as f64;
                    sum[1] += (cg * alpha) as f64;
                    sum[2] += (cb * alpha) as f64;
                    sum[3] += alpha as f64;
                    sum[4] += (self.err[ix] * alpha) as f64;
                    n += 1;
                }
            }
        }
        if n == 0 || sum[3] < 1. {
            return (0., [0; 3]);
        }
        let rgb = [0, 1, 2].map(|k| (sum[k] / sum[3]).round() as u8);
        let score = sum[4] + (sum[0] * sum[0] + sum[1] * sum[1] + sum[2] * sum[2]) / sum[3];
        (score, rgb)
    }
}
fn main() {
    let args: Vec<usize> = std::env::args()
        .skip(1)
        .map(|s| s.parse().unwrap())
        .collect();
    let (w, h, budget) = (args[0], args[1], args[2]);
    let mut data = Vec::new();
    io::stdin().read_to_end(&mut data).unwrap();
    assert_eq!(data.len(), w * h * 4);
    let mut rng = Rng(2947353);
    let mut p = Painter {
        w,
        h,
        src: Vec::new(),
        err: Vec::new(),
        disc: args[3] == 1,
        bounded: args[3] == 2,
    };
    let mut points = Vec::new();
    for (ix, px) in data.chunks_exact(4).enumerate() {
        let [r, g, b, weight] = [0, 1, 2, 3].map(|k| px[k] as f32);
        p.src.push([r, g, b, weight]);
        p.err.push(3. * 242. * 242. - 484. * (r + g + b));
        if weight > 0. {
            points.push(ix)
        }
    }
    for step in 0..budget {
        let scale = ((w * h) as f32 / (step + 2) as f32).sqrt().max(2.);
        let mut best = ([0.; 5], 0., [0; 3]);
        for j in 0..if p.disc { 680 } else { 440 } {
            let mut i = points[rng.index(points.len())];
            // Tournament prioritizes high residuals while retaining exploration.
            if j % 3 != 0 {
                let err = |k: usize| {
                    let [r, g, b, weight] = p.src[k];
                    weight * (p.err[k] + r * r + g * g + b * b)
                };
                for _ in 0..6 {
                    let z = points[rng.index(points.len())];
                    if err(z) > err(i) {
                        i = z
                    }
                }
            }
            let a = 0.7 + rng.next().powi(2) * scale * 1.7;
            let b = 0.54 + rng.next().powi(2) * a;
            let t = if j % 4 == 0 {
                if j % 8 == 0 {
                    0.
                } else {
                    90.
                }
            } else {
                rng.next() * 180.
            };
            let shape = [(i % w) as f32, (i / w) as f32, a, b, t];
            let (s, c) = p.score(shape, None);
            if s > best.1 {
                best = (shape, s, c)
            }
        }
        if best.1 <= 0. {
            continue;
        }
        for j in 0..104 {
            let mut q = best.0;
            let k = rng.index(5);
            let radius = if k == 4 {
                32.
            } else {
                q[2].max(q[3]) * 0.68 + 0.6
            };
            q[k] += (rng.next() * 2. - 1.) * radius * if j < 65 { 1. } else { 0.2 };
            if k == 2 || k == 3 {
                q[k] = q[k].max(0.49)
            }
            let (s, c) = p.score(q, None);
            if s > best.1 {
                best = (q, s, c)
            }
        }
        let (shape, _, [r, g, b]) = best;
        p.score(shape, Some(best.2));
        let [x, y, a, bh, t] = shape;
        println!(
            "{{{:.0},{:.0},{:.0},{:.0},{:.0},0xff{:02x}{:02x}{:02x}}},",
            (x + 0.5) * 10.,
            (y + 0.5) * 10.,
            a * 20. + 2.,
            bh * 20. + 2.,
            -t,
            r,
            g,
            b
        );
    }
}
