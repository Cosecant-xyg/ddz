extends RefCounted
## 出牌阶段共享用例测试：真人、机器人、托管和超时共用同一套校验。

const Combo = preload("res://scripts/core/combo.gd")
const PlayingPhaseActions = preload("res://scripts/server/playing_phase_actions.gd")
const Room = preload("res://scripts/room/room.gd")


static func title() -> String:
	return "出牌阶段共享用例"


static func _room() -> Room:
	var room := Room.new("PLAYING-PHASE", "classic3")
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
		}
		room.hands[seat] = []
	room.phase = "playing"
	room.landlordSeats = [0]
	room.landlordEntitlements = [1, 0, 0]
	room.landlordMarkerTotal = 1
	room.landlordWinNeed = 1
	room.farmerWinNeed = 2
	room.turnSeat = 0
	return room


static func run(t) -> bool:
	_play(t)
	_pass(t)
	return true


static func _play(t) -> void:
	var room := _room()
	room.hands[0] = [t.card(3, "S"), t.card(9, "H"), t.card(9, "S")]
	room.hands[1] = [t.card(4, "S")]
	room.hands[2] = [t.card(5, "S")]
	var three = room.hands[0][0]
	var result := PlayingPhaseActions.play(room, room.players["p0"], [three], Combo.analyze_combo([three]))
	t.eq(result["ok"], true, "合法领出成功")
	t.eq(room.hands[0].size(), 2, "出牌后从手牌移除实体牌")
	t.eq(room.turnSeat, 1, "成功后推进行动座位")

	room = _room()
	room.hands[0] = [t.card(3, "S")]
	room.turnSeat = 1
	var out_of_turn := PlayingPhaseActions.play(
		room, room.players["p0"], [room.hands[0][0]], Combo.analyze_combo([room.hands[0][0]])
	)
	t.eq(out_of_turn["statusCode"], 409, "非当前行动者不能出牌")

	room = _room()
	room.hands[0] = [t.card(3, "S")]
	var card = room.hands[0][0]
	var duplicate := PlayingPhaseActions.play(
		room, room.players["p0"], [card, card], Combo.analyze_combo([card])
	)
	t.eq(duplicate["statusCode"], 400, "重复实体牌被拒绝")
	t.eq(room.hands[0].size(), 1, "拒绝动作不修改手牌")

	room = _room()
	room.hands[0] = [t.card(3, "S")]
	room.hands[1] = [t.card(4, "S")]
	var foreign := PlayingPhaseActions.play(
		room, room.players["p0"], [room.hands[1][0]], Combo.analyze_combo([room.hands[1][0]])
	)
	t.eq(foreign["statusCode"], 400, "非本人手牌被拒绝")

	room = _room()
	room.hands[0] = [t.card(9, "S")]
	var forged := Combo.create_combo({ "type": "single", "mainRank": 10, "cardCount": 1 })
	var mismatch := PlayingPhaseActions.play(room, room.players["p0"], [room.hands[0][0]], forged)
	t.eq(mismatch["statusCode"], 400, "声明的牌型与选牌不符时拒绝")

	room = _room()
	room.hands[0] = [t.card(9, "S")]
	room.hands[1] = [t.card(10, "S")]
	room.currentCombo = Combo.analyze_combo([room.hands[1][0]])
	room.lastPlaySeat = 1
	var too_small := PlayingPhaseActions.play(
		room, room.players["p0"], [room.hands[0][0]], Combo.analyze_combo([room.hands[0][0]])
	)
	t.eq(too_small["statusCode"], 400, "压不过桌面牌时拒绝")
	t.eq(room.hands[0].size(), 1, "非法跟牌不移除手牌")


static func _pass(t) -> void:
	var room := _room()
	var leading := PlayingPhaseActions.pass_turn(room, room.players["p0"])
	t.eq(leading["statusCode"], 409, "领出时不能直接不要")
	t.eq(room.turnSeat, 0, "拒绝不要后不推进座位")

	room = _room()
	room.currentCombo = Combo.create_combo({ "type": "single", "mainRank": 8, "cardCount": 1 })
	room.lastPlaySeat = 2
	room.turnSeat = 1
	var out_of_turn := PlayingPhaseActions.pass_turn(room, room.players["p0"])
	t.eq(out_of_turn["statusCode"], 409, "非当前行动者不能不要")

	var passed := PlayingPhaseActions.pass_turn(room, room.players["p1"], "超时自动不要")
	t.eq(passed["ok"], true, "跟牌阶段可以不要")
	t.ok(
		room.history.any(func(entry: Dictionary) -> bool: return str(entry["text"]).contains("超时自动不要")),
		"不要原因写入历史"
	)
