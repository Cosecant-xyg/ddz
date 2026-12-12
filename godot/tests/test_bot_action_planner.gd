extends RefCounted
## 机器人动作规划测试：验证阶段动作快照与兜底分支。

const BotActionPlanner = preload("res://scripts/server/bot_action_planner.gd")
const Room = preload("res://scripts/room/room.gd")
const Combo = preload("res://scripts/core/combo.gd")


static func title() -> String:
	return "机器人动作规划器"


static func run(t) -> bool:
	_landlord_phases(t)
	_bid_and_play(t)
	return true


static func _room(seat_count: int = 3) -> Room:
	var room := Room.new("BOTACT", "classic3")
	room.seats = []
	room.hands = []
	room.landlordEntitlements = []
	room.markerCounts = []
	room.bids = []
	room.roundStartScores = []
	room.cardsPlayed = []
	room.bombsPlayed = []
	room.lowCardCounts = []
	for seat in seat_count:
		room.seats.append("p%d" % seat)
		room.hands.append([])
		room.landlordEntitlements.append(0)
		room.markerCounts.append(0)
		room.bids.append(null)
		room.roundStartScores.append(100)
		room.cardsPlayed.append(0)
		room.bombsPlayed.append(0)
		room.lowCardCounts.append(null)
		room.players["p%d" % seat] = {
			"id": "p%d" % seat, "name": "机器人%d" % (seat + 1), "seat": seat,
			"isBot": true, "connected": true, "score": 100,
		}
	return room


static func _landlord_phases(t) -> void:
	var room := _room()
	var player: Dictionary = room.players["p0"]
	room.phase = "landlordAssignment"
	room.pendingAssignmentSeat = 0
	t.eq(BotActionPlanner.plan(room, player).get("action"), "keepLandlordAssignment", "地主指定阶段生成独龙动作")

	room.phase = "landlordCardSelection"
	room.landlordSeats = [0]
	room.landlordEntitlements = [1, 0, 0]
	room.landlordGroupPlan = { "group-2": 0 }
	room.landlordGroups = [
		{ "id": "group-1", "cards": [], "claimedBy": null },
		{ "id": "group-2", "cards": [], "claimedBy": null },
	]
	var claim = BotActionPlanner.plan(room, player)
	t.eq(claim.get("action"), "claimGroup", "地主选组阶段生成选组动作")
	t.eq(claim.get("groupId"), "group-2", "选择规划中的地主牌组")

	room.phase = "firstPlayerSelection"
	room.firstPlayerCandidates = [0, 1]
	t.eq(BotActionPlanner.plan(room, player).get("firstSeat"), 0, "首家阶段候选包含自己时选自己")


static func _bid_and_play(t) -> void:
	var room := _room()
	var player: Dictionary = room.players["p0"]
	room.phase = "bidding"
	room.bids = [null, null, null]
	t.eq(BotActionPlanner.plan(room, player).get("score"), 1, "无人叫分时机器人叫 1 分")
	room.bids[1] = 2
	t.eq(BotActionPlanner.plan(room, player).get("score"), 0, "已有叫分时机器人不叫")

	room.phase = "playing"
	room.turnSeat = 0
	room.currentCombo = null
	room.hands[0] = [t.card(7, "D"), t.card(3, "H")]
	var lead = BotActionPlanner.plan(room, player)
	t.eq(lead.get("action"), "play", "领出阶段生成出牌动作")
	t.eq(lead.get("cards", []).size(), 1, "兜底领出只出一张")
	t.eq(int(lead["cards"][0].rank), 3, "兜底领出选择最小牌")

	room.currentCombo = Combo.create_combo({ "type": "pair", "mainRank": 15, "cardCount": 2 })
	room.hands[0] = [t.card(3, "S"), t.card(4, "S")]
	var pass_action = BotActionPlanner.plan(room, player)
	t.eq(pass_action.get("action"), "pass", "无法压制非单张时生成不要动作")
