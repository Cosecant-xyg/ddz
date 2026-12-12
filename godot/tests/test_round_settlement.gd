extends RefCounted
## Pure settlement builder tests: no Room mutation and stable snapshot fields.

const RoundSettlement = preload("res://scripts/game/round_settlement.gd")


static func title() -> String:
	return "结算快照构造器"


static func run(t) -> bool:
	var built := RoundSettlement.build({
		"winnerSeat": 0,
		"landlordSeats": [0],
		"playerIds": ["p0", "p1", "p2"],
		"seatNames": ["甲", "乙", "丙"],
		"poolScore": 100,
		"finishedOrder": [0],
		"cardsPlayed": [20, 6, 2],
		"remainingCards": [0, 14, 18],
		"baseScore": 10,
		"multiplier": 2,
		"bombCount": 1,
		"startScores": [100, 100, 100],
		"currentScores": [100, 100, 100],
		"hasPlayers": [true, true, true],
	})
	var settlement: Dictionary = built["settlement"]
	t.eq(settlement["winnerSeat"], 0, "保留胜者座位")
	t.eq(settlement["landlordWon"], true, "地主身份决定胜方")
	t.eq(settlement["poolScore"], 100, "结算池分稳定")
	t.eq(settlement["startScores"], [100, 100, 100], "起始分原样保存")
	t.eq(settlement["playerIds"], ["p0", "p1", "p2"], "玩家 ID 原样保存")
	t.eq(settlement["endScores"][0], 200.0, "地主获胜后加上分数变化")
	t.ok(settlement["deltas"][0] > 0, "胜方获得分数")
	t.eq(int(settlement["deltas"][0]) + int(settlement["deltas"][1]) + int(settlement["deltas"][2]), 0, "结算保持零和")
	t.eq(built["historyEvent"]["type"], "victory", "结算事件类型稳定")
	t.ok(str(built["historyText"]).contains("地主阵营获胜"), "结算历史文案稳定")

	var empty_landlord := RoundSettlement.build({
		"winnerSeat": 0,
		"landlordSeats": [],
		"playerIds": ["p0"],
	})
	t.eq(empty_landlord, {}, "没有地主时返回空快照")

	var farmer_win := RoundSettlement.build({
		"winnerSeat": 2,
		"landlordSeats": [0],
		"playerIds": ["p0", "p1", "p2"],
		"seatNames": ["甲", "乙", "丙"],
		"poolScore": 30,
		"finishedOrder": [2],
		"cardsPlayed": [10, 8, 12],
		"remainingCards": [10, 5, 0],
		"startScores": [100.0, 100.0, 100.0],
		"currentScores": [100.0, 100.0, 100.0],
		"hasPlayers": [true, true, true],
	})
	t.eq(farmer_win["settlement"]["landlordWon"], false, "农民出完时农民阵营获胜")
	t.eq(farmer_win["historyEvent"]["camp"], "农民", "农民胜利事件阵营正确")
	t.eq(farmer_win["settlement"]["endScores"][0], 70.0, "地主失败扣分写入结束分")
	t.ok(float(farmer_win["settlement"]["endScores"][2]) > 100.0, "农民胜者获得结束分")
	return true