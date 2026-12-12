extends RefCounted
## 机器人回合规划测试：行动者判定与兜底选牌的纯读取语义。

const BotTurnPlanner = preload("res://scripts/server/bot_turn_planner.gd")
const Room = preload("res://scripts/room/room.gd")
const Combo = preload("res://scripts/core/combo.gd")


static func title() -> String:
	return "机器人回合规划器"


static func run(t) -> bool:
	_selection_priority(t)
	_first_player_priority(t)
	_turn_seats(t)
	_choose_card(t)
	return true


static func _room(seat_count: int = 3) -> Room:
	var room := Room.new("BOTPLAN", "classic3")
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
			"id": "p%d" % seat, "name": "玩家%d" % (seat + 1), "seat": seat,
			"isBot": false, "connected": true, "score": 100,
		}
	return room


static func _set_bot(room: Room, seat: int, is_bot: bool) -> void:
	room.players[room.seats[seat]]["isBot"] = is_bot


static func _setup_group_pick(room: Room, picks: Dictionary) -> void:
	room.phase = "landlordCardSelection"
	room.landlordSeats = [0, 1]
	room.landlordEntitlements = [int(picks.get(0, 0)), int(picks.get(1, 0)), 0]
	room.landlordGroups = []
	var serial := 0
	for seat in room.landlordSeats:
		for _pick in int(picks.get(seat, 0)):
			serial += 1
			room.landlordGroups.append({ "id": "group-%d" % serial, "cards": [], "claimedBy": null })


static func _bot_seat(room: Room) -> Variant:
	var player = BotTurnPlanner.current_bot_turn_player(room)
	return int(player["seat"]) if player != null else null


static func _selection_priority(t) -> void:
	# 场景 1：机器人依次完成自己的选组额度，不重复行动。
	var room := _room()
	_set_bot(room, 0, true)
	_set_bot(room, 1, true)
	_setup_group_pick(room, {0: 1, 1: 1})
	t.eq(_bot_seat(room), 0, "全 AI 地主依次选组")
	room.landlordGroups[0]["claimedBy"] = 0
	t.eq(_bot_seat(room), 1, "已选完的 AI 不重复行动")
	room.landlordGroups[1]["claimedBy"] = 1
	t.eq(BotTurnPlanner.current_bot_turn_player(room), null, "全部 AI 完成选组后返回空")

	# 场景 2：真人待选时机器人不抢答，真人完成后机器人继续。
	room = _room()
	_set_bot(room, 0, false)
	_set_bot(room, 1, true)
	_setup_group_pick(room, {0: 1, 1: 1})
	t.eq(BotTurnPlanner.current_bot_turn_player(room), null, "真人地主待选组时机器人不抢答")
	room.landlordGroups[1]["claimedBy"] = 0
	t.eq(_bot_seat(room), 1, "真人选完后机器人继续")
	_set_bot(room, 1, false)
	t.eq(BotTurnPlanner.current_bot_turn_player(room), null, "没有机器人待选组时返回空")


static func _first_player_priority(t) -> void:
	var room := _room()
	room.phase = "firstPlayerSelection"
	room.landlordSeats = [0, 1]
	_set_bot(room, 0, true)
	_set_bot(room, 1, false)
	t.eq(BotTurnPlanner.current_bot_turn_player(room), null, "地主有真人时机器人不抢首家")
	_set_bot(room, 1, true)
	t.eq(_bot_seat(room), 0, "全 AI 地主时返回首家机器人")


static func _turn_seats(t) -> void:
	var room := _room()
	room.phase = "bidding"
	room.bidTurnSeat = 1
	_set_bot(room, 1, true)
	t.eq(_bot_seat(room), 1, "叫分阶段识别当前机器人")
	room.bidTurnSeat = 2
	t.eq(BotTurnPlanner.current_bot_turn_player(room), null, "非机器人叫分座位返回空")
	room.phase = "playing"
	room.turnSeat = 2
	_set_bot(room, 2, true)
	t.eq(_bot_seat(room), 2, "出牌阶段识别当前机器人")
	room.turnSeat = 0
	t.eq(BotTurnPlanner.current_bot_turn_player(room), null, "真人出牌座位返回空")


static func _choose_card(t) -> void:
	var room := _room()
	room.turnSeat = 0
	room.currentCombo = null
	room.hands[0] = [t.card(7, "D"), t.card(3, "H"), t.card(5, "S")]
	var lead = BotTurnPlanner.choose_bot_card(room, 0)
	t.ok(lead != null, "领出兜底能找到牌")
	if lead != null:
		t.eq(int(lead.rank), 3, "领出兜底选最小点数的单张")
	room.currentCombo = Combo.create_combo({ "type": "single", "mainRank": 4, "cardCount": 1 })
	room.hands[0] = [t.card(6, "D"), t.card(4, "H"), t.card(5, "C"), t.card(5, "S")]
	var follow = BotTurnPlanner.choose_bot_card(room, 0)
	t.ok(follow != null, "跟单张兜底能找到可压牌")
	if follow != null:
		t.eq(int(follow.rank), 5, "跟单张选择最小可压牌")
		t.eq(follow.suit, "S", "同点数按花色顺序选牌")
	room.currentCombo = Combo.create_combo({ "type": "pair", "mainRank": 4, "cardCount": 2 })
	t.eq(BotTurnPlanner.choose_bot_card(room, 0), null, "跟非单张时兜底不拆单张")
	t.eq(BotTurnPlanner.choose_bot_card(room, 99), null, "非法座位安全返回空")
