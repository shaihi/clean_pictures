"use strict";
// The tutorial as one generator. Every `yield n` is a picture that stays for n frames; capture.mjs takes them one by one.
const $ = id => document.getElementById(id);
const wait = ms => new Promise(resolve => setTimeout(resolve, ms));
const shotSize = { button: 75, row: 94 }; // height of the button in the pictures of the window, before scaling
const scale = 880 / 960;
let pointer = { x: 560, y: 470 };

function place() { $("cursor").style.transform = `translate(${pointer.x}px, ${pointer.y}px)`; }

async function ready(root = document) {
  const images = [...root.querySelectorAll("img")].filter(image => image.src && image.loading !== "lazy");
  await Promise.all(images.map(image => image.decode().catch(() => {})));
  await wait(30);
}

async function screen(name, button, { row = true, red = false, ring = false, plain = false } = {}) {
  $("screen").src = `/shots/${name}.png`;
  $("button").hidden = !button && !ring;
  $("button").textContent = button ?? "";
  $("button").className = ring ? "review" : red ? "press red" : plain ? "press plain" : "press";
  $("button").style.top = `${(row ? shotSize.row : shotSize.button) * scale}px`;
  await ready();
}

function step(number, caption) {
  [...$("steps").children].forEach((element, index) => { element.className = index + 1 < number ? "done" : index + 1 === number ? "now" : ""; });
  $("caption").textContent = caption;
}

/// The middle of an element on the stage, also of one inside the page window.
function middle(element) {
  const area = element.getBoundingClientRect();
  const point = { x: area.left + area.width / 2, y: area.top + area.height / 2 };
  if (element.ownerDocument === document) return point;
  const frame = $("page").getBoundingClientRect(), zoom = frame.width / $("page").offsetWidth;
  return { x: frame.left + point.x * zoom, y: frame.top + point.y * zoom };
}

async function* moveTo(element, frames = 7) {
  const from = pointer, to = middle(element);
  for (let frame = 1; frame <= frames; frame++) {
    const t = frame / frames, eased = t * t * (3 - 2 * t);
    pointer = { x: from.x + (to.x - from.x) * eased, y: from.y + (to.y - from.y) * eased };
    place();
    yield 1;
  }
}

async function* click(element, action = () => element.click()) {
  yield* moveTo(element);
  yield 2;
  element.classList.add("down");
  Object.assign($("ring").style, { left: `${pointer.x}px`, top: `${pointer.y}px` });
  $("ring").hidden = false;
  yield 2;
  $("ring").hidden = true;
  element.classList.remove("down");
  await action();
  await wait(90);
}

/// Out of the way of what appears where the button was.
async function* stepAside() {
  for (let frame = 0; frame < 3; frame++) { pointer = { x: pointer.x - 6, y: pointer.y + 24 }; place(); yield 1; }
}

async function open(url, width, title) {
  $("pageTitle").textContent = title;
  const zoom = 880 / width;
  Object.assign($("page").style, { width: `${width}px`, height: `${486 / zoom}px`, transform: `scale(${zoom})` });
  await new Promise(resolve => { $("page").onload = resolve; $("page").src = url; });
  await wait(300);
  $("pageWindow").hidden = false;
  await ready($("page").contentDocument);
}

const page = () => $("page").contentDocument;

async function* press(key, label, frames = 3) {
  $("key").textContent = label;
  $("key").hidden = false;
  $("key").classList.add("down");
  page().dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true }));
  await wait(90);
  await ready(page());
  yield frames;
  $("key").classList.remove("down");
}

async function* tutorial() {
  await screen("start", "Scan", { row: false, plain: true });
  place();
  yield 22;
  $("title").hidden = true;

  step(1, "Press Scan. Your Mac groups similar shots.");
  yield 12;
  yield* click($("button"), () => screen("scan-00"));
  yield* stepAside();
  for (let count = 0; count <= 16; count += 1) { await screen(`scan-${String(count).padStart(2, "0")}`); yield 1; }

  step(2, "Before anything is sent, your Mac looks for private photos");
  await screen("scanned", "Review hidden");
  yield 8;
  yield* click($("button"), () => screen("look-00"));
  yield* stepAside();
  for (let count = 0; count <= 8; count += 1) { await screen(`look-0${count}`); yield 1; }
  await open("/check?period=2026&t=demo", 1040, "Hidden photos of 2026");
  step(2, "Hairless cats are a false alarm: select them…");
  yield 16;
  const cats = [...page().querySelectorAll(".tile:not([hidden]) .choose")];
  for (const cat of cats) { yield* click(cat); yield 2; }
  step(2, "…and move them to the photos that may be sent");
  yield 3;
  yield* click(page().getElementById("move"));
  yield 4;
  yield* click(page().getElementById("tabSend"));
  [...page().querySelectorAll("img")].forEach(image => { image.loading = "eager"; });
  await wait(500);
  step(2, "Look through the rest. Nothing leaves your Mac until you press Send.");
  yield 22;
  yield* click(page().getElementById("continue"));
  $("pageWindow").hidden = true;

  step(3, "Claude, GPT or Gemini suggests what to delete, on your own plan");
  for (let count = 0; count < 12; count += 1) { await screen(`filter-${String(count).padStart(2, "0")}`); yield count ? 4 : 8; }

  step(4, "Now you decide");
  await screen("filtered", null, { ring: true });
  yield 6;
  yield* click($("button"), () => {});
  await open("/review?period=2026&t=demo", 1000, "Review 2026");
  page().defaultView.focus();
  step(4, "Similar shots side by side: the best one stays, the rest has a reason");
  yield 32;
  step(4, "Enter accepts the group and opens the next");
  yield* press("Enter", "Enter ⏎"); yield 14;
  yield* press("Enter", "Enter ⏎"); yield 12;
  step(4, "Too cute to delete? Choose it and press Space to keep it.");
  yield 8;
  yield* press("ArrowRight", "→"); yield 5;
  yield* press(" ", "Space"); yield 16;
  step(4, "One key per group makes it fast");
  while (page().querySelector(".card")) { yield* press("Enter", "Enter ⏎", 2); yield 6; }
  $("key").hidden = true;
  step(4, "Approve saves your list. Still, nothing is deleted.");
  yield 8;
  yield* click(page().getElementById("approve"));
  yield 14;
  $("pageWindow").hidden = true;

  step(5, "Press Delete, and macOS asks once more");
  await screen("approved", "Delete 12", { red: true });
  yield 10;
  yield* click($("button"), () => {});
  await screen("deleting");
  $("dialog").hidden = false;
  yield 12;
  yield* click($("allow"), () => {});
  $("dialog").hidden = true;
  step(6, "Done. They stay in Recently Deleted for about 30 days.");
  pointer = { x: 560, y: 470 };
  place();
  // The app-shots are 30 a second, these pictures 12.5.
  for (let frame = 0; frame < 42; frame += 1) { await screen(`flight-${String(Math.round(frame * 2.4)).padStart(3, "0")}`); yield 1; }
  await screen("deleted");
  yield 14;
  step(6, "Rather a bit at a time? Go month by month.");
  yield 6;
  yield* click($("months"), async () => {
    $("years").className = ""; $("months").className = "on";
    await screen("by-month");
  });
  yield 14;
  step(6, "Finished months shrink to a strip, finished years to a row");
  yield 34;
  step(6, "Favorites and edited photos stay, unless you allow them in Settings");
  yield 6;
  yield* click($("gear"), () => { $("settings").hidden = false; });
  yield 44;
}

const run = tutorial();
/// Goes to the next picture and tells how many frames it stays, or 0 at the end.
window.advance = async () => { const { value, done } = await run.next(); return done ? 0 : value; };
