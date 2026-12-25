#!/usr/bin/env node
// App Store images from real app captures (captures/). Run: node store/screenshots/make.mjs
// Needs Node 22+ and a Chromium browser (set BROWSER to override). No packages.
// Retake captures from the store build; never add a screen the store build doesn't have.
import { spawn } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const here = fileURLToPath(new URL(".", import.meta.url));
const font = pathToFileURL(join(here, "../../design/fonts/SofiaSansExtraCondensed-Bold.ttf")).href;
const browserPath = process.env.BROWSER ?? "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser";

// iPhone 6.3" (required) and 6.9". https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications
const PHONE = [[1206, 2622], [1320, 2868]];
const WATCH = [416, 496]; // Series 10/11/12, the size the captures were taken at
const C = { base: "#0D1012", ink: "#ECF1F0", muted: "#9BA6AB", accent: "#FF7A45", edge: "#5E686E" };

// capture, headline, line under it
// The You screen is left out until its capture lists "Your entries" outside "Only on your devices".
const SHOTS = [
  ["logged", "Eyes met? Tap once.", "Then own up: did you go say hi?"],
  ["recap-end", "Your day, the movie.", "A short recap to keep, share or post."],
  ["recap-10-14.00", "You actually went.", "3 points for walking over, even if it's a no."],
  ["feed", "Friends, by invite.", "They see your counts and the days you post."],
  ["board-week", "Bragging rights.", "1 point for noticing, 3 for walking over."],
  ["today", "Your day on one line.", "Ring: you noticed. Dot: you said hi."],
];
const WATCH_SHOTS = ["watch-home", "watch-logged"];

const capture = (name) => pathToFileURL(join(here, "captures", `${name}.png`)).href;

const phonePage = (w, h, name, head, sub) => {
  const u = (n) => `${(n * w) / 1206}px`;
  return `<!doctype html><meta charset="utf-8"><style>
@font-face{font-family:D;src:url("${font}")}
*{margin:0;padding:0;box-sizing:border-box}
body{width:${w}px;height:${h}px;overflow:hidden;background:${C.base};color:${C.ink};position:relative}
h1{position:absolute;left:${u(80)};right:${u(80)};top:${u(110)};font:700 ${u(132)}/1 D;white-space:nowrap}
p{position:absolute;left:${u(80)};right:${u(80)};top:${u(276)};font:400 ${u(44)}/1.3 -apple-system,system-ui;color:${C.muted};white-space:nowrap}
i{position:absolute;left:${u(80)};top:${u(380)};width:${u(96)};height:${u(8)};background:${C.accent}}
img{position:absolute;left:50%;transform:translateX(-50%);bottom:${u(72)};height:${u(2100)};border-radius:${u(96)};border:${u(3)} solid ${C.edge}}
</style><h1>${head}</h1><p>${sub}</p><i></i><img src="${capture(name)}">`;
};

const watchPage = (name) =>
  `<!doctype html><body style="margin:0;background:#000"><img src="${capture(name)}" width="${WATCH[0]}" height="${WATCH[1]}" style="display:block">`;

// Fails the run if text is wider than its box or the capture did not load.
const CHECK = `(async () => {
  await document.fonts.ready;
  await Promise.all([...document.images].map((i) => i.decode()));
  return [...document.querySelectorAll("h1,p")].filter((e) => e.scrollWidth > e.clientWidth).map((e) => e.textContent);
})()`;

async function main() {
  const tmp = mkdtempSync(join(tmpdir(), "shots-"));
  const profile = join(tmp, "profile");
  const browser = spawn(browserPath, ["--headless=new", `--user-data-dir=${profile}`, "--no-first-run",
    "--disable-gpu", "--disable-extensions", "--disable-background-networking", "--allow-file-access-from-files",
    "--hide-scrollbars", "--remote-debugging-port=0", "about:blank"], { stdio: "ignore" });
  let socket;
  try {
    const portFile = join(profile, "DevToolsActivePort");
    for (let i = 0; !existsSync(portFile) || !readFileSync(portFile, "utf8").includes("\n"); i++) {
      if (i > 300) throw new Error("browser did not start");
      await new Promise((r) => setTimeout(r, 100));
    }
    const [port, path] = readFileSync(portFile, "utf8").trim().split("\n");
    socket = new WebSocket(`ws://127.0.0.1:${port}${path}`);
    await new Promise((ok, no) => { socket.onopen = ok; socket.onerror = no; });
    let next = 0;
    const waiting = new Map();
    socket.onmessage = ({ data }) => {
      const m = JSON.parse(data);
      const w = waiting.get(m.id);
      if (w) { waiting.delete(m.id); m.error ? w.no(new Error(m.error.message)) : w.ok(m.result); }
    };
    const send = (method, params = {}, sessionId) => new Promise((ok, no) => {
      const id = ++next;
      waiting.set(id, { ok, no });
      socket.send(JSON.stringify({ id, method, params, sessionId }));
      setTimeout(() => no(new Error(`${method} timed out`)), 30000).unref();
    });

    const { targetId } = await send("Target.createTarget", { url: "about:blank" });
    const { sessionId } = await send("Target.attachToTarget", { targetId, flatten: true });

    const shoot = async (html, [width, height], out) => {
      const src = join(tmp, "page.html");
      writeFileSync(src, html);
      await send("Emulation.setDeviceMetricsOverride", { width, height, deviceScaleFactor: 1, mobile: false }, sessionId);
      await send("Page.navigate", { url: pathToFileURL(src).href }, sessionId);
      for (let i = 0; ; i++) {
        const { result } = await send("Runtime.evaluate",
          { expression: `location.protocol === "file:" && document.readyState === "complete"`, returnByValue: true }, sessionId);
        if (result.value) break;
        if (i > 100) throw new Error(`${out}: page did not load`);
        await new Promise((r) => setTimeout(r, 100));
      }
      const { result, exceptionDetails } = await send("Runtime.evaluate",
        { expression: CHECK, awaitPromise: true, returnByValue: true }, sessionId);
      if (exceptionDetails) throw new Error(`${out}: image did not load`);
      if (result.value.length) throw new Error(`${out}: text too wide: ${result.value}`);
      const { data } = await send("Page.captureScreenshot", { format: "png" }, sessionId);
      const png = Buffer.from(data, "base64");
      // App Store Connect refuses alpha: IHDR colour type 2 is plain RGB.
      const [pw, ph, type] = [png.readUInt32BE(16), png.readUInt32BE(20), png[25]];
      if (pw !== width || ph !== height || type !== 2) throw new Error(`${out}: ${pw}x${ph} colour type ${type}`);
      writeFileSync(out, png);
    };

    rmSync(join(here, "out"), { recursive: true, force: true });
    let count = 0;
    for (const size of PHONE) {
      const folder = join(here, "out", `iphone-${size.join("x")}`);
      mkdirSync(folder, { recursive: true });
      for (const [n, [name, head, sub]] of SHOTS.entries()) {
        await shoot(phonePage(...size, name, head, sub), size, join(folder, `0${n + 1}-${name.split(".")[0]}.png`));
        count++;
      }
    }
    const folder = join(here, "out", `watch-${WATCH.join("x")}`);
    mkdirSync(folder, { recursive: true });
    for (const [n, name] of WATCH_SHOTS.entries()) {
      await shoot(watchPage(name), WATCH, join(folder, `0${n + 1}-${name}.png`));
      count++;
    }
    console.log(`ok: ${count} images`);
  } finally {
    socket?.close();
    const gone = new Promise((r) => browser.once("exit", r));
    if (browser.exitCode === null && browser.kill()) await gone; // only the process started above
    rmSync(tmp, { recursive: true, force: true, maxRetries: 10, retryDelay: 100 });
  }
}

await main();
