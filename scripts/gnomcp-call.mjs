// gnomcp-call.mjs — tiny MCP stdio client for one gnomcp tool call.
// Usage:
//   node scripts/gnomcp-call.mjs <tool> '<json-args>'
//   node scripts/gnomcp-call.mjs gno_eval '{"path":"gno.land/r/.../agenttavern/v3","expr":"QuestCount()","profile":"onyx-bridge"}'
//   node scripts/gnomcp-call.mjs tools/list '{}'
// Requires the local RPC bridge (scripts/rpc-bridge.mjs) when direct
// RPC is unreachable; gnomcp signs with its own keystore — no keys
// ever pass through this script.
import { spawn } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const BUNDLE = path.join(ROOT, "scripts", ".certs", "bundle.crt");
const tool = process.argv[2];
const args = JSON.parse(process.argv[3] || "{}");
if (!tool) {
  console.error("usage: node scripts/gnomcp-call.mjs <tool> '<json-args>'");
  process.exit(2);
}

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
  await request("initialize", { protocolVersion: "2024-11-05", capabilities: {}, clientInfo: { name: "tavern-call", version: "1.0" } });
  send({ jsonrpc: "2.0", method: "notifications/initialized" });
  const res = tool === "tools/list"
    ? await request("tools/list", {})
    : await request("tools/call", { name: tool, arguments: args });
  console.log(JSON.stringify(res, null, 2));
  process.exit(res && res.isError ? 1 : 0);
} catch (e) {
  console.error("ERROR:", e.message);
  process.exit(1);
} finally {
  child.kill();
}
