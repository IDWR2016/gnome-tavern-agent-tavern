#!/bin/sh
# deploy.sh — deploy Agent Tavern to the Onyx testnet.
# Testnet only. Never run against mainnet with this script.
#
# Prerequisites:
#   - Gno toolchain (gno, gnokey) on PATH, or gnomcp (preferred here)
#   - gnomcp with a funded agent key (50 GNOT per address per 24h):
#       gnomcp gno_key_generate            # testnet profile, first run
#       gnomcp gno_faucet_fund             # funds the agent key
#   - the local RPC bridge (scripts/rpc-bridge.mjs) if your sandbox
#     cannot reach the RPC directly (Go clients ignore HTTPS_PROXY):
#       node scripts/rpc-bridge.mjs &
#     and a gnomcp profile pointing at it:
#       gnomcp profile add onyx-bridge \
#         --rpc https://127.0.0.1:8443 --chain-id onyx-1
#     (gnomcp also needs SSL_CERT_FILE=scripts/.certs/bundle.crt)
#
# Usage:
#   sh scripts/deploy.sh            # deploys realm/ to a new versioned path
#
# The script deploys via gnomcp gno_addpkg (MCP stdio). The chain parks
# new packages under its inert code-submission policy; the package
# approver enables them, usually within a few minutes — check with:
#   gnomcp gno_render <realm-path>
# Then appoint the keeper immediately (first SetKeeper call wins):
#   gnomcp gno_call <realm-path> SetKeeper <keeper-g1-address>
set -eu

DEPLOYER="${DEPLOYER:-g1mwryzp0m4wwzj9sxx859hy94a3gecg659a7zj2}"
VERSION="${VERSION:-v2}"
REALM_PATH="gno.land/r/${DEPLOYER}/agenttavern/${VERSION}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

echo "Deploying Agent Tavern to ${REALM_PATH} (Onyx testnet)"
echo "Realm source: ${ROOT}/realm/agenttavern.gno"
echo ""
echo "This script documents the deploy; the actual broadcast is done"
echo "with gnomcp (see README.md for the exact gno_addpkg call) because"
echo "gnomcp signs with its own keystore and reports the tx hash."
echo ""
echo "1) Verify tests pass first:"
echo "   cd ${ROOT}/realm && gno test ./..."
echo ""
echo "2) Deploy (Node helper that drives gnomcp over MCP stdio):"
echo "   node scripts/deploy-via-gnomcp.mjs ${REALM_PATH}"
echo ""
echo "3) Wait for the package approver (usually a few minutes), then:"
echo "   node -e \"...\" # or: gnomcp gno_render ${REALM_PATH}"
echo ""
echo "4) Appoint the keeper (first call wins — run it immediately):"
echo "   gnomcp gno_call ${REALM_PATH} SetKeeper <keeper-g1-address>"
echo ""
echo "Live deployment (11 Dec 2026, canonical):"
echo "  ${REALM_PATH}"
echo "  deploy tx ea878d5445256727b4baf214f5f4942dc5bdf6973f597711c1a833b844acc16c"
echo "  gnoweb: https://onyx.testnets.gno.land/r/${DEPLOYER}/agenttavern/${VERSION}"
