// Independent foreground strokes, in the 1672 × 941 illustration coordinates.
(function () {
  'use strict'
  const { sin, cos, hypot, PI } = Math
  const tau = 2 * PI

  // Sample each cubic once. Arc length controls the wave delay, so the motion
  // doesn't speed up at short curls or at the join between two long strokes.
  function trace(path) {
    let x = path[0], y = path[1], length = 0
    const points = [{ x, y, u: 0 }]
    for (let i = 2; i < path.length; i += 6) {
      const [a, b, c, d, e, f] = path.slice(i, i + 6)
      const steps = Math.max(10, Math.ceil((hypot(x-a, y-b) + hypot(a-c, b-d) + hypot(c-e, d-f)) / 8))
      for (let n = 1; n <= steps; ++n) {
        const t = n / steps, s = 1 - t, p = points[points.length - 1]
        const px = s*s*s*x + 3*t*s*s*a + 3*t*t*s*c + t*t*t*e
        const py = s*s*s*y + 3*t*s*s*b + 3*t*t*s*d + t*t*t*f
        length += hypot(px - p.x, py - p.y)
        points.push({ x: px, y: py, u: length })
      }
      x = e
      y = f
    }
    for (const p of points) p.u /= length
    return points
  }

  // A palette gives the shadow, body, backlit side and rim. A negative
  // width places the rim on the other side of the stroke.
  function lock(colors, width, dx, dy, phase, path, silk = false) {
    const points = trace(path)
    const start = points[0], end = points[points.length - 1]
    return function (g, t) {
      const fine = Math.abs(width) < 2.1
      const wave = points.map(({ x, y, u }) => {
        const q = phase - 3.6 * u
        const gust = .66 * sin(2*t + q) + .26 * sin(3*t + 1.5*q) + .08 * sin(5*t + 2.5*q)
        const curl = .19 * cos(3*t + q * 1.3) + .1 * sin(t - u*4)
        const weight = u * u * (2 - u)
        return {
          x: x + weight * (dx*gust - dy*curl),
          y: y + weight * (dy*gust + dx*curl),
          u
        }
      })
      for (let i = 0; i < wave.length; ++i) {
        const p = wave[i], u = p.u
        const a = wave[i - 1] || p, b = wave[i + 1] || p
        const x = b.x - a.x, y = b.y - a.y
        const taper = Math.pow(sin(PI*u), silk ? .34 : .74)
        const turn = silk ? .13 + .87 * Math.abs(cos(9*u - .52*sin(2*t - 3*u + phase))) : 1
        const k = width * .5 * taper * turn / (hypot(x, y) || 1)
        p.nx = -y * k
        p.ny = x * k
      }
      function band(low, high, fill) {
        g.beginPath()
        g.moveTo(start.x, start.y)
        for (const p of wave) g.lineTo(p.x + p.nx*low, p.y + p.ny*low)
        for (let i = wave.length - 1; i > 0; --i) {
          const p = wave[i]
          g.lineTo(p.x + p.nx*high, p.y + p.ny*high)
        }
        g.closePath()
        g.fillStyle = fill
        g.fill()
      }
      const [shade, body, light, rim] = colors
      const paint = g.createLinearGradient(start.x, start.y, end.x, end.y)
      const shine = .43 + .12*cos(2*t + phase)
      paint.addColorStop(0, fine ? body : shade)
      paint.addColorStop(shine - .14, fine ? light : body)
      paint.addColorStop(shine, fine ? rim : light)
      paint.addColorStop(shine + .16, fine ? light : body)
      paint.addColorStop(.84, silk ? light : body)
      paint.addColorStop(1, silk ? body : rim)
      if (fine) {
        band(-1, 1, paint)
      } else {
        band(-1, 1, shade)
        band(-.72, .89, paint)
        band(.52, .97, light)
        band(.78, 1, rim)
        if (silk) {
          band(-.94, -.78, rim)
          band(.15, .23, light)
        }
      }
    }
  }

  // Pendants hang from a fixed knot. The lower link has its own inertia.
  function charm(x, y, length, lean, scale, colors, leaf = false) {
    const [edge, middle, facet, glint] = colors
    return function (g, t) {
      g.save()
      g.translate(x, y)
      g.rotate(lean + .13*sin(2*t + .5) + .07*sin(3*t - .35))
      g.scale(scale, scale)
      g.beginPath()
      g.moveTo(0, 0)
      g.quadraticCurveTo(2.8*sin(3*t), length*.6, 0, length)
      g.lineWidth = 2.3
      g.strokeStyle = edge
      g.stroke()
      g.lineWidth = 1.1
      g.strokeStyle = glint
      g.stroke()
      g.translate(0, length)
      g.rotate(.24*sin(2*t - .78) + .09*sin(3*t - 1.2))
      g.scale(.89 + .11*cos(3*t), 1)
      const grad = g.createLinearGradient(-6, 0, 6, 23)
      grad.addColorStop(0, glint)
      grad.addColorStop(.33, facet)
      grad.addColorStop(.65, middle)
      grad.addColorStop(1, glint)
      g.beginPath()
      g.moveTo(0, 0)
      if (leaf) {
        g.bezierCurveTo(-8, 4, -10, 14, 0, 27)
        g.bezierCurveTo(1, 19, 14, 12, 0, 0)
      } else {
        g.lineTo(-6.5, 11)
        g.lineTo(0, 25)
        g.lineTo(6.5, 11)
      }
      g.closePath()
      g.fillStyle = grad
      g.fill()
      g.strokeStyle = edge
      g.stroke()
      g.beginPath()
      g.moveTo(0, 2)
      g.lineTo(-5, 11)
      g.lineTo(0, 22)
      g.lineTo(-1, 11)
      g.closePath()
      g.fillStyle = glint
      g.fill()
      g.beginPath()
      g.arc(0, 0, 2.5, 0, tau)
      g.fill()
      g.stroke()
      g.restore()
    }
  }

  const midnight = ['#1a1231ce', '#392550', '#9873bc', '#e3caf9']
  const rose = ['#50204caf', '#ae437b', '#ed85b6', '#ffd2e4']
  const veil = ['#adb1f337', '#b1b5fc79', '#ede3ffad', '#fff4ffed']
  const lilac = ['#492553ac', '#884a98', '#db8de0', '#ffcfdf']
  const mauve = ['#793e76b0', '#c378bd', '#ffbad7', '#fff1cf']
  const frost = ['#454180a9', '#7772b5', '#c4c3ff', '#fff2e8']
  const sunset = ['#7569a3b8', '#b6aadf', '#f8dfe2', '#fff8eb']
  const ice = ['#9a769399', '#c2b6e1', '#ffe4da', '#fff9e9']
  const red = ['#631432ca', '#bb333e', '#fa7358', '#ffdda1']
  const ivory = ['#9374579a', '#e0cbbf', '#fff3cf', '#ffffed']
  const sprout = ['#5a612ca0', '#b9ba62', '#f4eb98', '#fff7bc']
  const gold = ['#935535', '#d38450', '#f9d391', '#fff2d2']
  const layers = {
    columbina: [
      // Low wind through the long locks above the lake. Both bound front
      // tresses are kept clear of the face and the crossed neckline.
      lock(midnight,-8, -37,40,.35,
        [1032,364, 942,550, 786,431, 660,535, 588,594, 531,520, 461,594]),
      lock(veil,2, -34,35,.73,
        [1000,395, 870,502, 786,370, 698,449, 628,501, 589,464, 518,490]),
      lock(midnight,-13,-22,49,1.2,
        [984,478, 867,613, 570,457, 462,586, 428,641, 418,687, 339,680]),
      lock(rose,6,-47,43,1.46,
        [991,511, 898,686, 631,472, 498,603, 417,681, 367,611, 320,660]),
      lock(midnight,1.7,-51,27,.7,
        [1042,431, 933,656, 679,501, 612,568, 532,638, 416,527, 352,625]),
      lock(rose,-11,-51,52,2.13,
        [943,563, 736,802, 631,552, 453,781, 418,826, 368,830, 324,803]),
      lock(rose,2,-32,37,1.7,
        [957,529, 848,684, 690,563, 612,694, 544,811, 441,679, 374,753]),
      lock(midnight,8,-29,62,2.65,
        [904,634, 751,719, 600,630, 482,825, 445,887, 404,884, 331,893]),
      lock(veil,1.3,-34,27,.1,[1051,195, 1035,274, 966,352, 878,315]),
      lock(rose,-4,5,18,.4,[1407,241, 1468,324, 1522,381, 1592,352]),
      lock(midnight,6,10,41,.9,[1440,311, 1524,488, 1663,393, 1711,467]),
      lock(rose,2,14,36,1.23,[1445,339, 1511,500, 1606,460, 1662,510]),
      lock(veil,12,-26,33,.2,[1023,706, 944,791, 833,748, 771,849, 698,969, 571,854, 493,915],true),
      lock(veil,3,-27,39,.5,[993,754, 879,803, 797,786, 709,893, 666,941, 605,914, 557,953])
    ],
    keqing: [
      lock(mauve, 5, -15, -30, .45,
        [989,198, 847,104, 767,44, 718,171]),
      lock(mauve, 1.5, -27, -23, .2,
        [948,173, 843,54, 757,77, 755,133]),
      lock(lilac, 9, -32, -42, .3,
        [974,314, 810,386, 704,156, 588,260, 533,309, 593,368, 646,339]),
      lock(mauve, 1.8, -39, -49, .48,
        [924,329, 822,345, 712,178, 602,233, 535,267, 548,314, 576,334]),
      lock(lilac, 10, -30, 56, .78,
        [910,426, 691,436, 769,170, 611,116, 562,99, 485,106, 463,165]),
      lock(mauve, 2, -42, 52, .94,
        [845,406, 735,381, 707,44, 540,108]),
      lock(lilac, -8, 28, 33, .55,
        [1394,179, 1514,250, 1576,381, 1506,464, 1478,497, 1424,486, 1401,464]),
      lock(mauve, 1.6, 30, 34, .29,
        [1449,227, 1623,369, 1522,502, 1442,503]),
      charm(1371,161, 27,-.43,.86,gold),
      lock(['#55285b7c','#9a57a2ca','#ffb8d6','#ffe4b6'], 16, -36, -47, .4,
        [1145,493, 1027,470, 916,568, 815,539, 708,508, 665,413, 553,469], true)
    ],
    ganyu: [
      lock(ice, -5, 20, -19, .25,
        [635,110, 708,147, 746,249, 819,219, 859,203, 848,153, 819,150]),
      lock(ice, -1.7, 23, -29, .08,
        [710,168, 786,247, 867,224, 865,178]),
      lock(ice, -4.6, 28, 17, .7,
        [763,253, 829,283, 842,421, 896,366]),
      lock(sunset, -9, 37, -34, .72,
        [921,513, 1034,546, 1126,357, 1198,491, 1221,534, 1200,548, 1174,559]),
      lock(ice, -2, 40, -34, .43,
        [945,523, 1039,510, 1131,362, 1225,496]),
      lock(sunset, -8, 22, -29, .3,
        [1003,638, 1126,622, 1227,470, 1323,620]),
      lock(ice, -1.8, 25, -39, .11,
        [1023,617, 1108,585, 1243,500, 1327,584]),
      lock(frost, 6, -20, -34, 1,
        [192,286, 99,254, 24,313, -25,270]),
      // Loose filaments follow the two existing tassel caps.
      lock(red, -4, -28, -12, .09, [204,491, 181,501, 172,574, 108,565]),
      lock(red, 2, -32, -13, .34, [213,492, 187,519, 151,621, 124,583]),
      lock(red, -4, -22, -7, .22, [260,448, 242,497, 315,518, 270,574]),
      lock(red, -12, 31, -51, .38,
        [1288,644, 1462,532, 1596,782, 1716,644], true)
    ],
    nahida: [
      lock(ivory, -6, 19, -26, .44,
        [623,127, 692,172, 723,198, 782,197, 804,197, 820,214, 823,231]),
      lock(ivory, -1.9, 25, -32, .18,
        [680,166, 746,225, 789,143, 837,223]),
      lock(ivory, -6, 23, -22, .32,
        [735,285, 773,312, 867,361, 787,408]),
      lock(ivory, -1.6, 20, -20, .6,
        [765,302, 849,344, 852,404, 804,423]),
      lock(ivory, 4, 14, 19, .8,
        [750,395, 784,454, 729,526, 679,526]),
      lock(ivory, -6, -29, 22, .93,
        [339,123, 236,53, 152,92, 158,153]),
      lock(ivory, 1.8, -19, 29, .57,
        [302,103, 238,45, 113,103, 121,166]),
      lock(ivory, 7, -26, -31, .61,
        [282,171, 185,222, 61,182, 15,317]),
      lock(sprout, 9, 27, 28, .43,
        [93,350, 37,466, 60,501, 140,555, 192,590, 101,653, 62,598]),
      lock(sprout, 1.9, 34, 33, .27,
        [97,414, 50,525, 208,512, 169,619]),
      lock(sprout, -7, 27, 23, .95,
        [199,493, 286,535, 284,659, 165,665]),
      lock(ivory, 1.7, 18, 23, .71,
        [222,354, 189,440, 273,473, 244,526]),
      charm(270,345, 38,-.12,1.17,['#805e29','#91ac38','#dfef81','#fff1ae'],true)
    ]
  }
  globalThis.drawBreeze = function drawBreeze(ctx, key, seconds) {
    const strokes = layers[key]
    if (!Array.isArray(strokes)) return
    const t = tau * ((seconds || 0) % 12) / 12
    ctx.save()
    try {
      ctx.lineJoin = 'round'
      for (const stroke of strokes) stroke(ctx, t)
    } finally {
      ctx.restore()
    }
  }
})()
