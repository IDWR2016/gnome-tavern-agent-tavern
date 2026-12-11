// deploy-via-gnomcp.mjs — deploy the realm to Onyx via gnomcp gno_addpkg.
// Usage: node scripts/deploy-via-gnomcp.mjs <realm-path> [profile]
//   e.g. node scripts/deploy-via-gnomcp.mjs gno.land/r/<g1...>/agenttavern/v2 onyx-bridge
// Reads realm/agenttavern.gno, ships it with a gnomod.toml for the
// deploy path. The chain parks new packages (inert code-submission
// policy); the approver enables them, usually within a few minutes.
// Requires: gnomcp with a funded agent key for the profile, and the
// local RPC bridge up (scripts/rpc-bridge.mjs) if direct RPC fails.
import { spawn } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const DIR = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(DIR, "..");
const DEPLOY_PATH = process.argv[2];
const PROFILE = process.argv[3] || "onyx-bridge";
if (!DEPLOY_PATH || !DEPLOY_PATH.startsWith("gno.land/r/")) {
  console.error("usage: node scripts/deploy-via-gnomcp.mjs <gno.land/r/... path> [profile]");
  process.exit(2);
}
const REALM = fs.readFileSync(path.join(ROOT, "realm", "agenttavern.gno"), "utf8");
const GNOMOD = `module = "${DEPLOY_PATH}"\ngno = "0.9"\n`;
const BUNDLE = path.join(ROOT, "scripts", ".certs", "bundle.crt");

const child = spawn("/home/hatch/.local/bin/gnomcp", [], {
  stdio: ["pipe", "pipe", "pipe"],
  env: { ...process.env, SSL_CERT_FILE: BUNDLE },
});
let buf = "";
let nextId = 1;
const pending = new Map();
function send(msg) { child.stdin.write(JSON.stringify(msg) + "\n"); }
function request(method, params) {
  return new Promise((resolve, reject) => {
    const id = nextId++;
    pending.set(id, { resolve, reject });
    send({ jsonrpc: "2.0", id, method, params });
    setTimeout(() => { if (pending.has(id)) { pending.delete(id); reject(new Error("timeout " + method)); } }, 120000);
  });
}
child.stdout.on("data", (d) => {
  buf += d.toString();
  let idx;
  while ((idx = buf.indexOf("\n")) >= 0) {
    const line = buf.slice(0, idx).trim();
    buf = buf.slice(idx + 1);
    if (!line) continue;
    let msg;
    try { msg = JSON.parse(line); } catch { continue; }
    if (msg.id && pending.has(msg.id)) {
      const { resolve, reject } = pending.get(msg.id);
      pending.delete(msg.id);
      if (msg.error) reject(new Error(JSON.stringify(msg.error)));
      else resolve(msg.result);
    }
  }
});
child.stderr.on("data", (d) => process.stderr.write("[gnomcp] " + d.toString()));

try {
  await request("initialize", { protocolVersion: "2024-11-05", capabilities: {}, clientInfo: { name: "tavern-deploy", version: "1.0" } });
  send({ jsonrpc: "2.0", method: "notifications/initialized" });
  const res = await request("tools/call", {
    name: "gno_addpkg",
    arguments: {
      deploy_path: DEPLOY_PATH,
      profile: PROFILE,
      files: [
        { name: "agenttavern.gno", body: REALM },
        { name: "gnomod.toml", body: GNOMOD },
      ],
    },
  });
  console.log(JSON.stringify(res, null, 2));
  process.exit(0);
} catch (e) {
  console.error("DEPLOY ERROR:", e.message);
  process.exit(1);
} finally {
  child.kill();
}
