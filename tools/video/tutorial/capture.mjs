// Plays the tutorial in a hidden browser and saves its pictures, with a list for ffmpeg.
//   node capture.mjs <work folder> <chrome>
// The pages are the app's own. Only their answers are made up here, and no photo library is involved.
import { createServer } from "node:http";
import { mkdir, readFile, rm, writeFile } from "node:fs/promises";
import { basename, dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import puppeteer from "puppeteer-core";

const FPS = 12.5, ZOOM = 1.5;
const here = dirname(fileURLToPath(import.meta.url)), project = resolve(here, "../../..");
const [work, chrome] = process.argv.slice(2);
if (!work || !chrome) throw new Error("Usage: node capture.mjs <work folder> <chrome>");

// Photo, reason and note of everything the model suggests, by group. The first of a similar group is the one that stays.
const groups = [
  ["Similar shots", ["dog", "keep"], ["dog-cropped", "ear cut off"], ["dog-dark", "same shot, too dark"], ["dog-moved", "same shot, blurred"]],
  ["Similar shots", ["sunset-1", "keep"], ["sunset-2", "same waves, overexposed"], ["sunset-3", "same waves, crooked"]],
  ["Blurry or badly exposed", ["blurry-1", "camera moved"], ["blurry-2", "out of focus"], ["blurry-3", "camera moved"]],
  ["Accidental shots", ["pocket", "inside a pocket"], ["floor", "the ground"]],
  ["Screenshots", ["screenshot", "chat about an appointment"]],
  ["Receipts, notes and other paperwork", ["receipt", "receipt of a shop"]],
  ["Low value", ["bridge-3", "nothing in particular"]],
];
const cards = groups.flatMap(([, ...rows]) => rows);
const others = JSON.parse(await readFile(join(here, "../photos.json"), "utf8")).map(photo => photo.name)
  .filter(name => !name.startsWith("sphynx") && !cards.some(([card]) => card === name));
const send = [...others, ...cards.map(([name]) => name)];
const names = [...cards.map(([name]) => name), "sphynx-1", "sphynx-2", ...send];
const date = index => new Date(Date.UTC(2026, 5, 3 + index % 24, 10, 20 + index % 30)).toISOString();

const review = {
  title: "2026",
  groups: groups.map(([section, ...rows], number) => ({
    id: `g${number}`, section, similar: section === "Similar shots",
    cards: rows.map(([name, note]) => ({
      id: names.indexOf(name), date: date(number * 3), video: false, duration: 0, locked: false, distinction: null, albums: [], hidden: false,
      verdict: note === "keep" ? "keep" : "delete", note: note === "keep" ? undefined : note,
    })),
  })),
};
const firstSent = cards.length + 2;
const check = {
  title: "2026", isDone: false, isBasic: false,
  pictures: [
    ...["sphynx-1", "sphynx-2"].map(name => ({ id: names.indexOf(name), hidden: true })),
    ...Array.from({ length: 60 }, (_, index) => ({ id: firstSent + index % send.length, hidden: false })),
  ].map((picture, index) => ({ ...picture, date: date(index % 24), video: false, passed: false })),
};

const types = { html: "text/html", js: "text/javascript", png: "image/png", jpg: "image/jpeg" };
async function answer(url) {
  const file = async path => ({ type: types[path.split(".").pop()], body: await readFile(path) });
  const json = value => ({ type: "application/json", body: JSON.stringify(value) });
  switch (url.pathname) {
    case "/check": case "/review": return file(join(project, "Sources/CleanKit/Web", `${basename(url.pathname)}.html`));
    case "/api/check": return json(check);
    case "/api/review": return json(review);
    case "/api/names": return json(Object.fromEntries(url.searchParams.get("ids").split(",").map(id => [id, `IMG_${4021 + Number(id)}.jpg`])));
    case "/api/approve": return json({ approved: 12, total: 13 });
    case "/preview": case "/large": return file(join(work, "photos", `${names[url.searchParams.get("id")]}.jpg`));
    case "/icon.png": return file(join(project, "docs/icon.png"));
    default:
      if (url.pathname.startsWith("/api/")) return json({ ok: true });
      if (url.pathname.startsWith("/shots/")) return file(join(work, "shots", basename(url.pathname)));
      return file(join(here, basename(url.pathname)));
  }
}
const server = createServer(async (request, response) => {
  try {
    const { type, body } = await answer(new URL(request.url, "http://localhost"));
    response.writeHead(200, { "Content-Type": type }).end(body);
  } catch (error) {
    if (!request.url.includes("favicon")) console.error(request.url, error.message);
    response.writeHead(404).end();
  }
});
await new Promise(ready => server.listen(0, "127.0.0.1", ready));

const frames = join(work, "tutorial");
await rm(frames, { recursive: true, force: true });
await mkdir(frames, { recursive: true });
const browser = await puppeteer.launch({ executablePath: chrome, args: ["--force-color-profile=srgb"] });
let total = 0;
try {
  const page = await browser.newPage();
  page.on("pageerror", error => { throw error; });
  await page.setViewport({ width: 960, height: 640, deviceScaleFactor: ZOOM });
  await page.goto(`http://127.0.0.1:${server.address().port}/tutorial/stage.html`);
  const list = ["ffconcat version 1.0"];
  for (let number = 0; ; number++) {
    const stay = await page.evaluate(() => window.advance());
    if (!stay) { list.push(list.at(-2)); break; }
    const name = `${String(number).padStart(4, "0")}.png`;
    await page.screenshot({ path: join(frames, name) });
    list.push(`file ${name}`, `duration ${stay / FPS}`);
    total += stay;
  }
  await writeFile(join(frames, "list.txt"), list.join("\n"));
} finally {
  await browser.close();
  server.close();
}
console.log(`${(total / FPS).toFixed(1)} seconds`);
