extends RefCounted
## 真人回合超时控制器测试：跟牌自动不要、领出自动出牌与异常兜底。

const TurnTimeoutController = preload("res://scripts/server/turn_timeout_controller.gd")
const Room = preload("res://scripts/room/room.gd")
const Combo = preload("res://scripts/core/combo.gd")


static func title() -> String:
	return "真人回合超时控制器"


static func run(t) -> bool:
	_follow_timeout(t)
	_lead_timeout(t)
	_empty_hand(t)
	return true


static func _room() -> Room:
	var room := Room.new("TIMEOUT-CTRL", "classic3")
	for seat in 3:
		var id := "p%d" % seat
		room.seats[seat] = id
		room.players[id] = {
			"id": id, "name": "玩家%d" % seat, "seat": seat,
			"connected": true, "isBot": false, "score": 100,
		}
	room.phase = "playing"
	room.turnSeat = 0
	room.currentCombo = Combo.create_combo({ "type": "single", "mainRank": 8, "cardCount": 1 })
	room.lastPlaySeat = 1
	room.hands[0] = []
	room.hands[1] = []
	room.hands[2] = []
	return room


static func _follow_timeout(t) -> void:
	var room := _room()
	room.hands[0] = [t.card(9, "S")]
	room.hands[1] = [t.card(9, "D")]
	var result := TurnTimeoutController.execute(room, room.players["p0"])
	t.eq(result["handled"], true, "跟牌超时执行不要")
	t.eq(result["action"], "pass", "跟牌超时动作是不要")
	t.eq(room.turnSeat, 1, "跟牌超时后轮转到下一位")
	t.ok(room.history.any(func(entry: Dictionary) -> bool:
		return str(entry["text"]).contains("出牌超时，自动不要")
	), "跟牌超时写入历史")


static func _lead_timeout(t) -> void:
	var room := _room()
	room.currentCombo = null
	room.currentCards = []
	room.lastPlaySeat = null
	room.passCount = 0
	room.hands[0] = [t.card(5, "H"), t.card(3, "S"), t.card(4, "C")]
	room.hands[1] = [t.card(9, "D")]
	room.hands[2] = [t.card(10, "D")]
	var before: int = int(room.hands[0].size())
	var result := TurnTimeoutController.execute(room, room.players["p0"])
	t.eq(result["handled"], true, "领出超时执行自动出牌")
	t.eq(result["action"], "play", "领出超时动作是出牌")
	t.eq(room.hands[0].size(), before - 1, "自动出牌从手牌移除实体牌")
	t.ok(room.history.any(func(entry: Dictionary) -> bool:
		return str(entry["text"]).contains("出牌超时，系统自动出牌")
	), "领出超时写入系统自动出牌历史")


static func _empty_hand(t) -> void:
	var room := _room()
	room.currentCombo = null
	room.currentCards = []
	room.lastPlaySeat = null
	room.hands[0] = []
	var result := TurnTimeoutController.execute(room, room.players["p0"])
	t.eq(result, { "handled": false, "action": "none", "reason": "" }, "无合法领出牌时安全返回")
	t.eq(room.turnSeat, 0, "无合法动作时不推进回合")