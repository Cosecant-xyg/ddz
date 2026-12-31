extends RefCounted
## 房间社交用例：聊天文本归一化和礼物投掷。
## 只修改聊天/礼物与局外资源字段；动作路由和状态快照由 Actions 负责。

const Room = preload("res://scripts/room/room.gd")
const Seats = preload("res://scripts/core/seats.gd")
const Util = preload("res://scripts/core/util.gd")

const INITIAL_SCORE := 100
const MAX_CHAT_LENGTH := 80

const GIFT_ITEMS: Dictionary = {
	"egg": { "id": "egg", "name": "臭鸡蛋", "price": 1 },
	"tomato": { "id": "tomato", "name": "烂番茄", "price": 10 },
	"flower": { "id": "flower", "name": "鲜花", "price": 100 },
	"silver": { "id": "silver", "name": "白银", "price": 1000 },
	"gold": { "id": "gold", "name": "黄金", "price": 1000000 },
	"diamond": { "id": "diamond", "name": "钻石", "price": 1000000000 },
}


static func gift_items_public() -> Array:
	var result: Array = []
	for key in GIFT_ITEMS.keys():
		var item: Dictionary = GIFT_ITEMS[key]
		result.append({
			"id": str(item.get("id", key)),
			"name": str(item.get("name", "")),
			"price": item.get("price", 0),
		})
	return result


static func _error(message: String, status_code: int = 400, extra: Dictionary = {}) -> Dictionary:
	var result := { "ok": false, "statusCode": status_code, "error": message }
	for key in extra.keys():
		result[key] = extra[key]
	return result


static func _ok(extra: Dictionary = {}) -> Dictionary:
	var result := { "ok": true, "statusCode": 200 }
	for key in extra.keys():
		result[key] = extra[key]
	return result


static func _is_blank(value) -> bool:
	return value == null or (typeof(value) == TYPE_STRING and value == "")


static func normalize_chat_text(input) -> String:
	var text := str(input if input != null else "").strip_edges()
	if text.length() > MAX_CHAT_LENGTH:
		text = text.substr(0, MAX_CHAT_LENGTH)
	return text


static func chat(room: Room, player: Dictionary, body: Dictionary) -> Dictionary:
	var text := normalize_chat_text(body.get("text"))
	if text == "":
		return _error("聊天内容不能为空")
	room.push_chat_message(player, text)
	return _ok()


static func _non_negative_int(value, fallback: int = 0) -> int:
	if not Util.is_number(value) or not is_finite(float(value)):
		return fallback
	return maxi(0, int(value))


static func gift(room: Room, player: Dictionary, body: Dictionary) -> Dictionary:
	var raw_target = body.get("targetSeat")
	if _is_blank(raw_target):
		return _error("请选择礼物接收者")
	var item_id := str(body.get("itemId", ""))
	if not GIFT_ITEMS.has(item_id):
		return _error("礼物不存在")
	var item: Dictionary = GIFT_ITEMS[item_id]
	if not Util.is_int(raw_target) or int(raw_target) == int(player["seat"]):
		return _error("请选择其他玩家作为礼物接收者")
	var target_seat := int(raw_target)
	var target = Seats.player_at(room, target_seat)
	if target == null:
		return _error("接收者不在房间内", 409)
	var sender_charm := _non_negative_int(player.get("charm", 0))
	var price := int(item["price"])
	if sender_charm < price:
		return _error(
			"魅力不足，%s需要 %s 魅力" % [str(item["name"]), Room.format_score(price)],
			409
		)
	# 送礼只消耗发送者魅力，不改变牌局积分或接收者资源。
	player["charm"] = sender_charm - price
	room.giftSeq += 1
	var gift := {
		"id": "gift-%d-%d" % [Room.now_ms(), room.giftSeq],
		"fromSeat": int(player["seat"]),
		"fromName": player["name"],
		"toSeat": target_seat,
		"toName": target["name"],
		"itemId": item["id"],
		"itemName": item["name"],
		"price": price,
		"ts": Room.now_ms(),
	}
	room.giftEvents.append(gift)
	if room.giftEvents.size() > 20:
		room.giftEvents.pop_front()
	var event := gift.duplicate()
	event["type"] = "gift"
	room.push_history("%s 向 %s 投掷了 %s（%s 魅力）" % [
		str(player["name"]),
		str(target["name"]),
		str(item["name"]),
		Room.format_score(price),
	], event)
	return _ok({ "gift": gift })


## 积分与欢乐豆固定 1:1 双向兑换。服务端校验方向、整数数量与余额。
static func exchange_resources(room: Room, player: Dictionary, body: Dictionary) -> Dictionary:
	var direction := str(body.get("direction", "")).strip_edges()
	if direction != "scoreToBeans" and direction != "beansToScore":
		return _error("未知的兑换方向")
	var raw_amount = body.get("amount")
	if not Util.is_int(raw_amount) or int(raw_amount) <= 0:
		return _error("兑换数量必须是正整数")
	var amount := int(raw_amount)
	var current_score := float(player["score"]) if Util.is_number(player["score"]) else float(INITIAL_SCORE)
	var current_beans := _non_negative_int(player.get("beans", 0))
	if direction == "scoreToBeans":
		if current_score < float(amount):
			return _error("积分不足，无法兑换 %s 欢乐豆" % Room.format_score(amount), 409)
		player["score"] = current_score - float(amount)
		player["beans"] = current_beans + amount
	else:
		if current_beans < amount:
			return _error("欢乐豆不足，无法兑换 %s 积分" % Room.format_score(amount), 409)
		player["beans"] = current_beans - amount
		player["score"] = current_score + float(amount)
	return _ok({
		"exchange": {
			"direction": direction,
			"amount": amount,
			"score": player["score"],
			"beans": player["beans"],
		},
	})