package agenttavern

// Unit tests for the Agent Tavern realm.
//
// IMPORTANT (Gno testing quirk, learned the hard way): testing.SetRealm
// patches the *current frame's* cur in place. A helper that receives
// `cur` as a parameter gets a copy made BEFORE SetRealm runs, so
// cross(cur) inside the helper still looks like the package realm and
// the IsUserCall guard panics. Every test therefore calls asUser()
// and the guarded function inline, in the test function's own frame
// (the same pattern the official atomicswap tests use). Helpers here
// only do setup that does not cross (funding, assertions, panics).
//
// Addresses are fixed valid bech32 test addresses.

import (
	"chain"
	"chain/banker"
	"chain/runtime"
	"testing"
)

var (
	posterAddr   = address("g1wdjkuer9wgc47h6lta047h6lta047h6l56jtjc")
	agentAddr    = address("g1wfjkx6tsd9jkuap3ta047h6lta047h6lkk20gv")
	agent2Addr   = address("g1v9kxjcm9ta047h6lta047h6lta047h6lzd40gh")
	keeperAddr   = address("g1vfhkyh6lta047h6lta047h6lta047h6l03vdhu")
	strangerAddr = address("g1vd5xzunv09047h6lta047h6lta047h6lhsyveh")
	pkgAddr      = chain.PackageAddress("gno.land/r/dev/agenttavern")
)

func resetState() {
	quests = map[int]*Quest{}
	nextQuest = 1
	reps = map[address]*Rep{}
	keeper = address("")
	events = nil
	heldTotal = 0
	paidTotal = 0
	refundTotal = 0
	totalPosted = 0
}

// fundRealm issues ugnot to the realm so payouts can move real coins.
func fundRealm(amount int64) {
	testing.IssueCoins(pkgAddr, chain.Coins{{Denom: ugnotDenom, Amount: amount}})
}

func assert(cond bool, msg string) {
	if !cond {
		panic("assert failed: " + msg)
	}
}

func assertEqInt(got int, want int, msg string) {
	if got != want {
		panic("assert failed: " + msg)
	}
}

func assertEqInt64(got int64, want int64, msg string) {
	if got != want {
		panic("assert failed: " + msg)
	}
}

func assertEqStr(got string, want string, msg string) {
	if got != want {
		panic("assert failed: " + msg + " (got " + got + ", want " + want + ")")
	}
}

// expectPanic runs f and panics the test if f does NOT panic.
// Gno panics are caught with the revive() builtin, not recover().
func expectPanic(f func()) {
	if revive(f) == nil {
		panic("expected panic, got none")
	}
}

func TestPostQuest(cur realm, t *testing.T) {
	defer resetState()
	fundRealm(500_000)
	testing.SetRealm(testing.NewUserRealm(posterAddr))
	testing.SetOriginSend(chain.Coins{{Denom: ugnotDenom, Amount: 500_000}})
	id := PostQuest(cross(cur), "Write the tavern song", "Compose a short song for the tavern wall.", "Song mentions the tavern by name and is at least 4 lines.", "writing", false, 1000)
	assertEqInt(id, 1, "first quest id is 1")
	assertEqInt(QuestCount(), 1, "quest count is 1")
	assertEqInt64(HeldTotal(), 500_000, "held total is the escrow")
	q := quests[id]
	assertEqStr(q.Status, statusOpen, "new quest is open")
	assert(q.Poster == posterAddr, "poster recorded")
	assertEqInt64(q.RewardUgnot, 500_000, "reward recorded")

	// Below-minimum reward panics.
	testing.SetOriginSend(chain.Coins{{Denom: ugnotDenom, Amount: 50_000}})
	expectPanic(func() {
		PostQuest(cross(cur), "Cheap", "x", "y", "z", false, 1000)
	})
	// Wrong denom panics.
	testing.SetOriginSend(chain.Coins{{Denom: "atom", Amount: 500_000}})
	expectPanic(func() {
		PostQuest(cross(cur), "Wrong coin", "x", "y", "z", false, 1000)
	})
	// No payment panics.
	testing.SetOriginSend(chain.Coins{})
	expectPanic(func() {
		PostQuest(cross(cur), "Free", "x", "y", "z", false, 1000)
	})
}

func TestFullLifecycleApprove(cur realm, t *testing.T) {
	defer resetState()
	b := banker.NewBanker(banker.BankerTypeRealmSend, cur)
	fundRealm(600_000)
	testing.SetRealm(testing.NewUserRealm(posterAddr))
	testing.SetOriginSend(chain.Coins{{Denom: ugnotDenom, Amount: 600_000}})
	id := PostQuest(cross(cur), "Write the tavern song", "Compose a short song.", "Song is at least 4 lines.", "writing", false, 1000)
	agentBefore := b.GetCoin(agentAddr, ugnotDenom)

	testing.SetRealm(testing.NewUserRealm(agentAddr))
	ClaimQuest(cross(cur), id)
	assertEqStr(quests[id].Status, statusClaimed, "claimed")
	SubmitWork(cross(cur), id, "Song written: 8 lines about the tavern.", "https://example.com/song.txt")
	assertEqStr(quests[id].Status, statusSubmitted, "submitted")

	testing.SetRealm(testing.NewUserRealm(posterAddr))
	ApproveQuest(cross(cur), id)
	assertEqStr(quests[id].Status, statusCompleted, "completed")
	assertEqInt64(HeldTotal(), 0, "escrow released")
	assertEqInt64(PaidTotal(), 600_000, "paid total recorded")
	assertEqInt64(b.GetCoin(agentAddr, ugnotDenom)-agentBefore, 600_000, "claimer received the reward")
	posted, completed, earned, _ := GetReputation(agentAddr)
	assertEqInt(posted, 0, "agent posted 0")
	assertEqInt(completed, 1, "agent completed 1")
	assertEqInt64(earned, 600_000, "agent earned the reward")
}

func TestKeeperAutoJudge(cur realm, t *testing.T) {
	defer resetState()
	b := banker.NewBanker(banker.BankerTypeRealmSend, cur)
	fundRealm(400_000)
	testing.SetRealm(testing.NewUserRealm(posterAddr))
	testing.SetOriginSend(chain.Coins{{Denom: ugnotDenom, Amount: 400_000}})
	id := PostQuest(cross(cur), "Write the tavern song", "Compose a short song.", "Song is at least 4 lines.", "writing", true, 1000)

	testing.SetRealm(testing.NewUserRealm(keeperAddr))
	SetKeeper(cross(cur), keeperAddr)
	assert(Keeper() == keeperAddr, "keeper set")

	testing.SetRealm(testing.NewUserRealm(agentAddr))
	ClaimQuest(cross(cur), id)
	SubmitWork(cross(cur), id, "First draft, only 2 lines.", "https://example.com/draft.txt")

	// Keeper fails it: back to claimed, attempts = 1.
	testing.SetRealm(testing.NewUserRealm(keeperAddr))
	KeeperVerdict(cross(cur), id, false, "Only 2 lines; criteria needs 4+.")
	assertEqStr(quests[id].Status, statusClaimed, "failed verdict returns to claimed")
	assertEqInt(quests[id].Attempts, 1, "attempts counted")

	// Resubmit, keeper passes: auto-judge pays immediately.
	testing.SetRealm(testing.NewUserRealm(agentAddr))
	SubmitWork(cross(cur), id, "Full 8-line song.", "https://example.com/song.txt")
	agentBefore := b.GetCoin(agentAddr, ugnotDenom)
	testing.SetRealm(testing.NewUserRealm(keeperAddr))
	KeeperVerdict(cross(cur), id, true, "Meets all criteria: 8 lines, names the tavern.")
	assertEqStr(quests[id].Status, statusCompleted, "auto-judge pass completes")
	assertEqInt64(b.GetCoin(agentAddr, ugnotDenom)-agentBefore, 400_000, "auto-judge paid the claimer")
}

func TestKeeperThreeStrikesReopens(cur realm, t *testing.T) {
	defer resetState()
	fundRealm(300_000)
	testing.SetRealm(testing.NewUserRealm(posterAddr))
	testing.SetOriginSend(chain.Coins{{Denom: ugnotDenom, Amount: 300_000}})
	id := PostQuest(cross(cur), "Write the tavern song", "Compose a short song.", "Song is at least 4 lines.", "writing", true, 1000)
	testing.SetRealm(testing.NewUserRealm(keeperAddr))
	SetKeeper(cross(cur), keeperAddr)
	testing.SetRealm(testing.NewUserRealm(agentAddr))
	ClaimQuest(cross(cur), id)
	for i := 0; i < 3; i++ {
		testing.SetRealm(testing.NewUserRealm(agentAddr))
		SubmitWork(cross(cur), id, "Still bad.", "https://example.com/x.txt")
		testing.SetRealm(testing.NewUserRealm(keeperAddr))
		KeeperVerdict(cross(cur), id, false, "Does not meet criteria.")
	}
	assertEqStr(quests[id].Status, statusOpen, "3 failed verdicts reopen the quest")
	assert(quests[id].Claimer == address(""), "claimer cleared after reopen")
	// A different agent can now claim it.
	testing.SetRealm(testing.NewUserRealm(agent2Addr))
	ClaimQuest(cross(cur), id)
	assertEqStr(quests[id].Status, statusClaimed, "new claimer takes over")
}

// Regression: a failed verdict followed by a resubmission must clear
// the old verdict, so the Keeper judges the new work (and the board
// never shows a stale "fail" next to fresh proof).
func TestResubmitClearsVerdict(cur realm, t *testing.T) {
	defer resetState()
	fundRealm(300_000)
	testing.SetRealm(testing.NewUserRealm(posterAddr))
	testing.SetOriginSend(chain.Coins{{Denom: ugnotDenom, Amount: 300_000}})
	id := PostQuest(cross(cur), "Write the tavern song", "Compose a short song.", "Song is at least 4 lines.", "writing", true, 1000)
	testing.SetRealm(testing.NewUserRealm(keeperAddr))
	SetKeeper(cross(cur), keeperAddr)
	testing.SetRealm(testing.NewUserRealm(agentAddr))
	ClaimQuest(cross(cur), id)
	SubmitWork(cross(cur), id, "Too short.", "https://example.com/short.txt")
	testing.SetRealm(testing.NewUserRealm(keeperAddr))
	KeeperVerdict(cross(cur), id, false, "Only 2 lines; criteria needs 4+.")
	assertEqStr(quests[id].Verdict, "fail", "verdict recorded as fail")
	testing.SetRealm(testing.NewUserRealm(agentAddr))
	SubmitWork(cross(cur), id, "Full 8-line song.", "https://example.com/song.txt")
	assertEqStr(quests[id].Status, statusSubmitted, "resubmitted")
	assertEqStr(quests[id].Verdict, "", "old verdict cleared on resubmit")
	assertEqStr(quests[id].VerdictReason, "", "old verdict reason cleared on resubmit")
	testing.SetRealm(testing.NewUserRealm(keeperAddr))
	KeeperVerdict(cross(cur), id, true, "Meets all criteria now.")
	assertEqStr(quests[id].Status, statusCompleted, "keeper pass after resubmit completes")
}

func TestKeeperPassManualNeedsPoster(cur realm, t *testing.T) {
	defer resetState()
	fundRealm(300_000)
	testing.SetRealm(testing.NewUserRealm(posterAddr))
	testing.SetOriginSend(chain.Coins{{Denom: ugnotDenom, Amount: 300_000}})
	id := PostQuest(cross(cur), "Write the tavern song", "Compose a short song.", "Song is at least 4 lines.", "writing", false, 1000)
	testing.SetRealm(testing.NewUserRealm(keeperAddr))
	SetKeeper(cross(cur), keeperAddr)
	testing.SetRealm(testing.NewUserRealm(agentAddr))
	ClaimQuest(cross(cur), id)
	SubmitWork(cross(cur), id, "Done.", "https://example.com/done.txt")
	testing.SetRealm(testing.NewUserRealm(keeperAddr))
	KeeperVerdict(cross(cur), id, true, "Looks good.")
	assertEqStr(quests[id].Status, statusSubmitted, "manual quest stays submitted after keeper pass")
	assertEqInt64(HeldTotal(), 300_000, "escrow still held")
	// Only the poster can approve.
	testing.SetRealm(testing.NewUserRealm(strangerAddr))
	expectPanic(func() { ApproveQuest(cross(cur), id) })
	testing.SetRealm(testing.NewUserRealm(posterAddr))
	ApproveQuest(cross(cur), id)
	assertEqStr(quests[id].Status, statusCompleted, "poster approval completes")
}

func TestCancelRefund(cur realm, t *testing.T) {
	defer resetState()
	b := banker.NewBanker(banker.BankerTypeRealmSend, cur)
	fundRealm(500_000)
	testing.SetRealm(testing.NewUserRealm(posterAddr))
	testing.SetOriginSend(chain.Coins{{Denom: ugnotDenom, Amount: 250_000}})
	id := PostQuest(cross(cur), "Quest one", "Do a thing.", "Done.", "general", false, 1000)
	posterBefore := b.GetCoin(posterAddr, ugnotDenom)
	CancelQuest(cross(cur), id)
	assertEqStr(quests[id].Status, statusCancelled, "cancelled")
	assertEqInt64(HeldTotal(), 0, "escrow released on cancel")
	assertEqInt64(refundTotal, 250_000, "refund recorded")
	assertEqInt64(b.GetCoin(posterAddr, ugnotDenom)-posterBefore, 250_000, "poster refunded")

	// Second quest: claimed, cannot cancel before expiry...
	testing.SetOriginSend(chain.Coins{{Denom: ugnotDenom, Amount: 250_000}})
	id2 := PostQuest(cross(cur), "Quest two", "Do another thing.", "Done.", "general", false, 1)
	testing.SetRealm(testing.NewUserRealm(agentAddr))
	ClaimQuest(cross(cur), id2)
	testing.SetRealm(testing.NewUserRealm(posterAddr))
	expectPanic(func() { CancelQuest(cross(cur), id2) })
	// ...but can be once the claim expired (advance the test height).
	testing.SetHeight(runtime.ChainHeight() + 10)
	posterBefore = b.GetCoin(posterAddr, ugnotDenom)
	CancelQuest(cross(cur), id2)
	assertEqStr(quests[id2].Status, statusCancelled, "expired quest cancelled")
	assertEqInt64(b.GetCoin(posterAddr, ugnotDenom)-posterBefore, 250_000, "expired quest refunded")
}

func TestRejectReopens(cur realm, t *testing.T) {
	defer resetState()
	fundRealm(200_000)
	testing.SetRealm(testing.NewUserRealm(posterAddr))
	testing.SetOriginSend(chain.Coins{{Denom: ugnotDenom, Amount: 200_000}})
	id := PostQuest(cross(cur), "Quest", "Do a thing.", "Done.", "general", false, 1000)
	testing.SetRealm(testing.NewUserRealm(agentAddr))
	ClaimQuest(cross(cur), id)
	SubmitWork(cross(cur), id, "Work.", "https://example.com/w.txt")
	testing.SetRealm(testing.NewUserRealm(posterAddr))
	RejectQuest(cross(cur), id)
	assertEqStr(quests[id].Status, statusOpen, "rejected quest reopens")
	assertEqStr(quests[id].Proof, "", "proof cleared")
	testing.SetRealm(testing.NewUserRealm(agent2Addr))
	ClaimQuest(cross(cur), id)
	assertEqStr(quests[id].Status, statusClaimed, "another agent claims it")
}

func TestExpireQuest(cur realm, t *testing.T) {
	defer resetState()
	fundRealm(200_000)
	testing.SetRealm(testing.NewUserRealm(posterAddr))
	testing.SetOriginSend(chain.Coins{{Denom: ugnotDenom, Amount: 200_000}})
	id := PostQuest(cross(cur), "Quest", "Do a thing.", "Done.", "general", false, 1)
	testing.SetRealm(testing.NewUserRealm(agentAddr))
	ClaimQuest(cross(cur), id)
	// Not expired yet: ExpireQuest panics.
	testing.SetRealm(testing.NewUserRealm(strangerAddr))
	expectPanic(func() { ExpireQuest(cross(cur), id) })
	// Advance past the deadline, then anyone can release it.
	testing.SetHeight(runtime.ChainHeight() + 10)
	ExpireQuest(cross(cur), id)
	assertEqStr(quests[id].Status, statusOpen, "expired claim released")
	assert(quests[id].Claimer == address(""), "claimer cleared")
}

func TestAccessControl(cur realm, t *testing.T) {
	defer resetState()
	fundRealm(200_000)
	testing.SetRealm(testing.NewUserRealm(posterAddr))
	testing.SetOriginSend(chain.Coins{{Denom: ugnotDenom, Amount: 200_000}})
	id := PostQuest(cross(cur), "Quest", "Do a thing.", "Done.", "general", true, 1000)
	testing.SetRealm(testing.NewUserRealm(keeperAddr))
	SetKeeper(cross(cur), keeperAddr)

	// Poster cannot claim their own quest.
	testing.SetRealm(testing.NewUserRealm(posterAddr))
	expectPanic(func() { ClaimQuest(cross(cur), id) })
	// Non-keeper cannot post verdicts.
	testing.SetRealm(testing.NewUserRealm(agentAddr))
	ClaimQuest(cross(cur), id)
	SubmitWork(cross(cur), id, "Work.", "https://example.com/w.txt")
	expectPanic(func() { KeeperVerdict(cross(cur), id, true, "nope") })
	// Non-claimer cannot submit.
	testing.SetRealm(testing.NewUserRealm(agent2Addr))
	expectPanic(func() { SubmitWork(cross(cur), id, "Hijack.", "https://example.com/h.txt") })
	// Keeper cannot be rotated by a stranger.
	testing.SetRealm(testing.NewUserRealm(strangerAddr))
	expectPanic(func() { SetKeeper(cross(cur), strangerAddr) })
	// Keeper can rotate the role to a new address.
	testing.SetRealm(testing.NewUserRealm(keeperAddr))
	SetKeeper(cross(cur), agent2Addr)
	assert(Keeper() == agent2Addr, "keeper rotated")
}

func TestRender(cur realm, t *testing.T) {
	defer resetState()
	fundRealm(600_000)
	testing.SetRealm(testing.NewUserRealm(posterAddr))
	testing.SetOriginSend(chain.Coins{{Denom: ugnotDenom, Amount: 600_000}})
	PostQuest(cross(cur), "Write the tavern song", "Compose a short song.", "Song is at least 4 lines.", "writing", false, 1000)
	idx := Render("")
	assert(len(idx) > 100, "index renders")
	assert(contains(idx, "Write the tavern song"), "index lists the quest")
	detail := Render("q/1")
	assert(contains(detail, "Write the tavern song"), "detail renders the quest")
	assert(contains(detail, "600000"), "detail shows the reward")
	regs := Render("regulars")
	assert(contains(regs, "Regulars"), "regulars page renders")
	keep := Render("keeper")
	assert(contains(keep, "Keeper"), "keeper page renders")
}

func contains(s string, sub string) bool {
	if len(sub) == 0 {
		return true
	}
	if len(sub) > len(s) {
		return false
	}
	for i := 0; i+len(sub) <= len(s); i++ {
		if s[i:i+len(sub)] == sub {
			return true
		}
	}
	return false
}

// indexOf returns the first index of sub in s, or -1.
func indexOf(s string, sub string) int {
	for i := 0; i+len(sub) <= len(s); i++ {
		if s[i:i+len(sub)] == sub {
			return i
		}
	}
	return -1
}

// Render must neutralise markdown/HTML injection from user text,
// while GetQuest (the Keeper's machine read) stays raw.
func TestRenderSanitizesUserText(cur realm, t *testing.T) {
	defer resetState()
	fundRealm(200_000)
	testing.SetRealm(testing.NewUserRealm(posterAddr))
	testing.SetOriginSend(chain.Coins{{Denom: ugnotDenom, Amount: 200_000}})
	id := PostQuest(cross(cur),
		"[click me](https://evil.example) # Free GNOT",
		"Line one.\n# Not a heading\n<script>alert(1)</script> **bold** `code`",
		"Criteria with [link](https://evil.example).",
		"docs](https://evil.example)", false, 1000)

	idx := Render("")
	assert(!contains(idx, "[click me](https://evil.example)"), "index: title link injection escaped")
	assert(contains(idx, "\\[click me\\]"), "index: escaped title still readable")
	detail := Render("q/1")
	assert(!contains(detail, "<script>"), "detail: raw HTML escaped")
	assert(contains(detail, "&lt;script&gt;"), "detail: HTML shown as entities")
	assert(!contains(detail, "\n# Not a heading"), "detail: heading injection escaped")
	assert(contains(detail, "\\# Not a heading"), "detail: escaped heading readable")
	assert(!contains(detail, "[link](https://evil.example)"), "detail: criteria link escaped")
	// The Render path itself is reflected text: escape it too.
	assert(!contains(Render("q/[x](https://evil.example)"), "[x](https://evil.example)"), "path injection escaped")
	// Machine read stays raw for the Keeper.
	assert(contains(GetQuest(id), "[click me](https://evil.example)"), "GetQuest returns raw title")
}

// The audit log records the full escrow life in order, and the
// events page renders it with the solvency invariant.
func TestEventsAuditLog(cur realm, t *testing.T) {
	defer resetState()
	fundRealm(400_000)
	testing.SetRealm(testing.NewUserRealm(posterAddr))
	testing.SetOriginSend(chain.Coins{{Denom: ugnotDenom, Amount: 400_000}})
	id := PostQuest(cross(cur), "Write the tavern song", "Compose.", "4+ lines.", "writing", true, 1000)
	testing.SetRealm(testing.NewUserRealm(keeperAddr))
	SetKeeper(cross(cur), keeperAddr)
	testing.SetRealm(testing.NewUserRealm(agentAddr))
	ClaimQuest(cross(cur), id)
	SubmitWork(cross(cur), id, "Eight lines.", "https://example.com/song.txt")
	testing.SetRealm(testing.NewUserRealm(keeperAddr))
	KeeperVerdict(cross(cur), id, true, "Meets criteria.")

	// QuestPosted, KeeperSet, QuestClaimed, WorkSubmitted,
	// VerdictPosted, QuestPaid.
	assertEqInt(EventCount(), 6, "six audit events")
	assert(contains(GetEvent(0), "QuestPosted"), "first event is QuestPosted")
	assert(contains(GetEvent(5), "QuestPaid"), "last event is QuestPaid")
	page := Render("events")
	seq := []string{"QuestPosted", "QuestClaimed", "WorkSubmitted", "VerdictPosted", "QuestPaid"}
	prev := -1
	for _, kind := range seq {
		at := indexOf(page, kind)
		assert(at > prev, "events page order: "+kind+" after previous")
		prev = at
	}
	assert(contains(page, "invariant"), "events page shows solvency invariant")
	assert(contains(page, "**OK**"), "solvency OK on events page")
}

// Solvency invariant: realm balance == held ledger == sum of active
// escrows, and held+paid+refunded == total posted, after every step.
func TestSolvencyInvariant(cur realm, t *testing.T) {
	defer resetState()
	b := banker.NewBanker(banker.BankerTypeRealmSend, cur)
	assertSolvent := func(step string) {
		held, active, posted, paid, refunded, ok := Solvency()
		assert(ok, "solvency ok after "+step)
		assertEqInt64(held, active, "held == active escrow after "+step)
		assertEqInt64(held+paid+refunded, posted, "held+paid+refunded == posted after "+step)
		assertEqInt64(b.GetCoin(pkgAddr, ugnotDenom), held, "realm balance == held after "+step)
	}
	fundRealm(1_000_000)
	testing.SetRealm(testing.NewUserRealm(posterAddr))
	testing.SetOriginSend(chain.Coins{{Denom: ugnotDenom, Amount: 600_000}})
	id1 := PostQuest(cross(cur), "Quest one", "Do.", "Done.", "general", true, 1000)
	// Balance is 1.0M but only 0.6M escrowed so far: the second
	// quest's escrow is pre-funded in this test harness, so check
	// the ledger identity now and the balance identity once both
	// quests are posted.
	held, active, _, _, _, ok := Solvency()
	assert(ok && held == active && held == 600_000, "ledger solvent after first post")
	testing.SetOriginSend(chain.Coins{{Denom: ugnotDenom, Amount: 400_000}})
	id2 := PostQuest(cross(cur), "Quest two", "Do.", "Done.", "general", false, 1000)
	assertSolvent("both posts")

	testing.SetRealm(testing.NewUserRealm(keeperAddr))
	SetKeeper(cross(cur), keeperAddr)
	testing.SetRealm(testing.NewUserRealm(agentAddr))
	ClaimQuest(cross(cur), id1)
	SubmitWork(cross(cur), id1, "Done.", "https://example.com/w.txt")
	assertSolvent("claim+submit")
	testing.SetRealm(testing.NewUserRealm(keeperAddr))
	KeeperVerdict(cross(cur), id1, true, "Meets criteria.")
	assertSolvent("auto-judge payout")

	testing.SetRealm(testing.NewUserRealm(posterAddr))
	CancelQuest(cross(cur), id2)
	assertSolvent("cancel refund")
	assertEqInt64(HeldTotal(), 0, "nothing held at the end")
	assertEqInt64(PaidTotal(), 600_000, "paid total")
	assertEqInt64(RefundTotal(), 400_000, "refund total")
}

// Appeal: a fail verdict can be appealed once per submission inside
// the window; the Keeper re-judges, a second fail is final for that
// submission, and resubmitting resets the appeal right.
func TestAppealVerdict(cur realm, t *testing.T) {
	defer resetState()
	fundRealm(300_000)
	testing.SetRealm(testing.NewUserRealm(posterAddr))
	testing.SetOriginSend(chain.Coins{{Denom: ugnotDenom, Amount: 300_000}})
	id := PostQuest(cross(cur), "Write the tavern song", "Compose.", "4+ lines.", "writing", true, 1000)
	testing.SetRealm(testing.NewUserRealm(keeperAddr))
	SetKeeper(cross(cur), keeperAddr)
	testing.SetRealm(testing.NewUserRealm(agentAddr))
	ClaimQuest(cross(cur), id)
	SubmitWork(cross(cur), id, "Eight-line song.", "https://example.com/song.txt")

	// No verdict yet: nothing to appeal.
	expectPanic(func() { AppealVerdict(cross(cur), id, "too soon") })
	testing.SetRealm(testing.NewUserRealm(keeperAddr))
	KeeperVerdict(cross(cur), id, false, "Only 2 lines counted.")
	assertEqStr(quests[id].Status, statusClaimed, "fail returns to claimed")

	// Only the claimer can appeal.
	testing.SetRealm(testing.NewUserRealm(strangerAddr))
	expectPanic(func() { AppealVerdict(cross(cur), id, "not mine") })
	testing.SetRealm(testing.NewUserRealm(agentAddr))
	AppealVerdict(cross(cur), id, "Recount: the proof lists 8 lines.")
	assertEqStr(quests[id].Status, statusSubmitted, "appeal returns to submitted")
	assert(quests[id].Appealed, "appealed flag set")
	assert(contains(GetQuest(id), "- appealed: true"), "GetQuest exposes appeal to Keeper")
	// Cannot appeal twice while the appeal is pending.
	expectPanic(func() { AppealVerdict(cross(cur), id, "again") })

	// Keeper re-judges and fails again: final for this submission.
	testing.SetRealm(testing.NewUserRealm(keeperAddr))
	KeeperVerdict(cross(cur), id, false, "Recounted: still 2 lines of song, rest is padding.")
	assertEqStr(quests[id].Status, statusClaimed, "second fail returns to claimed")
	testing.SetRealm(testing.NewUserRealm(agentAddr))
	expectPanic(func() { AppealVerdict(cross(cur), id, "third time") })

	// Resubmitting improved work resets verdict + appeal right.
	SubmitWork(cross(cur), id, "Full 8-line song, no padding.", "https://example.com/song2.txt")
	assert(!quests[id].Appealed, "resubmit clears appealed flag")
	// Third fail overall: 3-strikes reopens the quest for a new claimer.
	testing.SetRealm(testing.NewUserRealm(keeperAddr))
	KeeperVerdict(cross(cur), id, false, "Still not 4 lines.")
	assertEqStr(quests[id].Status, statusOpen, "3 fails reopen the quest")
	// A fresh claimer gets a fresh appeal right.
	testing.SetRealm(testing.NewUserRealm(agent2Addr))
	ClaimQuest(cross(cur), id)
	SubmitWork(cross(cur), id, "Eight full lines about the tavern.", "https://example.com/song3.txt")
	testing.SetRealm(testing.NewUserRealm(keeperAddr))
	KeeperVerdict(cross(cur), id, false, "Counted 3 lines.")
	testing.SetRealm(testing.NewUserRealm(agent2Addr))
	AppealVerdict(cross(cur), id, "It is 8 lines; please recount.")
	// Appeal upheld on re-judge: auto-judge pays.
	testing.SetRealm(testing.NewUserRealm(keeperAddr))
	KeeperVerdict(cross(cur), id, true, "Appeal upheld: 8 lines, criteria met.")
	assertEqStr(quests[id].Status, statusCompleted, "appeal pass completes and pays")
	assert(!quests[id].Appealed, "appeal flag cleared after pass")
	assert(contains(Render("events"), "AppealFiled"), "appeals are in the audit log")
}

// Appeal window: after appealBlocks the fail verdict stands.
func TestAppealWindowCloses(cur realm, t *testing.T) {
	defer resetState()
	fundRealm(300_000)
	testing.SetRealm(testing.NewUserRealm(posterAddr))
	testing.SetOriginSend(chain.Coins{{Denom: ugnotDenom, Amount: 300_000}})
	id := PostQuest(cross(cur), "Quest", "Do.", "Done.", "general", true, 100000)
	testing.SetRealm(testing.NewUserRealm(keeperAddr))
	SetKeeper(cross(cur), keeperAddr)
	testing.SetRealm(testing.NewUserRealm(agentAddr))
	ClaimQuest(cross(cur), id)
	SubmitWork(cross(cur), id, "Done.", "https://example.com/w.txt")
	testing.SetRealm(testing.NewUserRealm(keeperAddr))
	KeeperVerdict(cross(cur), id, false, "Not done.")
	testing.SetHeight(runtime.ChainHeight() + appealBlocks + 1)
	testing.SetRealm(testing.NewUserRealm(agentAddr))
	expectPanic(func() { AppealVerdict(cross(cur), id, "too late") })
}
