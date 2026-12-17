extends RefCounted
## 加倍卡动作：校验询问阶段与真人座位权限，再把倍率结算写入 Room。

const StateAbilities = preload("res://scripts/room/state_abilities.gd")


static func use(room, player: Dictionary) -> Dictionary:
	if not StateAbilities.can_use_double_card(room, player):
		if room.phase != "postLandlordDecision":
			return _error("当前不是加倍/明牌询问阶段", 409)
		if bool(player.get("isBot", false)):
			return _error("AI 不会主动使用加倍卡", 409)
		if room.doubleCardSeats.has(int(player.get("seat", -1))):
			return _error("本局已经使用加倍卡", 409)
		return _error("当前不能使用加倍卡", 409)
	room.use_double_card(player)
	return { "ok": true, "statusCode": 200 }


static func _error(message: String, status_code: int = 400) -> Dictionary:
	return { "ok": false, "statusCode": status_code, "error": message }
