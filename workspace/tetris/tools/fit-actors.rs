// Offline optimization of the existing, ordered actor layers. Coverage and
// premultiplied colors are differentiated through the complete draw stack.
// No optimizer or reference bitmap is needed in the game.
use std::io::{self, Read};
type Color = [f32; 4];
type Shape = [f32; 9]; // center, half extents, radians, linear UI tint, opacity
struct Brush {
    kind: i32,
    group: usize,
    p: Shape,
    start: Shape,
    m: Shape,
    v: Shape,
}
struct Sample {
    at: usize,
    under: Color,
    alpha: f32,
    coverage: f32,
    edge: [f32; 5],
}
fn paint(b: &Brush, w: i32, h: i32, canvas: &mut [Color], stack: &mut Vec<Sample>, aa: f32) {
    let [x, y, a, d, angle, _, _, _, alpha] = b.p;
    let (sn, cs) = angle.sin_cos();
    let dx = cs.abs() * a + sn.abs() * d + aa;
    let dy = sn.abs() * a + cs.abs() * d + aa;
    let ax = 1. / a;
    let ay = 1. / d;
    for j in ((y - dy) as i32).max(0)..=((y + dy) as i32).min(h - 1) {
        let yy = j as f32 + 0.5 - y;
        // Project both padded strip pairs onto this scan line.
        let mut lo = -dx;
        let mut hi = dx;
        for (s, t, r) in [(cs, sn * yy, a + aa), (-sn, cs * yy, d + aa)] {
            if s.abs() > 0.0001 {
                let mid = -t / s;
                let span = r / s.abs();
                lo = lo.max(mid - span);
                hi = hi.min(mid + span);
            }
        }
        for i in ((x + lo) as i32).max(0)..=((x + hi) as i32).min(w - 1) {
            let xx = i as f32 + 0.5 - x;
            let u = xx * cs + yy * sn;
            let v = yy * cs - xx * sn;
            let nx = u * ax;
            let ny = v * ay;
            // Inside-positive edge function and local normal. The fourth
            // primitive is the native sparkle, approximated by a concave kite.
            let (f, fu, fv) = match b.kind {
                0 => (1. - nx * nx - ny * ny, -2. * nx, -2. * ny),
                1 => {
                    if a - u.abs() < d - v.abs() {
                        (a - u.abs(), -a * u.signum(), 0.)
                    } else {
                        (d - v.abs(), 0., -d * v.signum())
                    }
                }
                2 => {
                    let q = 1. + ny - 2. * nx.abs();
                    if q < (1. - ny) * (1. + 4. * d * d * ax * ax).sqrt() {
                        (q, -2. * nx.signum(), 1.)
                    } else {
                        (1. - ny, 0., -1.)
                    }
                }
                _ => (
                    1. - nx.abs() - ny.abs() - 2.7 * (nx * ny).abs(),
                    -(1. + 2.7 * ny.abs()) * nx.signum(),
                    -(1. + 2.7 * nx.abs()) * ny.signum(),
                ),
            };
            let ux = fu * ax;
            let vy = fv * ay;
            let norm = (ux * ux + vy * vy + 1e-12).sqrt();
            if f < -aa * norm {
                continue;
            }
            let z = (f / (aa * norm)).min(1.);
            let c = 0.5 + z * (0.75 - 0.25 * z * z);
            let g = 0.75 * (1. - z * z) / (norm * aa);
            let edge = [
                (-ux * cs + vy * sn) * g,
                (-ux * sn - vy * cs) * g,
                -nx * ux * g,
                -ny * vy * g,
                (v * ux - u * vy) * g,
            ];
            let at = (i + w * j) as usize;
            let under = canvas[at];
            let a = alpha * c;
            stack.push(Sample {
                at,
                under,
                alpha: a,
                coverage: c,
                edge,
            });
            for k in 0..3 {
                canvas[at][k] += a * (b.p[5 + k] - under[k]);
            }
            canvas[at][3] += a * (1. - under[3]);
        }
    }
}

fn energy(target: Color, px: Color) -> f32 {
    let da = target[3] - px[3];
    let mut q = da * da;
    for k in 0..3 {
        q += (target[k] - px[k] - 0.62 * da).powi(2);
    }
    q
}
// Reassign expendable paint, never a whole parent. Determine visible cost
// after attenuation by all the strokes above it, including partial coverage.
fn reseed(
    shapes: &mut Vec<Brush>,
    target: &[Color],
    img: &[Color],
    stack: &[Sample],
    ranges: &[usize],
    w: usize,
    h: usize,
    quota: usize,
    detail: Option<[usize; 5]>,
    left: bool,
    spare: Option<[usize; 9]>,
) {
    let n = w * h;
    let mut trans = vec![1.; n];
    let mut owner = vec![None; n];
    let mut cost = vec![0.; shapes.len()];
    for i in (0..shapes.len()).rev() {
        let b = &shapes[i];
        for s in &stack[ranges[i]..ranges[i + 1]] {
            let j = s.at;
            let mut removed = img[j];
            let a = trans[j] * s.alpha;
            if a > 0.36 && owner[j].is_none() {
                owner[j] = Some(b.group);
            }
            for k in 0..3 {
                removed[k] += a * (s.under[k] - b.p[5 + k]);
            }
            removed[3] += a * (s.under[3] - 1.);
            cost[i] += energy(target[j], removed) - energy(target[j], img[j]);
            trans[j] *= 1. - s.alpha;
        }
    }
    let mut order: Vec<_> = (0..shapes.len())
        .filter(|&i| !matches!(shapes[i].group, 3 | 4 | 5))
        .collect();
    order.sort_by(|&i, &j| cost[i].total_cmp(&cost[j]));
    let mut candidates = Vec::new();
    let mut limits = detail.unwrap_or([0; 5]);
    let mut seats = spare.unwrap_or([0; 9]);
    for y in 2..h - 2 {
        for x in 2..w - 2 {
            let i = y * w + x;
            if target[i][3] < 0.92 || (owner[i].is_none() && detail.is_none()) {
                continue;
            }
            // Don't paint fitted highlights across the single-pixel smile when
            // the head moves. It already has an articulated outline at UI scale.
            if spare.is_none() && !left && (114..=138).contains(&x) && (156..=167).contains(&y) {
                continue;
            }
            if detail.is_some() && (y > if left { 475 } else { 457 }) {
                continue;
            }
            // The green square passes in front of the loose hair. Shared
            // layers are above it, so only the base may paint in its path.
            if detail.is_some() && left && x >= 184 && (184..=261).contains(&y) {
                continue;
            }
            let mut weight = energy(target[i], img[i]);
            for j in [i - 1, i + 1, i - w, i + w] {
                weight += 0.3 * energy(target[j], img[j]);
            }
            // A pale outfit against a dark outline, the glint in an eye and
            // the rim of a hair lock should survive the reduction to UI size.
            if detail.is_some() {
                let edge = (energy(target[i - 1], target[i + 1])
                    + energy(target[i - w], target[i + w]))
                .sqrt();
                weight *= 1. + edge.min(1.) + 0.64 * (1. - target[i][1]);
            }
            candidates.push((i, weight));
        }
    }
    candidates.sort_unstable_by(|a, b| b.1.total_cmp(&a.1).then(a.0.cmp(&b.0)));
    let mut used = vec![false; n];
    let mut extra = Vec::new();
    for (i, _) in candidates {
        if used[i] {
            continue;
        }
        let x = (i % w) as i32;
        let y = (i / w) as i32;
        let mut group = owner[i].unwrap_or(if y < 245 { 2 } else { 1 });
        if spare.is_some() {
            // Each secondary painting must fit the original parent's capacity.
            // Never draw an iris on the skin layer: it would survive a blink.
            if seats[group] == 0 || matches!(group, 3 | 4 | 5) {
                continue;
            }
            seats[group] -= 1;
        }
        if detail.is_some() {
            let eyes = if left {
                [(337., 435., 50., 42.), (463., 417., 39., 43.)]
            } else {
                [(327., 494., 64., 45.), (487., 430., 76., 54.)]
            };
            let k = (if left { 627. } else { 887. }) / w as f32;
            let eye = eyes.iter().any(|&(u, v, rx, ry)| {
                ((x as f32 * k - u) / rx).powi(2) + ((y as f32 * k - v) / ry).powi(2) < 1.
            });
            let id = if eye {
                3
            } else {
                match group {
                    0 | 9 => 0,
                    1 | 10 => 1,
                    3 | 4 | 12 => 3,
                    8 | 13 => 4,
                    _ => 2,
                }
            };
            if limits[id] == 0 {
                continue;
            }
            limits[id] -= 1;
            group = 9 + id;
        }
        let mut best = (0., 0., 0., 0.);
        // Follow a contour of matching residuals on both sides of the seed.
        for t in 0..18 {
            let angle = t as f32 * std::f32::consts::PI / 18.;
            let (s, c) = angle.sin_cos();
            let mut reach = [0.; 2];
            let mut score = 0.;
            for (d, sign) in [-1., 1.].iter().enumerate() {
                let mut bad = 0;
                for step in 1..20 {
                    let r = step as f32 * sign;
                    let u = x + (r * c).round() as i32;
                    let v = y + (r * s).round() as i32;
                    if u < 0 || v < 0 || u >= w as i32 || v >= h as i32 {
                        break;
                    }
                    let j = u as usize + v as usize * w;
                    let gain = energy(target[j], img[j]) - energy(target[j], target[i]);
                    if gain < 0.01 || used[j] {
                        bad += 1;
                        if bad >= 2 {
                            break;
                        }
                        continue;
                    }
                    score += gain;
                    reach[d] = step as f32;
                }
            }
            if score > best.0 {
                best = (score, angle, reach[0], reach[1]);
            }
        }
        let (_, angle, a, b) = best;
        let (s, c) = angle.sin_cos();
        for j in -(a as i32)..=b as i32 {
            let u = x + (j as f32 * c).round() as i32;
            let v = y + (j as f32 * s).round() as i32;
            let pad = if detail.is_some() || spare.is_some() { 2 } else { 5 };
            for dy in -pad..=pad {
                for dx in -pad..=pad {
                    if (0..w as i32).contains(&(u + dx)) && (0..h as i32).contains(&(v + dy)) {
                        used[(v + dy) as usize * w + (u + dx) as usize] = true;
                    }
                }
            }
        }
        let col = target[i];
        let p = [
            x as f32 + 0.5 + c * (b - a) * 0.5,
            y as f32 + 0.5 + s * (b - a) * 0.5,
            1.4 + (a + b) * 0.55,
            0.97,
            angle,
            col[0] / col[3],
            col[1] / col[3],
            col[2] / col[3],
            0.94,
        ];
        extra.push(Brush {
            group,
            kind: 0,
            p,
            start: p,
            m: [0.; 9],
            v: [0.; 9],
        });
        if extra.len() >= quota {
            break;
        }
    }
    if detail.is_none() && spare.is_none() {
        order.truncate(extra.len());
        order.sort_unstable();
        for &k in order.iter().rev() {
            shapes.remove(k);
        }
    }
    shapes.extend(extra);
    shapes.sort_by_key(|b| b.group);
}
fn main() {
    let mut bytes = Vec::new();
    io::stdin().read_to_end(&mut bytes).unwrap();
    let w = 256;
    let h = 512;
    let n = w * h;
    let mut shapes = Vec::new();
    for row in std::str::from_utf8(&bytes[n * 4..]).unwrap().lines() {
        let mut v = row.split_whitespace().map(|x| x.parse::<f32>().unwrap());
        let kind = v.next().unwrap() as i32;
        let group = v.next().unwrap() as usize;
        let p = std::array::from_fn(|_| v.next().unwrap());
        shapes.push(Brush {
            kind,
            group,
            p,
            start: p,
            m: [0.; 9],
            v: [0.; 9],
        });
    }
    let mode = std::env::args().nth(1).unwrap();
    let left = mode == "L" || mode == "ganyu";
    let capacity = match mode.as_str() {
        "ganyu" => Some([52,172,25,19,22,4,39,34,35]),
        "columbina" => Some([34,204,34,19,20,7,46,17,32]),
        _ => None,
    };
    let mut target = vec![[0.; 4]; n];
    for (i, px) in target.iter_mut().enumerate() {
        px[3] = bytes[i * 4 + 3] as f32 / 255.;
        for k in 0..3 {
            px[k] = bytes[i * 4 + k] as f32 * px[3] / 255.;
        }
    }
    let mut img = vec![[0.; 4]; n];
    let mut stack = Vec::new();
    let mut ranges = vec![0; shapes.len() + 1];
    let iterations = 520;
    for iter in 0..iterations {
        ranges.resize(shapes.len() + 1, 0);
        img.fill([0.; 4]);
        stack.clear();
        let f = (iter as f32 / 380.).min(1.);
        let aa = 0.65 + 1.8 * (1. - f * 4.).max(0.) + 0.32 * (1. - f);
        let rate = if iter >= 315 {
            0.013 + 0.51 * ((iterations - iter) as f32 / 205.).powf(1.12)
        } else {
            0.018 + 0.982 * (1. - f).powf(1.25)
        };
        for (i, s) in shapes.iter().enumerate() {
            paint(s, w as i32, h as i32, &mut img, &mut stack, aa);
            ranges[i + 1] = stack.len();
        }
        if let Some(mut free) = capacity {
            if matches!(iter, 124 | 230 | 315 | 377) {
                for b in &shapes {
                    free[b.group] -= 1;
                }
                let quota = free.iter().sum::<usize>();
                if quota > 0 {
                    let add = if iter < 315 { quota / 2 + 1 } else { quota };
                    reseed(&mut shapes, &target, &img, &stack, &ranges, w, h, add, None, left, Some(free));
                    continue;
                }
            }
        } else if iter == 138 || iter == 235 {
            reseed(
                &mut shapes,
                &target,
                &img,
                &stack,
                &ranges,
                w,
                h,
                if iter == 138 { 92 } else { 44 },
                None,
                left,
                None,
            );
            continue;
        }
        if capacity.is_none() && (iter == 315 || iter == 377 || iter == 429) {
            let mut limit = if left {
                [42, 274, 186, 42, 42]
            } else {
                [42, 350, 211, 38, 42]
            };
            if iter == 315 {
                for x in &mut limit {
                    *x = *x * 4 / 9;
                }
            }
            if iter == 377 {
                for x in &mut limit {
                    *x = *x * 7 / 9;
                }
            }
            for s in &shapes {
                if s.group >= 9 {
                    limit[s.group - 9] -= 1;
                }
            }
            reseed(
                &mut shapes,
                &target,
                &img,
                &stack,
                &ranges,
                w,
                h,
                1000,
                Some(limit),
                left,
                None,
            );
            continue;
        }
        // Match over several background values by separately constraining
        // alpha. Large white regions should not disappear into the sky.
        let mut loss = 0.;
        for i in 0..n {
            let mut da = img[i][3] - target[i][3];
            let al = da;
            let mut l = da * da;
            for k in 0..3 {
                let d = img[i][k] - target[i][k] - 0.62 * al;
                l += d * d;
                da -= d * 0.62;
                img[i][k] = d;
            }
            img[i][3] = da;
            let weight = 1. + 0.85 * (0.85 * target[i][3] - target[i][1]).max(0.);
            for d in &mut img[i] {
                *d *= weight;
            }
            loss += l;
        }
        if iter % 100 == 0 || iter + 1 == iterations {
            eprintln!("iteration {} loss {:.2}", iter, loss);
        }
        for (i, s) in shapes.iter_mut().enumerate().rev() {
            let mut grad = [0.; 9];
            for r in &stack[ranges[i]..ranges[i + 1]] {
                let dp = &mut img[r.at];
                let mut g = dp[3] * (1. - r.under[3]);
                for k in 0..3 {
                    g += dp[k] * (s.p[5 + k] - r.under[k]);
                    grad[5 + k] += dp[k] * r.alpha;
                }
                for v in dp.iter_mut() {
                    *v *= 1. - r.alpha;
                }
                grad[8] += g * r.coverage;
                for k in 0..5 {
                    grad[k] += g * s.p[8] * r.edge[k];
                }
            }
            // Small eye/eyelash and mouth details move with their anchors.
            // Limit travel to prevent fitting an adjacent anatomical part.
            let facial = matches!(s.group, 3 | 4 | 5 | 12);
            let long = s.start[2].max(s.start[3]);
            let travel = if facial {
                2.2
            } else {
                (long * 0.42 + 4.).min(16.)
            };
            for k in 0..9 {
                let (step, low, high) = match k {
                    0 | 1 => (0.32, s.start[k] - travel, s.start[k] + travel),
                    2 | 3 => (0.26, (s.start[k] * 0.33).max(0.33), s.start[k] + travel),
                    4 => (
                        (0.38 / long.max(5.)).min(0.05),
                        s.start[k] - 0.65,
                        s.start[k] + 0.65,
                    ),
                    8 => (0.022, if s.group == 5 { 0.86 } else { 0.52 }, 1.),
                    _ => (0.032, 0., 1.),
                };
                let g = grad[k]
                    + if k >= 5 && k < 8 {
                        (s.p[k] - s.start[k]) * 0.44
                    } else {
                        0.
                    };
                // Preserve the woven silk, jewellery and catchlights when the
                // portrait is reduced. A pixel loss alone erases their edges.
                if (s.group == 5 && !left)
                    || (capacity.is_some() && (s.group == 7
                        || (!left && matches!(s.group, 3 | 4))
                        || (left && s.group == 4))) {
                    continue;
                }
                s.m[k] = 0.87 * s.m[k] + 0.13 * g;
                s.v[k] = 0.97 * s.v[k] + 0.03 * g * g;
                let lr = if iter >= 315 && s.group < 9 {
                    rate * 0.1
                } else {
                    rate
                };
                s.p[k] = (s.p[k] - step * lr * s.m[k] / (s.v[k].sqrt() + 0.00001)).clamp(low, high);
            }
        }
    }
    for s in shapes {
        println!(
            "{} {} {} {} {} {} {} {} {} {} {}",
            s.kind, s.group, s.p[0], s.p[1], s.p[2], s.p[3], s.p[4], s.p[5], s.p[6], s.p[7], s.p[8]
        );
    }
}
