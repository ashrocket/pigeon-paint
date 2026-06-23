#!/usr/bin/env node
// Launch the RoostDraw.app fetched by postinstall (scripts/fetch.js).
"use strict";
const { execFileSync } = require("child_process");
const path = require("path");
const fs = require("fs");

const app = path.join(__dirname, "..", "RoostDraw.app");
if (!fs.existsSync(app)) {
  console.error("RoostDraw.app not found. Reinstall with: npm rebuild roostdraw");
  process.exit(1);
}
try {
  execFileSync("open", ["-a", app, ...process.argv.slice(2)], { stdio: "inherit" });
} catch (e) {
  console.error("Failed to launch RoostDraw:", e.message);
  process.exit(1);
}
