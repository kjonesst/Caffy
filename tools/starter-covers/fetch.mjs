// Downloads the covers onboarding shows when it can't reach Apple's chart:
// ten covers from the current top songs, as StarterCover1 to StarterCover10.
// Holiday songs are left out, as these may be seen at any time of year, and so
// are explicit ones.
//
//     node tools/starter-covers/fetch.mjs [country]
//
// Run it before a release so they don't get too old. The covers belong to
// their record labels.
import { mkdir, writeFile } from "node:fs/promises"
import { join } from "node:path"

const COUNT = 10
const country = process.argv[2] ?? "us"
const folder = join(import.meta.dirname, "../../Caffy/Assets.xcassets/Starter")
const info = { author: "xcode", version: 1 }

async function get(url) {
  const reply = await fetch(url)
  if (!reply.ok) throw new Error(`${reply.status} from ${url}`)
  return reply
}

const chart = await (await get(`https://rss.marketingtools.apple.com/api/v2/${country}/music/most-played/100/songs.json`)).json()
// Not every holiday song is marked as one.
const isHoliday = (song) => song.genres.some((genre) => genre.name === "Holiday") || /christmas|santa|rudolph|jingle|sleigh|snow/i.test(song.name)
const songs = chart.feed.results.filter((song) => !isHoliday(song) && !song.contentAdvisoryRating)
// Songs from one album share a cover.
const covers = [...new Set(songs.map((song) => song.artworkUrl100))].slice(0, COUNT)
if (covers.length < COUNT) throw new Error(`Only ${covers.length} different covers in the chart`)

// Everything is downloaded before anything is replaced.
const images = await Promise.all(covers.map(async (cover) => Buffer.from(await (await get(cover.replace("100x100bb", "300x300bb"))).arrayBuffer())))

await mkdir(folder, { recursive: true })
await writeFile(join(folder, "Contents.json"), JSON.stringify({ info }, null, 2) + "\n")
for (const [index, image] of images.entries()) {
  const name = `StarterCover${index + 1}`
  const set = join(folder, `${name}.imageset`)
  await mkdir(set, { recursive: true })
  await writeFile(join(set, `${name}.jpg`), image)
  await writeFile(join(set, "Contents.json"), JSON.stringify({ images: [{ filename: `${name}.jpg`, idiom: "universal" }], info }, null, 2) + "\n")
}
console.log(`${COUNT} covers, ${Math.round(images.reduce((sum, image) => sum + image.length, 0) / 1024)} KB`)
