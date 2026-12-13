// Makes the small food pictures the manager dashboard shows
// (assets/images/menu_thumbs/<item id>.webp). Run it after changing a menu
// photo:  node tools/make_menu_thumbs.js
// Uses Microsoft Edge (or CHROME_PATH) to do the resizing.
"use strict";

const fs = require("node:fs");
const http = require("node:http");
const os = require("node:os");
const path = require("node:path");
const {spawn} = require("node:child_process");

const root = path.resolve(__dirname, "..");
const images = path.join(root, "assets", "images");
const out = path.join(images, "menu_thumbs");
const browser = process.env.CHROME_PATH ||
  "C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe";

// The cut-out version is used when there is one, like displayAssetPath.
const menu = fs.readFileSync(
  path.join(root, "lib/features/home/data/sample_menu.dart"), "utf8");
const items = [...menu.matchAll(/id: '([^']+)'[\s\S]*?assets\/images\/([^']+)'/g)]
  .map(([, id, file]) => {
    const cutout = file.replace(/(?<!-cutout)\.webp$/, "-cutout.webp");
    return {id, file: fs.existsSync(path.join(images, cutout)) ? cutout : file};
  });

const page = `<script type="module">
const side = 144;
for (const {id, file} of ${JSON.stringify(items)}) {
  const picture = await createImageBitmap(await (await fetch("/image/" + file)).blob());
  const scale = side / Math.max(picture.width, picture.height);
  const canvas = new OffscreenCanvas(side, side);
  const context = canvas.getContext("2d");
  context.imageSmoothingQuality = "high";
  const [w, h] = [picture.width * scale, picture.height * scale];
  context.drawImage(picture, (side - w) / 2, (side - h) / 2, w, h);
  const blob = await canvas.convertToBlob({type: "image/webp", quality: .82});
  await fetch("/thumb/" + id, {method: "POST", body: blob});
}
await fetch("/done");
</script>`;

const profile = fs.mkdtempSync(path.join(os.tmpdir(), "menu-thumbs-"));
fs.mkdirSync(out, {recursive: true});
let saved = 0;
let edge;
const server = http.createServer(async (req, res) => {
  const [, kind, name] = decodeURIComponent(req.url).split("/");
  if (kind === "image" && items.some((item) => item.file === name)) {
    return res.end(fs.readFileSync(path.join(images, name)));
  }
  if (kind === "thumb" && items.some((item) => item.id === name)) {
    const parts = [];
    for await (const part of req) parts.push(part);
    fs.writeFileSync(path.join(out, `${name}.webp`), Buffer.concat(parts));
    saved++;
    return res.end();
  }
  if (kind === "done") {
    res.end();
    console.log(`Saved ${saved} of ${items.length} pictures.`);
    edge.kill();
    process.exit(saved === items.length ? 0 : 1);
  }
  res.setHeader("Content-Type", "text/html");
  res.end(page);
}).listen(0, "127.0.0.1", () => {
  edge = spawn(browser, ["--headless=new", "--disable-gpu", "--no-first-run",
    `--user-data-dir=${profile}`, `http://127.0.0.1:${server.address().port}/`]);
});
setTimeout(() => {
  console.error(`Stopped after ${saved} pictures.`);
  edge.kill();
  process.exit(1);
}, 60000);
