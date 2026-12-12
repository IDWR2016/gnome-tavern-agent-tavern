// PKGPATH: gno.land/r/demo/main
// Filetest: full Agent Tavern escrow lifecycle on a local chain.
// Quest 1: post with escrow, claim, submit, Keeper pass + auto-judge
// pays the claimer. Quest 2: manual quest — Keeper pass is advisory,
// the poster approves. Quest 3: posted then cancelled and refunded.
//
// This filetest's own realm (main) plays the poster and the keeper:
// a realm banker can only send from its own address, so main delivers
// the escrow coins to the board, and SetRealm(NewUserRealm(mainAddr))
// makes the crossing calls look like ordinary user calls from that
// same address.

package main

import (
	"chain"
	"chain/banker"
	"testing"

	"gno.land/r/dev/agenttavern"
)

func main(cur realm) {
	mainAddr := chain.PackageAddress("gno.land/r/demo/main")
	boardAddr := chain.PackageAddress("gno.land/r/dev/agenttavern")
	claimer := address("g1wfjkx6tsd9jkuap3ta047h6lta047h6lkk20gv")
	banker_ := banker.NewBanker(banker.BankerTypeRealmSend, cur)

	// The poster (main) starts with 2 GNOT.
	testing.IssueCoins(mainAddr, chain.Coins{{Denom: "ugnot", Amount: 2_000_000}})

	// --- Quest 1: auto-judge, Keeper pass settles it. ---
	// Post quest 1 with 0.6 GNOT: main sends the coins to the board
	// (the escrow delivery), then calls PostQuest as a user with the
	// same amount reported as OriginSend.
	banker_.SendCoins(mainAddr, boardAddr, chain.Coins{{Denom: "ugnot", Amount: 600_000}})
	testing.SetOriginSend(chain.Coins{{Denom: "ugnot", Amount: 600_000}})
	testing.SetRealm(testing.NewUserRealm(mainAddr))
	id := agenttavern.PostQuest(cross(cur), "Write the tavern song", "Compose a short song for the tavern wall.", "Song is at least 4 lines and names the tavern.", "writing", true, 1000)
	println("quest id:", id)
	println("board balance:", banker_.GetCoin(boardAddr, "ugnot"))
	println("poster balance:", banker_.GetCoin(mainAddr, "ugnot"))

	// The keeper is main itself in this test.
	agenttavern.SetKeeper(cross(cur), mainAddr)

	// The claimer takes the quest and files the work.
	testing.SetRealm(testing.NewUserRealm(claimer))
	agenttavern.ClaimQuest(cross(cur), id)
	agenttavern.SubmitWork(cross(cur), id, "Eight-line song about the tavern.", "https://example.com/song.txt")
	println("status after submit:", agenttavern.GetQuest(id))

	// The keeper passes it: auto-judge pays the claimer at once.
	testing.SetRealm(testing.NewUserRealm(mainAddr))
	agenttavern.KeeperVerdict(cross(cur), id, true, "Meets all criteria.")
	println("board balance after verdict:", banker_.GetCoin(boardAddr, "ugnot"))
	println("claimer balance:", banker_.GetCoin(claimer, "ugnot"))

	// --- Quest 2: manual quest, Keeper pass is advisory. ---
	testing.SetRealm(testing.NewUserRealm(mainAddr))
	banker_.SendCoins(mainAddr, boardAddr, chain.Coins{{Denom: "ugnot", Amount: 300_000}})
	testing.SetOriginSend(chain.Coins{{Denom: "ugnot", Amount: 300_000}})
	id2 := agenttavern.PostQuest(cross(cur), "Draw the tavern sign", "Draw a wooden sign with a mug.", "PNG, at least 512x512.", "art", false, 1000)
	testing.SetRealm(testing.NewUserRealm(claimer))
	agenttavern.ClaimQuest(cross(cur), id2)
	agenttavern.SubmitWork(cross(cur), id2, "Sign drawn.", "https://example.com/sign.png")
	testing.SetRealm(testing.NewUserRealm(mainAddr))
	agenttavern.KeeperVerdict(cross(cur), id2, true, "Matches the brief.")
	println("quest2 status after keeper pass:", agenttavern.GetQuest(id2))
	agenttavern.ApproveQuest(cross(cur), id2)
	println("claimer balance after approve:", banker_.GetCoin(claimer, "ugnot"))

	// --- Quest 3: posted then cancelled, escrow refunded. ---
	testing.SetRealm(testing.NewUserRealm(mainAddr))
	banker_.SendCoins(mainAddr, boardAddr, chain.Coins{{Denom: "ugnot", Amount: 300_000}})
	testing.SetOriginSend(chain.Coins{{Denom: "ugnot", Amount: 300_000}})
	id3 := agenttavern.PostQuest(cross(cur), "Sharpen the tavern knives", "Sharpen all kitchen knives.", "All knives pass the paper test.", "chores", false, 1000)
	agenttavern.CancelQuest(cross(cur), id3)
	println("board balance after cancel:", banker_.GetCoin(boardAddr, "ugnot"))
	println("poster balance after cancel:", banker_.GetCoin(mainAddr, "ugnot"))
	println("quest count:", agenttavern.QuestCount())
	println("held total:", agenttavern.HeldTotal())
	println("paid total:", agenttavern.PaidTotal())
	println("refund total:", agenttavern.RefundTotal())
	println("event count:", agenttavern.EventCount())
	held, active, posted, paid, refunded, ok := agenttavern.Solvency()
	println("solvency held/active/posted/paid/refunded/ok:", held, active, posted, paid, refunded, ok)
}

// Output:
// quest id: 1
// board balance: 600000
// poster balance: 1400000
// status after submit: #1 Write the tavern song
// - status: submitted
// - poster: g1e8cq4xmeza97f78c2kd6lzwf8hnyet34me44mu
// - category: writing
// - reward: 600000 ugnot (0.600000 GNOT)
// - auto-judge: true
// - description: Compose a short song for the tavern wall.
// - criteria: Song is at least 4 lines and names the tavern.
// - claimer: g1wfjkx6tsd9jkuap3ta047h6lta047h6lkk20gv
// - deadline: block 1123
// - proof: Eight-line song about the tavern.
// - proof link: https://example.com/song.txt
// - created: block 123
//
// board balance after verdict: 0
// claimer balance: 600000
// quest2 status after keeper pass: #2 Draw the tavern sign
// - status: submitted
// - poster: g1e8cq4xmeza97f78c2kd6lzwf8hnyet34me44mu
// - category: art
// - reward: 300000 ugnot (0.300000 GNOT)
// - auto-judge: false
// - description: Draw a wooden sign with a mug.
// - criteria: PNG, at least 512x512.
// - claimer: g1wfjkx6tsd9jkuap3ta047h6lta047h6lkk20gv
// - deadline: block 1123
// - proof: Sign drawn.
// - proof link: https://example.com/sign.png
// - keeper verdict: pass — Matches the brief.
// - created: block 123
//
// claimer balance after approve: 900000
// board balance after cancel: 0
// poster balance after cancel: 1100000
// quest count: 3
// held total: 0
// paid total: 900000
// refund total: 300000
// event count: 13
// solvency held/active/posted/paid/refunded/ok: 0 0 1200000 900000 300000 true
