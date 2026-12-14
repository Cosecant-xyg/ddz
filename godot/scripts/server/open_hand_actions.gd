extends RefCounted
## 明牌用例：校验权限后提交 Room 状态；广播、计时和快照由服务器编排层处理。

const OpenHandRules = preload("res://scripts/room/open_hand_rules.gd")


static func declare(room, player: Dictionary) -> Dictionary:
	if not OpenHandRules.can_declare(room, player):
		if room.phase != "playing":
			return _error("当前不是出牌阶段", 409)
		if not room.playedCards.is_empty():
			return _error("已经有人开始出牌，不能再明牌", 409)
		if bool(player.get("isBot", false)):
			return _error("AI 不会主动明牌", 409)
		if room.openHandSeats.has(int(player["seat"])):
			return _error("本局已经明牌", 409)
		return _error("当前不能明牌", 409)
	room.declare_open_hand(player)
	return { "ok": true, "statusCode": 200 }


static func _error(message: String, status_code: int = 400) -> Dictionary:
	return { "ok": false, "statusCode": status_code, "error": message }
