extends RefCounted
## Pure archive builder tests: filters current-round history and snapshots hands.

const RoundArchive = preload("res://scripts/game/round_archive.gd")
const RoundSettlement = preload("res://scripts/game/round_settlement.gd")
const Room = preload("res://scripts/room/room.gd")


static func title() -> String:
	return "归档快照构造器"


static func run(t) -> bool:
	var hand0 = [t.card(4), t.card(5)]
	var hand1 = [t.card(6)]
	var settlement: Dictionary = RoundSettlement.build({
		"winnerSeat": 0,
		"landlordSeats": [0],
		"playerIds": ["p0", "p1", "p2"],
		"seatNames": ["甲", "乙", "空位"],
		"poolScore": 20,
		"finishedOrder": [0],
		"cardsPlayed": [18, 5, 0],
		"remainingCards": [0, 2, 0],
		"baseScore": 10,
		"multiplier": 1,
		"bombCount": 0,
		"startScores": [100, 100, 100],
		"currentScores": [100, 100, 100],
		"hasPlayers": [true, true, false],
	})["settlement"]
	var archive := RoundArchive.build({
		"round": 3,
		"archivedAt": 12345,
		"mode": {
			"id": "classic3",
			"name": "三人斗地主",
			"playerCount": 3,
			"deckCount": 1,
			"landlordSlots": 1,
			"farmerHandCount": 17,
			"landlordGroupSize": 3,
		},
		"winnerSeat": 0,
		"settlement": settlement,
		"seats": ["p0", "p1", null],
		"hands": [hand0, hand1, []],
		"players": {
			"p0": { "name": "甲", "isBot": false, "score": 120.0 },
			"p1": { "name": "乙", "isBot": true, "score": 80.0 },
		},
		"landlordSeats": [0],
		"landlordEntitlements": [1, 0, 0],
		"cardsPlayed": [18, 5, 0],
		"bombsPlayed": [0, 0, 0],
		"finishedOrder": [0],
		"history": [
			{ "ts": 1, "round": 2, "text": "旧局", "event": null },
			{ "ts": 2, "round": 3, "text": "本局开始", "event": null },
			{ "ts": 3, "round": 3, "text": "本局结束", "event": { "type": "victory" } },
		],
	})
	t.eq(archive["round"], 3, "保留局号")
	t.eq(archive["archivedAt"], 12345, "归档时间来自显式输入")
	t.eq(archive["mode"]["name"], "三人斗地主", "模式信息完整")
	t.eq(archive["winnerCamp"], "landlord", "地主胜利阵营稳定")
	t.eq(archive["events"].size(), 2, "只归档当前局历史")
	t.eq(archive["historyText"], ["本局开始", "本局结束"], "归档历史文本稳定")
	t.eq(archive["players"].size(), 2, "空座位不进入归档玩家")
	t.eq(archive["players"][0]["roundStartScore"], 100, "参赛玩家使用结算起始分")
	t.eq(archive["players"][0]["roundDelta"], settlement["deltas"][0], "参赛玩家使用结算变化")
	t.eq(archive["players"][1]["remainingCards"], 1, "剩余手牌数稳定")
	t.eq(archive["players"][0]["finishedPosition"], 1, "出完名次稳定")
	t.eq(archive["remainingHands"].size(), 2, "只快照仍有手牌的玩家")
	t.eq(archive["remainingHands"][0]["name"], "甲", "剩余手牌玩家名稳定")
	t.eq(archive["remainingHands"][0]["cards"].size(), 2, "剩余手牌张数稳定")
	# 归档会经 ENet var_to_bytes 传输，卡牌必须是纯字典而不是 Card 对象。
	t.eq(typeof(archive["remainingHands"][0]["cards"][0]), TYPE_DICTIONARY, "归档卡牌是纯字典")
	t.eq(archive["remainingHands"][0]["cards"][0]["display"], hand0[0].display, "归档卡牌保留牌面")
	t.eq(archive["settlement"], settlement, "归档结算内容一致")
	t.eq(archive["archiveId"], ":3:12345", "归档生成稳定牌谱 ID")
	t.eq(archive["favorite"], false, "新归档默认未收藏")
	_archive_retention(t)
	return true


static func _archive_retention(t) -> void:
	var room := Room.new("R1", "classic3")
	room.replayLimit = 2
	room.append_round_archive({"archiveId": "a1", "round": 1, "archivedAt": 1, "favorite": false})
	room.append_round_archive({"archiveId": "a2", "round": 2, "archivedAt": 2, "favorite": true})
	room.append_round_archive({"archiveId": "a3", "round": 3, "archivedAt": 3, "favorite": false})
	t.eq(room.roundArchives.size(), 2, "服务器按上限裁剪普通牌谱")
	t.eq(room.roundArchives[0]["archiveId"], "a2", "收藏牌谱保留")
	t.ok(room.toggle_archive_favorite("a3", true), "牌谱可以收藏")
	room.append_round_archive({"archiveId": "a4", "round": 4, "archivedAt": 4, "favorite": false})
	t.eq(room.roundArchives.size(), 2, "收藏牌谱不受普通上限裁剪")
	t.ok(room.roundArchives.any(func(item): return item["archiveId"] == "a3"), "新收藏牌谱保留")
