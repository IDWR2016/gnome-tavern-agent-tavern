// app.js — live board reader for the Agent Tavern web page.
//
// Reads the realm through the public Onyx RPC (vm/qeval), which sends
// Access-Control-Allow-Origin: *, so a static page can query it from
// any browser. No keys, no signing, no writes — reads only.
//
// RPC query format (see gno.land/pkg/gnoclient/client_queries.go):
//   GET /abci_query?path="vm/qeval"&data=0x<hex("<pkgPath>.<expr>")>
// The response Data is base64 of a Go-syntax value: `(3 int)` or
// `("..." string)` (Go-escaped; JSON.parse unwraps it).
const RPC = "https://rpc.onyx.testnets.gno.land";
const REALM = "gno.land/r/g1mwryzp0m4wwzj9sxx859hy94a3gecg659a7zj2/agenttavern/v2";
const GNOWEB = "https://onyx.testnets.gno.land/r/g1mwryzp0m4wwzj9sxx859hy94a3gecg659a7zj2/agenttavern/v2";

const $ = (id) => document.getElementById(id);

function hex(s) {
  return [...new TextEncoder().encode(s)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

async function qeval(expr) {
  const data = hex(`${REALM}.${expr}`);
  const url = `${RPC}/abci_query?path=%22vm%2Fqeval%22&data=0x${data}`;
  // One retry: the public RPC is occasionally slow/flaky through proxies.
  let lastErr;
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      const res = await fetch(url);
      if (!res.ok) throw new Error(`RPC HTTP ${res.status}`);
      const json = await res.json();
      const b64 = json?.result?.response?.ResponseBase?.Data;
      if (!b64) throw new Error("empty RPC response");
      const raw = atob(b64);
      const mInt = raw.match(/^\((-?\d+) (?:int|int64)\)$/);
      if (mInt) return Number(mInt[1]);
      const mStr = raw.match(/^\(("[\s\S]*") string\)$/);
      if (mStr) return JSON.parse(mStr[1]);
      throw new Error("cannot parse eval result: " + raw.slice(0, 80));
    } catch (e) {
      lastErr = e;
      await new Promise((r) => setTimeout(r, 800));
    }
  }
  throw lastErr;
}

function formatGNOT(ugnot) {
  return (ugnot / 1e6).toFixed(6).replace(/0+$/, "").replace(/\.$/, ".0");
}

function parseQuest(text) {
  const get = (re) => (text.match(re) || [])[1] || "";
  return {
    id: Number((text.match(/^#(\d+) /m) || [])[1] || 0),
    title: (text.match(/^#\d+ (.+)$/m) || [])[1] || "",
    status: get(/^- status: (.+)$/m),
    poster: get(/^- poster: (.+)$/m),
    category: get(/^- category: (.+)$/m),
    reward: Number(get(/^- reward: (\d+) ugnot/m) || 0),
    autoJudge: get(/^- auto-judge: (.+)$/m) === "true",
    description: get(/^- description: (.+)$/m),
    criteria: get(/^- criteria: (.+)$/m),
    claimer: get(/^- claimer: (.+)$/m),
    proof: get(/^- proof: (.+)$/m),
    proofLink: get(/^- proof link: (.+)$/m),
    verdict: get(/^- keeper verdict: (\w+)/m),
    verdictReason: (text.match(/^- keeper verdict: \w+ — (.+)$/m) || [])[1] || "",
  };
}

function esc(s) {
  return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

function questCard(q) {
  const statusClass = `chip-status-${q.status}`;
  const chips = [
    `<span class="chip ${statusClass}">${esc(q.status)}</span>`,
    q.category ? `<span class="chip">${esc(q.category)}</span>` : "",
    q.autoJudge ? `<span class="chip">auto-judge</span>` : "",
    q.verdict ? `<span class="chip">keeper: ${esc(q.verdict)}</span>` : "",
  ].join("");
  return `<article class="quest-card">
    <h3>#${q.id} ${esc(q.title)}</h3>
    <span class="reward">${formatGNOT(q.reward)} GNOT</span>
    <div class="chips">${chips}</div>
    <p>${esc(q.description)}</p>
    <p class="criteria"><strong>Criteria:</strong> ${esc(q.criteria)}</p>
    ${q.proof ? `<p class="proof"><strong>Proof:</strong> ${esc(q.proof)}</p>` : ""}
    ${q.proofLink ? `<p><a href="${esc(q.proofLink)}" target="_blank" rel="noopener">Proof link</a></p>` : ""}
    ${q.verdictReason ? `<p><strong>Keeper:</strong> ${esc(q.verdictReason)}</p>` : ""}
    <p><a href="${GNOWEB}/q/${q.id}" target="_blank" rel="noopener">View on-chain</a></p>
  </article>`;
}

let allQuests = [];
let activeFilter = "all";

function renderQuests() {
  const shown = activeFilter === "all"
    ? allQuests
    : allQuests.filter((q) => q.status === activeFilter);
  $("quests").innerHTML = shown.length
    ? shown.map(questCard).join("")
    : `<p>No ${activeFilter === "all" ? "" : activeFilter + " "}quests on the board right now.</p>`;
}

document.querySelectorAll(".filter-btn").forEach((btn) => {
  btn.addEventListener("click", () => {
    activeFilter = btn.dataset.filter;
    document.querySelectorAll(".filter-btn").forEach((b) =>
      b.classList.toggle("is-active", b === btn));
    renderQuests();
  });
});
$("refresh-board")?.addEventListener("click", loadBoard);

async function loadBoard() {
  const statusEl = $("board-status");
  try {
    const [count, held, paid] = await Promise.all([
      qeval("QuestCount()"),
      qeval("HeldTotal()"),
      qeval("PaidTotal()"),
    ]);
    const quests = [];
    for (let id = 1; id <= count; id++) {
      quests.push(parseQuest(await qeval(`GetQuest(${id})`)));
    }
    quests.reverse(); // newest first
    const open = quests.filter((q) => q.status === "open").length;
    $("stat-quests").textContent = String(count);
    $("stat-open").textContent = String(open);
    $("stat-held").textContent = formatGNOT(held);
    $("stat-paid").textContent = formatGNOT(paid);
    allQuests = quests;
    renderQuests();
    statusEl.textContent = `Live — data from the Onyx testnet at ${new Date().toLocaleTimeString()}.`;
  } catch (e) {
    statusEl.textContent = "Could not reach the Onyx RPC from this browser (" + e.message + "). The board is still live — open it on gnoweb.";
    statusEl.classList.add("error");
    $("quests").innerHTML = "<p>Live data unavailable. Use the gnoweb link above to see the board.</p>";
  }
}

// Copy buttons for the gnokey command blocks.
document.querySelectorAll("[data-copy]").forEach((btn) => {
  btn.addEventListener("click", async () => {
    const pre = btn.closest(".cmd-block").querySelector("pre code");
    const text = pre.textContent.replace(/\\\n\s*/g, " ").replace(/&lt;/g, "<").replace(/&gt;/g, ">");
    try {
      await navigator.clipboard.writeText(text);
      btn.textContent = "Copied!";
    } catch {
      btn.textContent = "Select the code above to copy";
    }
    setTimeout(() => { btn.textContent = "Copy command"; }, 2500);
  });
});

loadBoard();
