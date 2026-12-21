// Offline primitive fitting for native UI. Stream: target RGBA (A=importance),
// then opaque background RGBA. The output uses the exact quantized Lua units.
// A shape is a rotated rectangle or ellipse; paint is constant straight RGBA.
use std::io::{self, Read};

struct Rng(u32);
impl Rng {
    fn rand(&mut self) -> f32 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 17;
        self.0 ^= self.0 << 5;
        (self.0 >> 8) as f32 / 16777216.
    }
    fn signed(&mut self) -> f32 {
        2. * self.rand() - 1.
    }
    fn ix(&mut self, n: usize) -> usize {
        (self.rand() * n as f32) as usize % n
    }
}
type Rgb = [f32; 3];
#[derive(Clone, Copy, Default)]
struct Shape {
    x: f32,
    y: f32,
    a: f32,
    b: f32,
    t: f32,
    rect: bool,
}
#[derive(Clone, Copy, Default)]
struct Brush {
    s: Shape,
    c: Rgb,
    alpha: f32,
}
fn dot(a: Rgb, b: Rgb) -> f32 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}
fn sub(a: Rgb, b: Rgb) -> Rgb {
    [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
}
fn over(top: Rgb, a: f32, under: Rgb) -> Rgb {
    [0, 1, 2].map(|i| a * top[i] + (1. - a) * under[i])
}
#[derive(Clone, Copy, Default)]
struct Pixel {
    target: Rgb,
    w: f32,
    below: Rgb,
    // Composition of all finalized layers in front of the current one: k * x + offset
    k: f32,
    offset: Rgb,
}
impl Pixel {
    fn residual(self) -> Rgb {
        [0, 1, 2].map(|i| self.target[i] - self.offset[i] - self.k * self.below[i])
    }
    fn err(self) -> f32 {
        let e = self.residual();
        dot(e, e) * self.w
    }
    fn stats(self) -> [f32; 9] {
        let w = self.w * self.k;
        let d = self.below.map(|v| v * self.k);
        let e = self.residual();
        [
            d[0] * w,
            d[1] * w,
            d[2] * w,
            e[0] * w,
            e[1] * w,
            e[2] * w,
            w * self.k,
            self.w * dot(d, d),
            self.w * dot(e, d),
        ]
    }
}
// Mode numbers are the solver ABI shared with fit-quick.mjs.
const PORTRAIT: i32 = 1;
const BOUNDED: i32 = 2;
const INK: i32 = 3;
const LANDSCAPE: i32 = 5;
struct Canvas {
    w: i32,
    h: i32,
    mode: i32,
    pixels: Vec<Pixel>,
    stat: Vec<[f32; 9]>,
    points: Vec<usize>,
    angle: Vec<f32>,
    smooth: bool,
    radius: f32,
}
impl Canvas {
    fn refresh(&mut self, i: usize) {
        self.stat[i] = self.pixels[i].stats()
    }
    // Rasterize scanlines. Pixel centers are at integer indices.
    #[inline]
    fn spans(&self, s: Shape, mut span: impl FnMut(usize, usize, f32)) -> bool {
        let Shape {
            x,
            y,
            a,
            b,
            t,
            rect,
        } = s;
        if a < 0.46
            || b < 0.46
            || a > self.w.max(self.h) as f32 * 1.2
            || b > self.w.max(self.h) as f32 * 1.2
        {
            return false;
        }
        let (sn, cs) = t.to_radians().sin_cos();
        let v = (sn * a).powi(2) + (cs * b).powi(2);
        let dy = if rect {
            (sn * a).abs() + (cs * b).abs()
        } else {
            v.sqrt()
        };
        let dx = if rect {
            (cs * a).abs() + (sn * b).abs()
        } else {
            ((cs * a).powi(2) + (sn * b).powi(2)).sqrt()
        };
        if self.mode != LANDSCAPE
            && (x - dx < -0.65
                || y - dy < -0.65
                || x + dx > self.w as f32 - 0.35
                || y + dy > self.h as f32 - 0.35)
        {
            return false;
        }
        let m = (a * a - b * b) * sn * cs / v;
        let (cx, cy) = (cs.abs().max(1e-6), sn.abs().max(1e-6));
        let (sx, sy) = (cs.signum() * sn / cx, sn.signum() * cs / cy);
        let chord = |u: f32| {
            if rect {
                let p = x - sx * u;
                let q = x + sy * u;
                ((p - a / cx).max(q - b / cy), (p + a / cx).min(q + b / cy))
            } else {
                let mid = x + m * u;
                let d = (a * b / dy) * (1. - u * u / v).max(0.).sqrt();
                (mid - d, mid + d)
            }
        };
        let pad = if self.smooth { 0.5 } else { 0. };
        for j in
            ((y - dy - pad).ceil() as i32).max(0)..=((y + dy + pad).floor() as i32).min(self.h - 1)
        {
            let u = j as f32 - y;
            let row = (j * self.w) as usize;
            let (l, r) = chord(u);
            let lo = l.ceil().max(0.) as usize;
            let hi = (r.floor() + 1.).clamp(0., self.w as f32) as usize;
            if lo < hi
                && self.mode == PORTRAIT
                && (self.pixels[row + lo].w == 0. || self.pixels[row + hi - 1].w == 0.)
            {
                return false;
            }
            if lo < hi
                && self.mode == INK
                && self.pixels[row + lo..row + hi].iter().any(|p| p.w == 0.)
            {
                return false;
            }
            if !self.smooth {
                if lo < hi {
                    span(row + lo, row + hi, 1.)
                }
                continue;
            }
            // Integrate the horizontal intersection analytically at three
            // heights. Only the two boundary strips need per-pixel weights.
            let edge = |v: f32| {
                if v.abs() <= dy {
                    chord(v)
                } else {
                    (f32::INFINITY, f32::NEG_INFINITY)
                }
            };
            let (l0, r0) = edge(u - 1. / 3.);
            let (l1, r1) = edge(u);
            let (l2, r2) = edge(u + 1. / 3.);
            let clip = |x: f32| x.clamp(0., self.w as f32) as usize;
            let start = clip((l0.min(l1).min(l2) + 0.5).floor());
            let end = clip((r0.max(r1).max(r2) + 0.5).ceil());
            if start >= end {
                continue;
            }
            let left = clip((l0.max(l1).max(l2) + 0.5).ceil()).min(end);
            let right = clip((r0.min(r1).min(r2) + 0.5).floor()).max(left);
            if left < right {
                span(row + left, row + right, 1.)
            }
            for i in (start..left).chain(right..end) {
                let x = i as f32;
                let width = |a: f32, b: f32| (b.min(x + 0.5) - a.max(x - 0.5)).max(0.);
                let m = (width(l0, r0) + width(l1, r1) + width(l2, r2)) / 3.;
                if m > 0. {
                    span(row + i, row + i + 1, m)
                }
            }
        }
        true
    }
    fn indices(&self, b: Brush) -> Vec<(usize, f32)> {
        let mut out = Vec::new();
        if b.alpha > 0. {
            self.spans(b.s, |start, end, m| {
                out.extend((start..end).map(|i| (i, m * b.alpha)))
            });
        }
        out
    }
    // Solve the weighted least squares problem including foreground transmittance.
    // For fixed alpha, the best premultiplied color is mean(error + alpha * below).
    fn eval(&self, mut s: Shape) -> (f32, Brush) {
        s.x = (s.x * 10.).round() / 10.;
        s.y = (s.y * 10.).round() / 10.;
        s.a = (s.a * 20.).round() / 20.;
        s.b = (s.b * 20.).round() / 20.;
        s.t = (s.t.round() + 360.) % 180.;
        // Keep straight cuts for lettering and specular highlights, but avoid
        // painting a cheek, hair or a large patch of scenery with a square.
        if s.rect && self.mode != INK && s.b.min(s.a) > 3.4 {
            return (0., Brush::default());
        }
        let mut acc = [0f32; 9];
        let ok = self.spans(s, |start, end, m| {
            // Over a partial pixel the color delta is m*a*k*(c-below).
            // Cross terms scale by m, squared terms by m*m.
            if m < 1. {
                let p = self.stat[start];
                for k in [0, 1, 2, 6, 7] {
                    acc[k] += m * m * p[k]
                }
                for k in [3, 4, 5, 8] {
                    acc[k] += m * p[k]
                }
                return;
            }
            for p in &self.stat[start..end] {
                for i in 0..9 {
                    acc[i] += p[i]
                }
            }
        });
        let [r, g, b, u, v, w, weight, dd, ed] = acc;
        if !ok || weight < 0.0001 {
            return (0., Brush::default());
        }
        let mean = [r / weight, g / weight, b / weight];
        let e = [u / weight, v / weight, w / weight];
        let var = (dd - weight * dot(mean, mean)).max(0.);
        let cov = ed - weight * dot(mean, e);
        let mut best = (-f32::INFINITY, Brush::default());
        let mut opacity = if var > 0.1 {
            (-cov / var).clamp(0.13, 1.)
        } else {
            1.
        };
        // Each clipped channel adds weight*(|e|-alpha*bound)^2 to the
        // objective. Re-solve until no channel leaves the active set.
        // Opacity can only increase, so at most three updates are needed.
        for _ in 0..3 {
            if opacity >= 1. {
                break;
            }
            let (mut d, mut n) = (var, -cov);
            for i in 0..3 {
                let bound = if e[i] > 0. { 255. - mean[i] } else { mean[i] };
                if e[i].abs() > opacity * bound {
                    d += weight * bound * bound;
                    n += weight * bound * e[i].abs();
                }
            }
            let next = (n / d).clamp(0.13, 1.);
            if next <= opacity {
                break;
            }
            opacity = next;
        }
        for a in [1., opacity] {
            let a = if self.mode == INK {
                1.
            } else {
                (a * 255.).round() / 255.
            };
            let c = if self.mode == INK {
                [23., 63., 65.]
            } else {
                [0, 1, 2].map(|k| (mean[k] + e[k] / a).round().clamp(0., 255.))
            };
            let q = sub(c, mean);
            let gain = a * (2. * (weight * dot(q, e) - cov) - a * (var + weight * dot(q, q)));
            if gain > best.0 {
                best = (gain, Brush { s, c, alpha: a })
            }
            if self.mode == INK || opacity >= 1. {
                break;
            }
        }
        best
    }
    fn refine(&self, rng: &mut Rng, mut best: (f32, Brush), steps: usize) -> (f32, Brush) {
        for j in 0..steps {
            let mut p = best.1.s;
            let (sn, cs) = p.t.to_radians().sin_cos();
            let frac = if j * 3 < steps {
                0.55
            } else if j * 3 < 2 * steps {
                0.18
            } else {
                0.055
            };
            let frac = frac * self.radius;
            let u = rng.signed() * (p.a * frac + 0.58 * self.radius);
            let v = rng.signed() * (p.b * frac + 0.58 * self.radius);
            match rng.ix(15) {
                0..=2 => {
                    p.x += cs * u;
                    p.y += sn * u;
                }
                3..=5 => {
                    p.x -= sn * v;
                    p.y += cs * v;
                }
                6..=7 => p.a = (p.a + u).max(0.48),
                8..=9 => p.b = (p.b + v).max(0.48),
                10 => {
                    p.a += u;
                    let side = if rng.rand() > 0.5 { 1. } else { -1. };
                    p.x += cs * u * side;
                    p.y += sn * u * side;
                }
                11 => {
                    p.b += v;
                    let side = if rng.rand() > 0.5 { 1. } else { -1. };
                    p.x -= sn * v * side;
                    p.y += cs * v * side;
                }
                12 if self.mode != LANDSCAPE => p.rect = !p.rect,
                _ => p.t += rng.signed() * (45. * frac + 1.),
            }
            let next = self.eval(p);
            if next.0 > best.0 {
                best = next
            }
        }
        best
    }
    fn propose(&self, rng: &mut Rng, step: usize, quality: usize) -> Brush {
        let scale = (self.points.len() as f32 / (step + 3) as f32)
            .sqrt()
            .max(2.);
        let mut best = (0., Brush::default());
        let tries = if step < 8 { 190 } else { quality };
        for j in 0..tries {
            let mut i = self.points[rng.ix(self.points.len())];
            let mut err = self.pixels[i].err();
            for _ in 0..[0, 5, 20, 7][j % 4] {
                let z = self.points[rng.ix(self.points.len())];
                let e = self.pixels[z].err();
                if e > err {
                    i = z;
                    err = e
                }
            }
            let a = 0.62 + rng.rand().powi(2) * scale * 1.65;
            let b = 0.52 + rng.rand().powi(2) * a;
            let t = match j % 9 {
                0 => 0.,
                1 => 90.,
                2..=5 => self.angle[i] + rng.signed() * 9.,
                _ => rng.rand() * 180.,
            };
            let s = Shape {
                x: (i as i32 % self.w) as f32,
                y: (i as i32 / self.w) as f32,
                a,
                b,
                t,
                rect: self.mode != LANDSCAPE
                    && rng.rand() < if self.mode == INK { 0.74 } else { 0.25 },
            };
            let t = self.eval(s);
            if t.0 > best.0 {
                best = t;
            }
        }
        self.refine(rng, best, if step < 4 { 54 } else { 145 }).1
    }
    fn draw(&mut self, brush: Brush) {
        for (i, a) in self.indices(brush) {
            let p = &mut self.pixels[i];
            p.below = over(brush.c, a, p.below);
            self.refresh(i);
        }
    }
    fn reset(&mut self, background: &[Rgb]) {
        for (i, &bg) in background.iter().enumerate() {
            let p = &mut self.pixels[i];
            p.k = 1.;
            p.offset = [0.; 3];
            p.below = bg;
            self.refresh(i);
        }
    }
    // Store only the pixels touched by each brush. During a back-to-front
    // walk, restore the original underpaint, then fold the new layer into
    // the foreground. Refit positions, shapes, colors and opacity together.
    fn relax(
        &mut self,
        brushes: &mut [Brush],
        bg: &[Rgb],
        rng: &mut Rng,
        steps: usize,
    ) -> Vec<f32> {
        self.reset(bg);
        let mut history = Vec::new();
        let mut gains = vec![0.; brushes.len()];
        for &b in brushes.iter() {
            let mut old = Vec::new();
            for (i, a) in self.indices(b) {
                let p = &mut self.pixels[i];
                old.push((i, p.below));
                p.below = over(b.c, a, p.below);
                self.refresh(i);
            }
            history.push(old);
        }
        for (index, brush) in brushes.iter_mut().enumerate().rev() {
            for (i, v) in history.pop().unwrap() {
                self.pixels[i].below = v;
                self.refresh(i);
            }
            let best = self.refine(rng, self.eval(brush.s), steps);
            gains[index] = best.0;
            *brush = if best.0 > 0.05 {
                best.1
            } else {
                Brush::default()
            };
            for (i, a) in self.indices(*brush) {
                let p = &mut self.pixels[i];
                for j in 0..3 {
                    p.offset[j] += p.k * a * brush.c[j];
                }
                p.k *= 1. - a;
                self.refresh(i);
            }
        }
        self.reset(bg);
        for &b in brushes.iter() {
            self.draw(b)
        }
        gains
    }
    // Reassign the weakest strokes after the other layers have settled.
    // Removing adjacent strokes together can uncover an unexpected color.
    // Accept a replacement group only after scoring the complete composition.
    fn redistribute(
        &mut self,
        brushes: &mut Vec<Brush>,
        bg: &[Rgb],
        rng: &mut Rng,
        quality: usize,
    ) {
        let n = brushes.len();
        let error = |canvas: &Canvas| canvas.pixels.iter().map(|p| p.err() as f64).sum::<f64>();
        for divisor in [12, 20, 32] {
            let gains = self.relax(brushes, bg, rng, 72);
            let baseline = error(self);
            let mut order: Vec<_> = (0..n).collect();
            order.sort_by(|&i, &j| gains[i].total_cmp(&gains[j]));
            let mut trial = brushes.clone();
            for &i in order.iter().take((n / divisor).max(1)) {
                trial[i] = Brush::default();
            }
            trial.retain(|b| b.alpha > 0.);
            self.relax(&mut trial, bg, rng, 80);
            let missing = n - trial.len();
            for _ in 0..missing * 2 {
                if trial.len() == n {
                    break;
                }
                let b = self.propose(rng, trial.len(), quality * 2);
                if b.alpha > 0. {
                    self.draw(b);
                    trial.push(b);
                }
            }
            self.relax(&mut trial, bg, rng, 96);
            if trial.len() == n && error(self) < baseline {
                *brushes = trial;
            }
        }
    }
    // Inspired by mw_splat's annealing and periodic redistribution. Keep
    // the native paint order and quantization, use exact color solves instead
    // of a GPU training step. Spare strokes exist only in the offline search.
    fn polish(
        &mut self,
        brushes: &mut Vec<Brush>,
        bg: &[Rgb],
        rng: &mut Rng,
        limit: usize,
        quality: usize,
    ) {
        self.smooth = true;
        for extra in [limit / 8, limit / 12, limit / 18, limit / 28, 0] {
            let mut gains = vec![];
            for step in 0..7 {
                self.radius = 0.18 + 0.38 * (1. + (std::f32::consts::PI * step as f32 / 6.).cos());
                gains = self.relax(brushes, bg, rng, 32);
            }
            // Drop in small batches, re-evaluate after revealing lower
            // layers. A second pass may have made a former duplicate useful.
            while brushes.len() > limit {
                let take = (brushes.len() - limit).min((limit / 28).max(1));
                let mut order: Vec<_> = (0..brushes.len()).collect();
                order.sort_by(|&i, &j| gains[i].total_cmp(&gains[j]));
                for &i in &order[..take] {
                    brushes[i].alpha = 0.
                }
                brushes.retain(|b| b.alpha > 0.);
                gains = self.relax(brushes, bg, rng, 32);
            }
            brushes.retain(|b| b.alpha > 0.);
            self.radius = 1.;
            for _ in 0..(limit + extra - brushes.len()) * 2 {
                if brushes.len() >= limit + extra {
                    break;
                }
                // Screen many placements on the cheap center grid, then
                // optimize only the best one at subpixel coverage.
                self.smooth = false;
                let b = self.propose(rng, brushes.len(), quality * 2);
                self.smooth = true;
                let (gain, b) = self.refine(rng, self.eval(b.s), 96);
                if gain > 0. {
                    self.draw(b);
                    brushes.push(b);
                }
            }
        }
    }
}
fn main() {
    let args: Vec<i32> = std::env::args()
        .skip(1)
        .map(|s| s.parse().unwrap())
        .collect();
    assert_eq!(
        args.len(),
        7,
        "width height count mode candidates passes seed"
    );
    assert!(matches!(args[3], PORTRAIT | BOUNDED | INK | LANDSCAPE));
    assert!(
        args[0] > 0 && args[1] > 0 && args[2] >= 5 && args[4] > 0 && args[5] > 0 && args[6] != 0
    );
    let (w, h, limit, mode) = (args[0], args[1], args[2] as usize, args[3]);
    let n = (w * h) as usize;
    let mut data = Vec::new();
    io::stdin().read_to_end(&mut data).unwrap();
    assert_eq!(data.len(), n * 8);
    let mut p = Canvas {
        w,
        h,
        mode,
        pixels: Vec::new(),
        stat: vec![[0.; 9]; n],
        points: Vec::new(),
        angle: Vec::new(),
        smooth: false,
        radius: 1.,
    };
    let mut bg = Vec::new();
    for i in 0..n {
        let target = [0, 1, 2].map(|k| data[4 * i + k] as f32);
        let weight = data[4 * i + 3] as f32 / 255.;
        p.pixels.push(Pixel {
            target,
            w: weight,
            ..Pixel::default()
        });
        bg.push([0, 1, 2].map(|k| data[4 * (i + n) + k] as f32));
        if weight > 0. {
            p.points.push(i)
        }
    }
    p.reset(&bg);
    // Local structure tensor. The principal tangent is a useful seed for
    // hair, eyes and long straight strokes in the lettering.
    for i in 0..n {
        let mut g = [0f32; 3];
        let ii = i as i32;
        for d in [-w, 0, w, -1, 1] {
            let k = ii + d;
            if k < w || k + w >= n as i32 {
                continue;
            }
            let diff = |j| {
                sub(
                    p.pixels[(k + j) as usize].target,
                    p.pixels[(k - j) as usize].target,
                )
            };
            let x = diff(1);
            let y = diff(w);
            g[0] += dot(x, x);
            g[1] += dot(x, y);
            g[2] += dot(y, y);
        }
        p.angle
            .push(90. + 0.5 * (2. * g[1]).atan2(g[0] - g[2]).to_degrees());
    }
    assert!(!p.points.is_empty());
    let mut rng = Rng(args[6] as u32);
    let mut brushes = Vec::new();
    let mut next = limit / 5;
    let mut total = 0;
    let quality = args[4] as usize;
    let passes = args[5] as usize;
    {
        while brushes.len() < limit && total < limit * 2 {
            let b = p.propose(&mut rng, brushes.len(), quality);
            total += 1;
            if b.alpha == 0. {
                continue;
            }
            p.draw(b);
            brushes.push(b);
            if brushes.len() >= next && next < limit {
                p.relax(&mut brushes, &bg, &mut rng, 50);
                brushes.retain(|b| b.alpha > 0.);
                next = (next + limit / 3).min(limit);
            }
        }
        for _ in 0..passes {
            p.relax(&mut brushes, &bg, &mut rng, 64);
        }
        p.redistribute(&mut brushes, &bg, &mut rng, quality);
        p.relax(&mut brushes, &bg, &mut rng, 96);
        brushes.retain(|b| b.alpha > 0.);
        while brushes.len() < limit && total < limit * 2 {
            let b = p.propose(&mut rng, brushes.len(), quality);
            total += 1;
            if b.alpha > 0. {
                p.draw(b);
                brushes.push(b);
            }
        }
        if mode != INK {
            p.polish(&mut brushes, &bg, &mut rng, limit, quality)
        }
    }
    assert_eq!(brushes.len(), limit, "could not fill budget");
    for b in brushes {
        let Shape {
            x,
            y,
            a,
            b: bh,
            t,
            rect,
        } = b.s;
        println!(
            "{{{:.0},{:.0},{:.0},{:.0},{:.0},0x{:02x}{:02x}{:02x}{:02x}{}}},",
            (x + 0.5) * 10.,
            (y + 0.5) * 10.,
            a * 20.,
            bh * 20.,
            -t,
            (b.alpha * 255.).round() as u8,
            b.c[0] as u8,
            b.c[1] as u8,
            b.c[2] as u8,
            if rect { ",1" } else { "" }
        );
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn fixture() -> Canvas {
        let mut canvas = Canvas {
            w: 9,
            h: 9,
            mode: BOUNDED,
            smooth: true,
            radius: 1.,
            pixels: vec![Pixel::default(); 81],
            stat: vec![[0.; 9]; 81],
            points: vec![],
            angle: vec![],
        };
        for i in 0..81 {
            let k = 0.4 + (i % 3) as f32 * 0.2;
            canvas.pixels[i] = Pixel {
                w: 1.,
                k,
                offset: [10.; 3],
                target: [200., 100., 30.],
                below: [(i * 2) as f32, 45., 60.],
            };
            canvas.refresh(i);
        }
        canvas
    }
    #[test]
    fn subpixel_rectangle_conserves_area() {
        let c = fixture();
        let mut mask = [0f32; 81];
        let s = Shape {
            x: 4.2,
            y: 4.,
            a: 2.,
            b: 1.5,
            t: 0.,
            rect: true,
        };
        assert!(c.spans(s, |lo, hi, f| {
            for m in &mut mask[lo..hi] {
                assert_eq!(*m, 0.);
                *m = f;
            }
        }));
        assert!((mask.iter().sum::<f32>() - 12.).abs() < 1e-4);
        assert!((mask[4 * 9 + 2] - 0.3).abs() < 1e-4);
        assert!((mask[4 * 9 + 6] - 0.7).abs() < 1e-4);
    }
    #[test]
    fn predicted_gain_matches_composited_error() {
        for rect in [false, true] {
            let mut c = fixture();
            let loss = |c: &Canvas| c.pixels.iter().map(|p| p.err() as f64).sum::<f64>();
            let before = loss(&c);
            let (gain, b) = c.eval(Shape {
                x: 4.1,
                y: 4.3,
                a: 3.3,
                b: 1.1,
                t: 37.,
                rect,
            });
            c.draw(b);
            assert!(gain > 0.);
            assert!(((before - loss(&c)) / gain as f64 - 1.).abs() < 1e-5);
        }
    }
}
