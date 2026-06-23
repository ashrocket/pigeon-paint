#!/usr/bin/env node
// Download + verify + unpack the signed RoostDraw.app from its GitHub release.
// macOS-only; ships the zipped .app (not a bare binary) so the bundle, Info.plist,
// and signature/stapled ticket stay intact. node/curl downloads are NOT quarantined,
// so even an ad-hoc build launches cleanly via this path.
"use strict";
const https = require("https");
const crypto = require("crypto");
const { execFileSync } = require("child_process");
const fs = require("fs");
const path = require("path");
const os = require("os");

const VERSION = require("../package.json").version;
const URL = `https://github.com/ashrocket/roost-draw/releases/download/v${VERSION}/RoostDraw-${VERSION}-mac.zip`;
const SHA256 = process.env.ROOSTDRAW_SHA256 || ""; // pin the asset hash; empty = skip (not recommended)

if (os.platform() !== "darwin") {
  console.error("RoostDraw is macOS-only; skipping native install.");
  process.exit(0); // don't hard-fail installs on non-mac CI
}

function download(url, dest, redirects = 0) {
  return new Promise((resolve, reject) => {
    https
      .get(url, (res) => {
        if ([301, 302, 307, 308].includes(res.statusCode) && res.headers.location) {
          if (redirects > 5) return reject(new Error("too many redirects"));
          res.resume();
          return resolve(download(res.headers.location, dest, redirects + 1));
        }
        if (res.statusCode !== 200) return reject(new Error(`HTTP ${res.statusCode} for ${url}`));
        const file = fs.createWriteStream(dest);
        res.pipe(file);
        file.on("finish", () => file.close(resolve));
        file.on("error", reject);
      })
      .on("error", reject);
  });
}

(async () => {
  const tmp = path.join(os.tmpdir(), `roostdraw-${VERSION}.zip`);
  console.log("Downloading", URL);
  await download(URL, tmp);

  if (SHA256) {
    const got = crypto.createHash("sha256").update(fs.readFileSync(tmp)).digest("hex");
    if (got !== SHA256) {
      fs.unlinkSync(tmp);
      throw new Error(`sha256 mismatch (got ${got})`);
    }
    console.log("sha256 verified");
  } else {
    console.warn("ROOSTDRAW_SHA256 not set — skipping integrity check");
  }

  const out = path.join(__dirname, "..");
  fs.rmSync(path.join(out, "RoostDraw.app"), { recursive: true, force: true });
  execFileSync("ditto", ["-x", "-k", tmp, out], { stdio: "inherit" });
  fs.unlinkSync(tmp);
  console.log("Installed RoostDraw.app — launch with: npx roostdraw");
})().catch((e) => {
  console.error("RoostDraw fetch failed:", e.message);
  process.exit(1);
});
