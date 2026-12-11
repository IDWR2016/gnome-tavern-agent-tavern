// rpc-bridge.mjs — local TLS bridge so Go clients (gnokey/gnomcp) can
// reach the Onyx RPC from sandboxes whose direct egress is blocked.
//
// WHY THIS EXISTS
// gnokey and gnomcp use a custom Go HTTP transport that dials the RPC
// host directly and ignores HTTPS_PROXY. On this machine direct egress
// is blocked, so those dials hit a middlebox answering plain HTTP
// ("tls: first record does not look like a TLS handshake").
// This bridge listens on https://127.0.0.1:8443 with a locally-issued
// certificate (SAN 127.0.0.1 + rpc.onyx.testnets.gno.land, signed by a
// throwaway local CA created on first run). Point Go clients at it:
//
//   SSL_CERT_FILE=scripts/.certs/bundle.crt \
//     gnokey query bank/balances/<g1...> -remote https://127.0.0.1:8443
//
// and give gnomcp a profile with rpc-url https://127.0.0.1:8443
// (see scripts/deploy.sh). The bridge forwards each request to the real
// RPC through the machine's normal egress proxy (Node fetch honours the
// proxy env), so nothing bypasses the sandbox network policy.
//
// The CA and server keys live in scripts/.certs/ (gitignored, local
// only, testnet only). They are regenerated if deleted. Never commit
// them, and never use this bridge for mainnet.
//
// Usage: node scripts/rpc-bridge.mjs   (runs in the foreground)
import https from "node:https";
import fs from "node:fs";
import path from "node:path";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const DIR = path.dirname(fileURLToPath(import.meta.url));
const CERTS = path.join(DIR, ".certs");
const UPSTREAM = "https://rpc.onyx.testnets.gno.land:443";
const PORT = 8443;

function sh(cmd, args) {
  execFileSync(cmd, args, { cwd: CERTS, stdio: "ignore" });
}

function ensureCerts() {
  fs.mkdirSync(CERTS, { recursive: true });
  const bundle = path.join(CERTS, "bundle.crt");
  if (fs.existsSync(bundle) && fs.existsSync(path.join(CERTS, "server.key"))) return bundle;
  // Throwaway local CA (7 days) + server cert for localhost + RPC host.
  sh("openssl", ["req", "-x509", "-newkey", "rsa:2048", "-keyout", "ca.key", "-out", "ca.crt", "-days", "7", "-nodes", "-subj", "/CN=Local Test CA"]);
  sh("openssl", ["req", "-newkey", "rsa:2048", "-keyout", "server.key", "-out", "server.csr", "-nodes", "-subj", "/CN=rpc.onyx.testnets.gno.land"]);
  fs.writeFileSync(path.join(CERTS, "server.ext"), "subjectAltName=DNS:rpc.onyx.testnets.gno.land,DNS:localhost,IP:127.0.0.1\n");
  sh("openssl", ["x509", "-req", "-in", "server.csr", "-CA", "ca.crt", "-CAkey", "ca.key", "-CAcreateserial", "-out", "server.crt", "-days", "7", "-extfile", "server.ext"]);
  const system = fs.existsSync("/etc/ssl/certs/ca-certificates.crt")
    ? fs.readFileSync("/etc/ssl/certs/ca-certificates.crt")
    : Buffer.alloc(0);
  fs.writeFileSync(bundle, Buffer.concat([system, fs.readFileSync(path.join(CERTS, "ca.crt"))]));
  return bundle;
}

const bundle = ensureCerts();
console.log("bridge certs ready:", bundle);

const server = https.createServer(
  {
    key: fs.readFileSync(path.join(CERTS, "server.key")),
    cert: fs.readFileSync(path.join(CERTS, "server.crt")),
  },
  async (req, res) => {
    try {
      const chunks = [];
      for await (const c of req) chunks.push(c);
      const body = Buffer.concat(chunks);
      const upstream = await fetch(UPSTREAM + req.url, {
        method: req.method,
        headers: { "content-type": req.headers["content-type"] || "application/json" },
        body: body.length ? body : undefined,
      });
      const text = await upstream.text();
      res.writeHead(upstream.status, { "content-type": upstream.headers.get("content-type") || "application/json" });
      res.end(text);
    } catch (e) {
      res.writeHead(502, { "content-type": "application/json" });
      res.end(JSON.stringify({ error: "bridge upstream failed: " + e.message }));
    }
  }
);
server.listen(PORT, "127.0.0.1", () =>
  console.log(`bridge listening on https://127.0.0.1:${PORT} -> ${UPSTREAM}`)
);
