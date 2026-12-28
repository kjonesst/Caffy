// Renders the landing page's drawings for onboarding's scenes, by day and by
// night, into Caffy/Assets.xcassets/Onboarding. See README.md.
//
//   node tools/onboarding-scenes/generate.mjs [path to Caffy-landing]
//
// The scenes are the landing page's own (public/scenes/*.svg), cut into the
// layers its scripts/render-scene-layers.mjs makes, so each can move. The
// drawing code is adapted from that script; its boxes, in the drawing's
// units, are repeated in the Swift scenes (Views/Onboarding/Scenes).

import { mkdir, readFile, rm, writeFile } from "node:fs/promises"
import { createRequire } from "node:module"
import { resolve } from "node:path"
import { fileURLToPath } from "node:url"

const ROOT = fileURLToPath(new URL("../../", import.meta.url))
const LANDING = resolve(process.argv[2] ?? `${ROOT}../Caffy-landing`)
const OUT = `${ROOT}Caffy/Assets.xcassets/Onboarding`

// The landing page's own copy of sharp (it renders SVG with librsvg).
const sharp = createRequire(`${LANDING}/package.json`)("sharp")

/** Pixels per drawing unit. Boxes use even numbers, so they stay whole. */
const SCALE = 1.5

const DAY = {
  ink: "#1c1c1c", red: "#e5533d", sea: "#7fb7a4", sand: "#efe4cf",
  hills: "#5a5b2e", ground: "#f2b545", road: "#efe4cf",
}
const NIGHT = {
  ink: "#efe4cf", red: "#f06a52", sea: "#2a5a52", sand: "#574c3c",
  hills: "#3b3f2a", ground: "#8f6a2c", road: "#3a342c",
  // The sun is a moon. A little deeper than the ink, so its ring shows on it.
  moon: "#e6d8b4", crater: "#cbb88c",
}
const line = (c) => `fill="none" stroke="${c.ink}" stroke-width="7" stroke-linecap="round" stroke-linejoin="round"`

let total = 0

/** Saves a picture as one image set, with its night version if it has one. */
async function save(name, day, night) {
  const dir = `${OUT}/${name}.imageset`
  await mkdir(dir, { recursive: true })
  const images = [{ idiom: "universal", scale: "1x" }]
  for (const [picture, suffix] of [[day, ""], [night, "-night"]]) {
    if (!picture) continue
    const filename = `${name}${suffix}@2x.png`
    // Flat colours, so a small palette is enough and keeps the files small.
    const info = await picture.png({ palette: true, colours: 64, compressionLevel: 9, effort: 10 }).toFile(`${dir}/${filename}`)
    total += info.size
    const dark = suffix ? { appearances: [{ appearance: "luminosity", value: "dark" }] } : {}
    images.push({ ...dark, filename, idiom: "universal", scale: "2x" })
  }
  images.push({ idiom: "universal", scale: "3x" })
  await writeFile(`${dir}/Contents.json`, JSON.stringify({ images, info: { author: "xcode", version: 1 } }, null, 2) + "\n")
}

// --------------------------------------------------------------- scenes ----

/** How far each boil frame nudges the wobble's noise. Frame 0 is the scene's own. */
const BOIL = [[0, 0], [14, 9], [-10, 13]]

/**
 * One layer, cropped to `box`. It is drawn over all of `region` plus a margin
 * first, because the wobble pulls in drawing from a few units away.
 */
async function draw(box, body, [dx, dy] = BOIL[0], region = box) {
  const pad = 40
  const c = { x: region.x - pad, y: region.y - pad, w: region.w + pad * 2, h: region.h + pad * 2 }
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${c.x} ${c.y} ${c.w} ${c.h}" width="${c.w * SCALE}" height="${c.h * SCALE}">
<defs><filter id="w" filterUnits="userSpaceOnUse" x="${c.x}" y="${c.y}" width="${c.w}" height="${c.h}">
<feTurbulence type="fractalNoise" baseFrequency="0.012" numOctaves="2" seed="4" result="n"/>
<feOffset in="n" dx="${dx}" dy="${dy}" result="m"/>
<feDisplacementMap in="SourceGraphic" in2="m" scale="9" xChannelSelector="R" yChannelSelector="G"/>
</filter></defs><g filter="url(#w)">${body}</g></svg>`
  const drawn = await sharp(Buffer.from(svg), { limitInputPixels: false }).png().toBuffer()
  return sharp(drawn).extract({
    left: (box.x - c.x) * SCALE, top: (box.y - c.y) * SCALE, width: box.w * SCALE, height: box.h * SCALE,
  })
}

/** `body` takes the colours and returns the drawing. */
async function layer(name, box, body, region) {
  await save(name, await draw(box, body(DAY), BOIL[0], region), await draw(box, body(NIGHT), BOIL[0], region))
}

/** Three frames of one drawing, its lines a little different in each. */
async function boil(name, box, body, region) {
  for (const [i, offset] of BOIL.entries()) {
    await save(`${name}${i}`, await draw(box, body(DAY), offset, region), await draw(box, body(NIGHT), offset, region))
  }
}

/** A square around a circle's centre, so the image turns in place. */
const around = (cx, cy, half) => ({ x: cx - half, y: cy - half, w: half * 2, h: half * 2 })

/** The moon's craters: x, y and radius. All above the sea, which hides the rest. */
const CRATERS = [[1128, 478, 50], [1000, 428, 24], [1222, 600, 62], [1066, 604, 32], [1196, 428, 18], [946, 540, 40], [1322, 640, 22]]

/** The hero's sunset. Frame 1440 × 860. At night, a moon rises instead. */
async function sunset() {
  const disc = (fill) => `<circle cx="1052" cy="690" r="330" fill="${fill}"/>`
  const craters = CRATERS.map(([x, y, r]) => `<circle cx="${x}" cy="${y}" r="${r}"/>`).join("")
  const sun = around(1052, 690, 346)
  await save("SunsetSun", await draw(sun, disc(DAY.red)), await draw(sun, `${disc(NIGHT.moon)}<g fill="${NIGHT.crater}">${craters}</g>`))
  await layer("SunsetSunRing", around(1042, 684, 346), (c) => `<circle cx="1042" cy="684" r="330" ${line(c)}/>`)
  // Day only: at night the app draws stars.
  await save("SunsetBird1", await draw({ x: 744, y: 278, w: 84, h: 36 }, `<path d="M760 300q14-16 26 0 12-16 26 0" ${line(DAY)}/>`))
  await save("SunsetBird2", await draw({ x: 804, y: 230, w: 72, h: 34 }, `<path d="M820 250q10-12 20 0 10-12 20 0" ${line(DAY)}/>`))
  const glint = (d) => (c) => `<path d="${d}" stroke="${c.moon ?? c.red}" stroke-width="11" stroke-linecap="round"/>`
  await layer("SunsetGlint1", { x: 800, y: 734, w: 460, h: 32 }, glint("M820 750h420"))
  await layer("SunsetGlint2", { x: 860, y: 760, w: 340, h: 32 }, glint("M880 776h300"))
  await save("SunsetSea", await seaTile(DAY), await seaTile(NIGHT))
  await layer(
    "SunsetSand",
    { x: 0, y: 768, w: 1440, h: 92 },
    (c) => `<path d="M-40 816q220-40 470-8t480 4 570-14v120H-40z" fill="${c.sand}"/>
<path d="M-40 816q220-40 470-8t480 4 570-14" ${line(c)}/>
<path d="M60 842q16-8 32 0M700 838q16-8 32 0" ${line(c)}/>`,
    { x: -40, y: 760, w: 1520, h: 200 },
  )
}

// The sea is a tile that repeats with no seam: three periods are drawn, then
// wobbled by noise that repeats every period, and the middle one is kept.
const P = 1440
const SEA_BOX = { x: 0, y: 706, w: P, h: 154 }

/** Smooth value noise in -1..1 that repeats every `cells` lattice cells across. */
function periodicNoise(cells, seed) {
  const hash = (i, j) => {
    let h = (((i % cells) + cells) % cells) * 374761393 + j * 668265263 + seed * 2246822519
    h = Math.imul(h ^ (h >>> 13), 1274126177)
    return (((h ^ (h >>> 16)) >>> 0) / 0xffffffff) * 2 - 1
  }
  const fade = (t) => t * t * t * (t * (t * 6 - 15) + 10)
  const spacing = P / cells
  return (x, y) => {
    const i = Math.floor(x / spacing)
    const j = Math.floor(y / spacing)
    const u = fade(x / spacing - i)
    const v = fade(y / spacing - j)
    const top = hash(i, j) + (hash(i + 1, j) - hash(i, j)) * u
    const bottom = hash(i, j + 1) + (hash(i + 1, j + 1) - hash(i, j + 1)) * u
    return top + (bottom - top) * v
  }
}

async function seaTile(colours) {
  const period = (dx) => `<g transform="translate(${dx} 0)">
<rect x="0" y="722" width="${P}" height="200" fill="${colours.sea}"/>
<path d="M120 764q24-14 48 0t48 0M470 752q24-14 48 0t48 0M1330 756q22-13 44 0t44 0" ${line(colours)}/></g>`
  const c = { x: -P, y: SEA_BOX.y - 20, w: 3 * P, h: SEA_BOX.h + 40 }
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${c.x} ${c.y} ${c.w} ${c.h}" width="${c.w * SCALE}" height="${c.h * SCALE}">
${[-P, 0, P].map(period).join("")}<path d="M${-P - 10} 722H${2 * P + 10}" ${line(colours)}/></svg>`
  const { data: src, info } = await sharp(Buffer.from(svg), { limitInputPixels: false })
    .ensureAlpha().raw().toBuffer({ resolveWithObject: true })

  const noise = [17, 34].map((cells, k) => [periodicNoise(cells, 11 + k), periodicNoise(cells, 23 + k)])
  const channel = (n, x, y) => 0.24 * noise[0][n](x, y) + 0.12 * noise[1][n](x, y)

  const w = SEA_BOX.w * SCALE
  const h = SEA_BOX.h * SCALE
  const dst = Buffer.alloc(w * h * 4)
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      const ux = SEA_BOX.x + x / SCALE
      const uy = SEA_BOX.y + y / SCALE
      const px = (ux + 9 * channel(0, ux, uy) - c.x) * SCALE
      const py = (uy + 9 * channel(1, ux, uy) - c.y) * SCALE
      // The source there, blended from its four nearest pixels, premultiplied.
      const x0 = Math.floor(px), y0 = Math.floor(py), ax = px - x0, ay = py - y0
      const sum = [0, 0, 0, 0]
      for (const [dx, dy, share] of [[0, 0, (1 - ax) * (1 - ay)], [1, 0, ax * (1 - ay)], [0, 1, (1 - ax) * ay], [1, 1, ax * ay]]) {
        const sx = Math.min(info.width - 1, Math.max(0, x0 + dx))
        const sy = Math.min(info.height - 1, Math.max(0, y0 + dy))
        const i = (sy * info.width + sx) * 4
        const alpha = (src[i + 3] / 255) * share
        for (let k = 0; k < 3; k++) sum[k] += src[i + k] * alpha
        sum[3] += alpha
      }
      const i = (y * w + x) * 4
      for (let k = 0; k < 3; k++) dst[i + k] = sum[3] ? sum[k] / sum[3] : 0
      dst[i + 3] = sum[3] * 255
    }
  }
  return sharp(dst, { raw: { width: w, height: h, channels: 4 } })
}

/** The mountain road. Frame 1440 × 760; the sky is drawn by the app. */
async function road() {
  // The last slope carries on past the frame, where the landing page's stops
  // just short of it: an iPad shows the whole width.
  const ridge = "M-40 520L150 340l70 60 150-160 150 170 90-70 160 150 170-210 120 130 90-80 190 190 180-80"
  await boil(
    "RoadMountains",
    { x: 0, y: 224, w: 1440, h: 376 },
    (c) => `<path d="${ridge}v320H-40z" fill="${c.hills}"/>
<path d="${ridge}M370 240l18 60 40 30M940 280l20 70 44 30M150 340l14 50" ${line(c)}/>`,
    { x: -40, y: 200, w: 1520, h: 440 },
  )
  await layer(
    "RoadGround",
    { x: 0, y: 460, w: 1440, h: 300 },
    (c) => `<path d="M-40 560q300-90 700-30t820-20v300H-40z" fill="${c.ground}"/><path d="M-40 560q300-90 700-30t820-20" ${line(c)}/>`,
    { x: -40, y: 440, w: 1520, h: 380 },
  )
  await boil(
    "RoadLane",
    { x: 500, y: 520, w: 440, h: 240 },
    (c) => `<path d="M700 534L520 800h400L760 537z" fill="${c.road}"/><path d="M700 534L520 800M760 537l160 263" ${line(c)}/>`,
    { x: 480, y: 500, w: 480, h: 320 },
  )
  await layer("RoadMark", { x: 714, y: 546, w: 28, h: 40 }, (c) => `<path d="M728 554v24" ${line(c)}/>`)
  await boil("RoadPlantLeft", { x: 200, y: 434, w: 106, h: 116 }, (c) => `<path d="M250 540v-54m0 16q-30-4-34-34 32-6 36 18 0-30 30-36 10 34-32 50" ${line(c)}/>`)
  await boil("RoadPlantRight", { x: 1092, y: 390, w: 128, h: 140 }, (c) => `<path d="M1150 520v-70m0 20q-40-6-44-44 40-8 46 24 0-40 40-48 14 44-42 64" ${line(c)}/>`)
}

// --------------------------------------------------------------- people ----

/** Who is used: ScenePerson in the app names the same ones. */
const PEOPLE = [13, 78, 68, 8, 31, 37, 17, 66, 103, 87, 101, 27, 79, 4]
/** The part of the drawings' 240 × 324 page that is kept, the same for everyone. */
const BUST = { x: -21, y: 8, w: 282, h: 282 }
/** The shrug's hands reach past the page. */
const WIDE = { 68: { x: -48, y: 8, w: 336, h: 282 } }

async function people() {
  await Promise.all(PEOPLE.map(async (n) => {
    const box = WIDE[n] ?? BUST
    const svg = await readFile(`${LANDING}/assets/busts/headphones/peep-${n}.svg`, "utf8")
    const art = svg.slice(svg.indexOf(">", svg.indexOf("<svg")) + 1, svg.lastIndexOf("</svg>"))
    const page = (filter) => sharp(Buffer.from(`<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="${box.x} ${box.y} ${box.w} ${box.h}" width="${box.w * 2}" height="${box.h * 2}">
<defs><filter id="cut" filterUnits="userSpaceOnUse" x="${box.x}" y="${box.y}" width="${box.w}" height="${box.h}">
<feMorphology in="SourceAlpha" operator="erode" radius="0.5" result="clean"/><feMorphology in="clean" operator="dilate" radius="2.5" result="fat"/><feFlood flood-color="${NIGHT.ink}"/>
<feComposite in2="fat" operator="in" result="edge"/><feMerge><feMergeNode in="edge"/><feMergeNode in="SourceGraphic"/></feMerge></filter></defs>
<g ${filter}>${art}</g></svg>`))
    // At night, a cream edge like a cut-out keeps dark hair and shirts off the dark.
    // The erode first drops stray specks, which the edge would turn into dots.
    await save(`Person${n}`, page(""), page(`filter="url(#cut)"`))
  }))
}

// --------------------------------------------------------------- prints ----

/** The small drawn prints. They're printed pictures, so night doesn't change them. */
async function prints() {
  for (const [name, file] of [["PrintSunset", "sunset"], ["PrintGig", "gig"]]) {
    const svg = await readFile(`${LANDING}/public/prints/${file}.svg`)
    await save(name, sharp(svg, { density: 72 * 4 }).resize(400, 400))
  }
}

await rm(OUT, { recursive: true, force: true })
await mkdir(OUT, { recursive: true })
await writeFile(`${OUT}/Contents.json`, JSON.stringify({ info: { author: "xcode", version: 1 } }, null, 2) + "\n")
await Promise.all([sunset(), road(), people(), prints()])
console.log(`${(total / 1024 / 1024).toFixed(2)} MB in ${OUT}`)
