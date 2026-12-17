extends RefCounted
## 地主阶段共享用例测试：真人动作、机器人/AI 托管共用边界。

const Room = preload("res://scripts/room/room.gd")
const LandlordPhaseActions = preload("res://scripts/server/landlord_phase_actions.gd")


static func title() -> String:
	return "地主阶段共享用例"


static func _room() -> Room:
	var room := Room.new("LANDLORD-PHASE", "classic3")
	room.hostId = "p0"
	for seat in 3:
		var id := "p%d" % seat
		room.seats[seat] = id
		room.players[id] = {
			"id": id,
			"name": "P%d" % seat,
			"seat": seat,
			"connected": true,
			"isBot": seat > 0,
			"score": 100,
			"joinedAt": 0,
		}
		room.hands[seat] = []
	return room


static func run(t) -> bool:
	_bid(t)
	_assignment(t)
	_claim_group(t)
	_first_player(t)
	return true


static func _bid(t) -> void:
	var room := _room()
	room.phase = "bidding"
	room.bidTurnSeat = 0
	var result := LandlordPhaseActions.bid(room, room.players["p0"], 2.0)
	t.eq(result["ok"], true, "JSON 风格整数叫分成功")
	t.eq(room.bids[0], 2, "叫分写入座位")
	t.eq(str(room.lastAction.get("type", "")), "bid", "叫分同步记录为可播报动作")
	t.eq(int(room.lastAction.get("score", -1)), 2, "叫分动作携带分数")
	t.eq(room.bidTurnSeat, 1, "叫分后轮到下一家")
	var again := LandlordPhaseActions.bid(room, room.players["p0"], 0)
	t.eq(again["statusCode"], 409, "同一家不能重复叫分")

	room = _room()
	room.phase = "bidding"
	room.bidTurnSeat = 0
	var decimal := LandlordPhaseActions.bid(room, room.players["p0"], 2.5)
	t.eq(decimal["statusCode"], 400, "小数叫分被拒绝")
	var out_of_turn := LandlordPhaseActions.bid(room, room.players["p1"], 1)
	t.eq(out_of_turn["statusCode"], 409, "非当前叫分者被拒绝")


static func _assignment(t) -> void:
	var room := _room()
	room.phase = "landlordAssignment"
	room.pendingAssignmentSeat = 0
	room.landlordSeats = [0]
	room.landlordEntitlements = [2, 0, 0]
	room.markerCounts = [2, 0, 0]
	var assigned := LandlordPhaseActions.assign_landlord(room, room.players["p0"], { "targetSeat": 1 })
	t.eq(assigned["ok"], true, "无标记玩家可被指定为地主")
	t.eq(room.landlordSeats, [0, 1], "指定后地主集合更新")
	t.eq(room.landlordEntitlements, [1, 1, 0], "地主名额转移")
	t.eq(room.phase, "landlordCardSelection", "名额分配完进入选组")
	var denied := LandlordPhaseActions.assign_landlord(room, room.players["p0"], { "targetSeat": 2 })
	t.eq(denied["statusCode"], 409, "选组阶段不能继续指定")

	room = _room()
	room.phase = "landlordAssignment"
	room.pendingAssignmentSeat = 0
	room.landlordSeats = [0]
	room.landlordEntitlements = [1, 0, 0]
	room.markerCounts = [1, 0, 0]
	var kept := LandlordPhaseActions.keep_landlord_assignment(room, room.players["p0"], "auto")
	t.eq(kept["ok"], true, "托管可保留全部名额")
	t.ok(room.history.any(func(entry: Dictionary) -> bool: return str(entry["text"]).contains("AI 托管")),
		"托管保留名额沿用专用历史文案")


static func _claim_group(t) -> void:
	var room := _room()
	room.phase = "landlordCardSelection"
	room.landlordSeats = [0]
	room.landlordEntitlements = [1, 0, 0]
	room.landlordGroups = [
		{ "id": "group-1", "cards": [], "claimedBy": null },
		{ "id": "group-2", "cards": [], "claimedBy": null },
	]
	var claimed := LandlordPhaseActions.claim_landlord_group(room, room.players["p0"], "group-2")
	t.eq(claimed["ok"], true, "地主可领取待选牌组")
	t.eq(room.landlordGroups[1]["claimedBy"], 0, "领取记录写入牌组")
	var taken := LandlordPhaseActions.claim_landlord_group(room, room.players["p1"], "group-2")
	t.eq(taken["statusCode"], 409, "非地主不能领取已选牌组")
	var missing := LandlordPhaseActions.claim_landlord_group(room, room.players["p0"], "missing")
	t.eq(missing["statusCode"], 409, "没有待选名额时拒绝")


static func _first_player(t) -> void:
	var room := _room()
	room.phase = "firstPlayerSelection"
	room.landlordSeats = [0]
	room.firstPlayerCandidates = [0, 1]
	room.hands = [[], [], []]
	var selected := LandlordPhaseActions.select_first_player(room, room.players["p0"], 1.0, false)
	t.eq(selected["ok"], true, "地主可选择并列候选先手")
	t.eq(room.phase, "playing", "先手选择后进入出牌")
	t.eq(room.turnSeat, 1, "首位出牌座位正确")

	room = _room()
	room.phase = "firstPlayerSelection"
	room.landlordSeats = [0]
	room.firstPlayerCandidates = [0, 1]
	var denied := LandlordPhaseActions.select_first_player(room, room.players["p1"], 0)
	t.eq(denied["statusCode"], 409, "非地主不能决定先手")
	t.eq(room.phase, "firstPlayerSelection", "拒绝后不推进阶段")
