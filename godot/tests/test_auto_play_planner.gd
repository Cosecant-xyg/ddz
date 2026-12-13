extends RefCounted
## AI 托管预览规划器测试：阶段快照可展示、可执行且不写入牌局。

const AutoPlayPlanner = preload("res://scripts/server/auto_play_planner.gd")
const Room = preload("res://scripts/room/room.gd")
const Combo = preload("res://scripts/core/combo.gd")


static func title() -> String:
	return "AI 托管预览规划器"


static func run(t) -> bool:
	_reject_invalid(t)
	_bidding_phases(t)
	_playing(t)
	return true


static func _room() -> Room:
	var room := Room.new("AUTOPLAN", "classic3")
	room.seats = ["p0", "p1", "p2"]
	room.players = {
		"p0": { "id": "p0", "name": "玩家0", "seat": 0, "connected": true, "isBot": false, "score": 100 },
		"p1": { "id": "p1", "name": "玩家1", "seat": 1, "connected": true, "isBot": false, "score": 100 },
		"p2": { "id": "p2", "name": "玩家2", "seat": 2, "connected": true, "isBot": false, "score": 100 },
	}
	room.hands = [[], [], []]
	room.landlordEntitlements = [1, 0, 0]
	room.landlordSeats = [0]
	room.bids = [null, null, null]
	room.cardsPlayed = [0, 0, 0]
	room.bombsPlayed = [0, 0, 0]
	room.lowCardCounts = [null, null, null]
	return room


static func _reject_invalid(t) -> void:
	var room := _room()
	t.eq(AutoPlayPlanner.plan(room, 0), null, "等待阶段不生成托管预览")
	room.phase = "playing"
	room.turnSeat = 0
	t.eq(AutoPlayPlanner.plan(room, 2), null, "非当前行动座位不生成托管预览")
	t.eq(AutoPlayPlanner.plan(room, -1), null, "非法座位不生成托管预览")


static func _bidding_phases(t) -> void:
	var room := _room()
	room.phase = "landlordAssignment"
	room.pendingAssignmentSeat = 0
	var preview = AutoPlayPlanner.plan(room, 0)
	t.ok(preview is Dictionary, "地主指定阶段生成托管预览")
	if preview is Dictionary:
		t.eq(preview.get("action", ""), "keepLandlordAssignment", "地主指定阶段预览动作")
		t.eq(preview.get("cards", []).size(), 0, "地主指定阶段预览无牌")

	room = _room()
	room.phase = "landlordCardSelection"
	room.landlordGroupPlan = { "group-2": 0 }
	room.landlordGroups = [
		{ "id": "group-1", "cards": [], "claimedBy": null },
		{ "id": "group-2", "cards": [], "claimedBy": null },
	]
	preview = AutoPlayPlanner.plan(room, 0)
	t.ok(preview is Dictionary, "地主选组阶段生成托管预览")
	if preview is Dictionary:
		t.eq(preview.get("action", ""), "claimGroup", "地主选组阶段预览动作")
		t.eq(preview.get("groupId", ""), "group-2", "地主选组预览使用规划中的牌组")
		t.eq(preview.get("groupIndex", -1), 2, "地主选组预览带牌组序号")

	room = _room()
	room.phase = "firstPlayerSelection"
	room.firstPlayerCandidates = [0, 1]
	preview = AutoPlayPlanner.plan(room, 0)
	t.ok(preview is Dictionary, "首家选择阶段生成托管预览")
	if preview is Dictionary:
		t.eq(preview.get("action", ""), "firstPlayer", "首家选择阶段预览动作")
		t.eq(preview.get("firstSeat", -1), 0, "首家选择预览优先自己")


static func _playing(t) -> void:
	var room := _room()
	room.phase = "playing"
	room.turnSeat = 0
	room.currentCombo = null
	room.hands[0] = [t.card(7, "D"), t.card(3, "H")]
	var preview = AutoPlayPlanner.plan(room, 0)
	t.ok(preview is Dictionary, "领出阶段生成托管预览")
	if preview is Dictionary:
		t.eq(preview.get("action", ""), "play", "领出预览动作")
		t.eq(preview.get("cards", []).size(), 1, "领出预览包含一手牌")
		t.ok(preview.get("combo") != null and not preview.get("combo").is_empty(), "领出预览包含牌型")
		if preview.get("cards", []).size() == 1:
			t.eq(int(preview["cards"][0].rank), 3, "领出预览选择最小牌")
	t.eq(room.hands[0].size(), 2, "规划预览不会修改手牌")
	t.eq(room.autoPlayPreview, null, "规划预览不会写入房间")

	room.currentCombo = Combo.create_combo({ "type": "pair", "mainRank": 15, "cardCount": 2 })
	room.hands[0] = [t.card(3, "S"), t.card(4, "S")]
	preview = AutoPlayPlanner.plan(room, 0)
	t.ok(preview is Dictionary, "要不起时仍生成托管预览")
	if preview is Dictionary:
		t.eq(preview.get("action", ""), "pass", "要不起预览为不要")
		t.eq(preview.get("cards", []).size(), 0, "不要预览没有牌")
