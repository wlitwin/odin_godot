// Two-browser driver for tests/kitboot/web_default_flow.sh. One headless Chrome
// opens the exported game with ?role=host and a signaling server: the default
// session flow must open a room and print its code. A second Chrome joins
// with that code. Both must reach play with two squares, and the square the
// joiner walks must move in the host's window.
//
// Usage: node web_default_flow.mjs <pageURL> <signalingWsURL>
import puppeteer from "puppeteer-core";

const PAGE = process.argv[2];
const WSURL = process.argv[3];
const CHROME = process.env.CHROME || "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
const TIMEOUT_MS = 90000;
const LAUNCH_ARGS = [
  "--no-sandbox",
  "--enable-features=SharedArrayBuffer",
  "--disable-features=WebRtcHideLocalIpsWithMdns",
  "--enable-unsafe-swiftshader",
  "--use-gl=angle",
  "--use-angle=swiftshader",
  "--ignore-gpu-blocklist",
  "--enable-webgl",
];

function makePeer(tag) {
  const lines = [];
  return {
    tag, lines,
    find: (re) => lines.map((l) => l.match(re)).find(Boolean),
    all: (re) => lines.map((l) => l.match(re)).filter(Boolean),
    attach(page) {
      page.on("console", (msg) => lines.push(`[${tag}] ${msg.text()}`));
      page.on("pageerror", (err) => lines.push(`[${tag}] pageerror ${err.stack || err.message}`));
    },
  };
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
async function until(what, ms, test) {
  const deadline = Date.now() + ms;
  while (Date.now() < deadline) {
    const found = test();
    if (found) return found;
    await sleep(250);
  }
  throw new Error(`timed out waiting for ${what}`);
}

const url = (query) => `${PAGE}?signaling=${encodeURIComponent(WSURL)}&${query}`;
const hostBrowser = await puppeteer.launch({ executablePath: CHROME, headless: "new", args: LAUNCH_ARGS });
const guestBrowser = await puppeteer.launch({ executablePath: CHROME, headless: "new", args: LAUNCH_ARGS });
const host = makePeer("HOST");
const guest = makePeer("GUEST");
const PLAYING_TWO = /HELLO_WEB phase=3 players=2 squares=\[(-?\d+), (-?\d+)\]/;
let green = false;

try {
  const hostPage = await hostBrowser.newPage();
  const guestPage = await guestBrowser.newPage();
  host.attach(hostPage);
  guest.attach(guestPage);

  await hostPage.goto(url("role=host"), { waitUntil: "domcontentloaded", timeout: TIMEOUT_MS });
  const code = (await until("the host's room code", 60000, () => host.find(/BOOT_ROOM_CODE (\S+)/)))[1];
  console.log("room code from the host:", code);

  await guestPage.goto(url(`role=join&code=${encodeURIComponent(code)}&walk=1`), { waitUntil: "domcontentloaded", timeout: TIMEOUT_MS });
  await until("the guest to play with two squares", TIMEOUT_MS, () => guest.find(PLAYING_TWO));
  const first = await until("the host to play with two squares", TIMEOUT_MS, () => host.find(PLAYING_TWO));
  // The guest walks its square to the right; the host must see a square move.
  await until("the guest's square to move in the host's window", 30000, () =>
    host.all(PLAYING_TWO).some((m) => m[1] !== first[1] || m[2] !== first[2]));
  // The scene's Session settings must register in a browser as they do
  // natively; a setting that does not shows up as an engine error here.
  const errors = [...host.lines, ...guest.lines].filter((l) => /ERROR: |pageerror/.test(l));
  if (errors.length) throw new Error(`the browser console has errors:\n${errors.slice(0, 6).join("\n")}`);
  green = true;
} catch (problem) {
  console.log("FAIL:", problem.message);
  // Everything but the probe's repeated report, then the last few reports.
  for (const peer of [host, guest]) {
    console.log(`==== ${peer.tag} console ====`);
    for (const l of peer.lines.filter((l) => !l.includes("HELLO_WEB")).slice(-40)) console.log(l);
    for (const l of peer.lines.filter((l) => l.includes("HELLO_WEB")).slice(-3)) console.log(l);
  }
} finally {
  await hostBrowser.close().catch(() => {});
  await guestBrowser.close().catch(() => {});
}

console.log(green ? "KITBOOT_WEB_BROWSER_VERDICT: GREEN" : "KITBOOT_WEB_BROWSER_VERDICT: FAIL");
process.exit(green ? 0 : 1);
