extends RefCounted
## 出牌阶段用例：真人动作、机器人、AI 托管和超时处理共用同一套合法性边界。
## 本模块只校验并提交 Room 动作，不构建状态快照、不广播，也不处理计时调度。

const Combo = preload("res://scripts/core/combo.gd")


static func _ok() -> Dictionary:
	return { "ok": true, "statusCode": 200 }


static func _error(message: String, status_code: int = 400) -> Dictionary:
	return { "ok": false, "statusCode": status_code, "error": message }


## 从玩家手中找回实体牌，同时拒绝重复牌和非手牌。
static func _selected_hand_cards(room, seat: int, cards: Array) -> Dictionary:
	if cards.is_empty():
		return _error("请选择要出的牌")
	var hand_by_id: Dictionary = {}
	for card in room.hands[seat]:
		hand_by_id[str(card.id)] = card
	var seen: Dictionary = {}
	var selected: Array = []
	for card in cards:
		if card == null:
			return _error("选牌不在你的手牌中")
		var card_id := str(card.id)
		if seen.has(card_id):
			return _error("不能重复选择同一张牌")
		seen[card_id] = true
		if not hand_by_id.has(card_id):
			return _error("选牌不在你的手牌中")
		selected.append(hand_by_id[card_id])
	return { "cards": selected }


## combo 只需携带调用方声明的 key，最终提交的字段以牌型引擎重新识别出的结果为准。
static func play(room, player: Dictionary, cards: Array, combo) -> Dictionary:
	var seat: int = int(player["seat"])
	if room.phase != "playing":
		return _error("当前不是出牌阶段", 409)
	if room.turnSeat == null or int(room.turnSeat) != seat:
		return _error("还没轮到你出牌", 409)
	var picked: Dictionary = _selected_hand_cards(room, seat, cards)
	if not bool(picked.get("ok", true)):
		return picked
	var selected: Array = picked["cards"]
	var options: Array = Combo.list_combos(selected)
	if options.is_empty():
		return _error("这组牌型不合法")
	if not (combo is Dictionary) or combo.is_empty():
		return _error("牌型声明无效")
	var canonical: Variant = null
	var declared_key: String = str(combo.get("key", ""))
	for option in options:
		if str(option["key"]) == declared_key:
			canonical = option
			break
	if canonical == null:
		return _error("声明的牌型与选牌不符")
	if not room.can_beat_current(canonical):
		return _error("这手牌压不过上家")
	room.commit_play(player, selected, canonical as Dictionary)
	return _ok()


static func pass_turn(room, player: Dictionary, reason: String = "") -> Dictionary:
	var seat: int = int(player["seat"])
	if room.phase != "playing":
		return _error("当前不是出牌阶段", 409)
	if room.turnSeat == null or int(room.turnSeat) != seat:
		return _error("还没轮到你不要", 409)
	if room.currentCombo == null or room.currentCombo.is_empty():
		return _error("这一轮必须先出牌，不能直接不要", 409)
	room.commit_pass(player, reason)
	return _ok()