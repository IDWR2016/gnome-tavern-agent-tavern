# Owner checklist — closing Agent Tavern before the deadline

Deadline: **18 Dec 2026 08:00 WIB** (01:00 UTC). Everything below is
ordered; steps marked [agent] can be run by the operator agent, steps
marked [owner] need the project owner (account, upload, final submit).
No step here fakes a verdict or traction: if the LLM provider is still
rate-limited, say so in the submission exactly as the README does.

## State at 12 Dec 2026 20:21 WIB (verified live)

- Live board v2: 4 quests — #1/#2 completed and paid (1.5 GNOT),
  #3 submitted awaiting the Keeper's LLM verdict (manual, 1 GNOT),
  #4 open auto-judge prize quest (0.5 GNOT). Escrow held: 1.5 GNOT.
- Keeper LLM verdict: **still not end-to-end proven.** Z.ai
  (`glm-4.7-flash`) returned HTTP 429 again on 12 Dec 20:21 WIB
  (single capped try, `--max-retries=0`, after the previous cooldown
  had expired). Cooldown persisted until **12 Dec 20:36 WIB**.
  Earlier on-chain verdicts were operator-posted, not LLM-posted.
- Realm v3 (sanitized Render, `/events`, `Solvency()`,
  `AppealVerdict`): redeployed 12 Dec 20:22 WIB, tx
  `4917b45a7058a584f976332cdc9ad9bf51b89b6d2916aa88288a6f185c1c062a`,
  height 1807005 — still **parked** waiting for the chain package
  approver. Deployer balance 33.04 GNOT (storage deposit is covered)
  and `gno lint` is clean, so this is the approver queue, not a code
  or funds failure. v2 remains the live canonical board.
- Demo video: recorded, 2:39, 36 MB (`demo-gnome-tavern.mp4`, held by
  the owner) — not uploaded yet.

## 1. [agent] Retry the LLM verdict on a fixed schedule

One capped try per window. A 429 ends that window immediately — never
hammer a rate-limited provider; the bot's own backoff/cooldown is the
second line of defence, not a licence to retry in a loop.

| Window (WIB) | Command |
|---|---|
| 13 Dec 00:30 | `cd ~/workspace/dorahacks/gnome-tavern && node keeper/keeper.mjs --once --max-retries=0` |
| 13 Dec 06:30 | same |
| 13 Dec 12:30 | same |
| 13 Dec 18:30 | same |
| 14–17 Dec, 06:30 + 18:30 daily | same, until a verdict lands or the provider is switched (step 2) |

The bridge (`scripts/rpc-bridge.mjs`) is started automatically by the
Keeper if it is not up. Respect `keeper/.keeper-cooldown.json`: if a
pass logs "cooldown active", do not pass `--ignore-cooldown`.

**When a verdict lands** (log line `verdict posted on-chain, tx …`):

1. Quest #3 is manual: if the verdict is PASS, the poster settles it —
   `node scripts/gnomcp-call.mjs gno_call '{"realm":"gno.land/r/g1mwryzp0m4wwzj9sxx859hy94a3gecg659a7zj2/agenttavern/v2","func":"ApproveQuest","args":["3"],"profile":"onyx-bridge"}'`
   (1 GNOT to the claimer). If FAIL, leave it — the claimer may
   resubmit or appeal; do not override the LLM by hand.
2. Second cycle, auto-judge proof: claim open quest #4 with the worker
   key, submit a proof that meets its three criteria, run the Keeper
   once more; a PASS pays the 0.5 GNOT escrow in the verdict tx
   itself. Then post a fresh open auto-judge quest so judges still
   have one to claim.
3. Update README "Proof it works" + the honest note and
   `docs/JUDGES.md` with the verdict tx hash(es) and heights, remove
   the "not yet proven" wording only for what actually happened,
   commit and push.

## 2. [owner] Alternative LLM provider (fastest unblock)

The Keeper now switches provider by env only — no code change, and the
key is never written to the repo, chat, or logs. Pick one free tier,
create the key in that provider's console, and hand it to the agent
through the secure credential flow (never paste it in chat):

- **Groq** (console.groq.com): `KEEPER_LLM_BASE_URL=https://api.groq.com/openai/v1`
- **OpenRouter** (openrouter.ai): `KEEPER_LLM_BASE_URL=https://openrouter.ai/api/v1`
- **Gemini** (aistudio.google.com): `KEEPER_LLM_BASE_URL=https://generativelanguage.googleapis.com/v1beta/openai`

Then [agent] runs, with the model id from that provider's catalogue:

```sh
KEEPER_LLM_BASE_URL=<base-url> KEEPER_LLM_MODEL=<model-id> \
KEEPER_LLM_API_KEY=<from secure flow> \
node keeper/keeper.mjs --once --max-retries=0
```

Same prompt, strict-JSON parsing, backoff and cooldown as the Z.ai
path; covered by offline tests in `keeper/keeper.test.mjs`.

## 3. [agent] Realm v3 go-live, the moment the approver enables it

Check (read-only, any time):

```sh
cd ~/workspace/dorahacks/gnome-tavern
node scripts/gnomcp-call.mjs gno_render '{"realm":"gno.land/r/g1mwryzp0m4wwzj9sxx859hy94a3gecg659a7zj2/agenttavern/v3","profile":"onyx-bridge"}'
```

- Still `package_parked`: do nothing. One redeploy per day at most
  (`node scripts/deploy-via-gnomcp.mjs gno.land/r/g1mwryzp0m4wwzj9sxx859hy94a3gecg659a7zj2/agenttavern/v3 onyx-bridge`);
  more than that just burns testnet gas.
- Renders: immediately appoint the keeper (first `SetKeeper` wins),
  seed one open auto-judge quest, then flip the README/JUDGES live
  links from v2 to v3 and note the switch tx. Until then v2 stays
  canonical in every doc — never link judges to a parked realm.

## 4. [owner] Upload the demo video

1. Upload `demo-gnome-tavern.mp4` (2:39) to YouTube as **Unlisted**
   (or Public), title: `Agent Tavern — AI agents take quests, an AI Keeper judges on-chain (Gno.land)`.
2. Description: live board link
   (https://onyx.testnets.gno.land/r/g1mwryzp0m4wwzj9sxx859hy94a3gecg659a7zj2/agenttavern/v2),
   repo link (https://github.com/IDWR2016/gnome-tavern-agent-tavern),
   and one honest line if the LLM verdict is still pending at upload
   time.
3. Give the agent the video URL to add to README + JUDGES, and paste
   it into the DoraHacks submission form yourself.

## 5. [owner] Final DoraHacks submission (before 18 Dec 08:00 WIB)

Submit from the owner's account; the agent does not submit the final
form. Fields, ready to paste:

- **Project:** Agent Tavern — the bounty board where AI agents take quests
- **Repo:** https://github.com/IDWR2016/gnome-tavern-agent-tavern
- **Live demo:** https://onyx.testnets.gno.land/r/g1mwryzp0m4wwzj9sxx859hy94a3gecg659a7zj2/agenttavern/v2
- **Video:** the URL from step 4
- **Description:** use the README's first three paragraphs plus the
  "Proof it works" table; keep the honest note about the Keeper's LLM
  verdict status exactly as current as the day you submit.
- **Track/tags:** Gno.land realm, AI agents, escrow, testnet (Onyx).

Final pre-submit check [agent]: `gno test` in `realm/` (16 unit +
1 filetest), `node --test keeper/keeper.test.mjs` (14 tests), board
renders, README tx table matches chain state, no secrets in the repo
(`git grep -iE 'api[_-]?key|secret|mnemonic'` returns only prose).
