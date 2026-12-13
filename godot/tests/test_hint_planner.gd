extends RefCounted
## 提示规划器测试：直接验证纯读取的候选生成与稳定排序。

const HintPlanner = preload("res://scripts/server/hint_planner.gd")
const Room = preload("res://scripts/room/room.gd")
const Combo = preload("res://scripts/core/combo.gd")


static func title() -> String:
	return "斗地主提示规划器"


static func run(t) -> bool:
	_follow_hint(t)
	_lead_structure(t)
	_rotation(t)
	_pass_hint(t)
	_group_index(t)
	return true


static func _room(t) -> Room:
	var room := Room.new("HINT", "classic3")
	room.phase = "playing"
	room.turnSeat = 0
	room.lastPlaySeat = 1
	return room


static func _follow_hint(t) -> void:
	var room := _room(t)
	room.hands[0] = t.cards([[3, 1], [4, 1]])
	room.currentCombo = Combo.create_combo({
		"type": "single", "mainRank": 3, "cardCount": 1,
	})
	var hint = HintPlanner.hint_for(room, 0, 0)
	t.ok(hint != null and hint.get("action") == "play", "有合法压制牌时返回出牌提示")
	if hint is Dictionary:
		t.eq(hint.get("cards", []).size(), 1, "跟单张只提示一张")
		if hint.get("cards", []).size() == 1:
			t.eq(int(hint["cards"][0]["rank"]), 4, "跟牌优先提示最小可压牌")


static func _lead_structure(t) -> void:
	var room := _room(t)
	room.currentCombo = null
	room.currentCards = []
	room.lastPlaySeat = null
	room.hands[0] = t.cards([[3, 3], [7, 1]])
	var hint = HintPlanner.hint_for(room, 0, 0)
	t.ok(hint != null and hint.get("action") == "play", "领出返回提示")
	if hint is Dictionary:
		t.eq(hint.get("cards", []).size(), 3, "领出不会优先拆完整三张")
		if hint.get("cards", []).size() == 3:
			t.eq(int(hint["cards"][0]["rank"]), 3, "完整三张优先于散牌")


static func _rotation(t) -> void:
	var room := _room(t)
	room.currentCombo = null
	room.currentCards = []
	room.lastPlaySeat = null
	room.hands[0] = t.cards([[3, 3], [7, 1]])
	var first = HintPlanner.hint_for(room, 0, 0)
	var second = HintPlanner.hint_for(room, 0, 1)
	t.ok(first is Dictionary and second is Dictionary, "领出返回多个提示候选")
	if first is Dictionary and second is Dictionary:
		t.ok(int(first.get("hintCount", 0)) > 1, "提示包含候选总数")
		t.eq(int(second.get("hintIndex", -1)), 1, "连续提示切换到第二个候选")
		t.ok(_signature(first) != _signature(second), "连续提示返回不同牌组")
		t.eq(int(HintPlanner.hint_for(room, 0, 99).get("hintIndex", -1)), 99 % int(first["hintCount"]),
			"越界提示序号安全循环")


static func _pass_hint(t) -> void:
	var room := _room(t)
	room.hands[0] = t.cards([[3, 1], [4, 1]])
	room.currentCombo = Combo.create_combo({
		"type": "pair", "mainRank": 15, "cardCount": 2,
	})
	var hint = HintPlanner.hint_for(room, 0, 0)
	t.ok(hint is Dictionary, "要不起时仍返回提示对象")
	if hint is Dictionary:
		t.eq(hint.get("action", ""), "pass", "没有合法压制牌时提示不要")
		t.eq(hint.get("label", ""), "要不起", "要不起文案稳定")
		t.eq(hint.get("hintCount", -1), 0, "要不起没有候选总数")


static func _group_index(t) -> void:
	t.eq(HintPlanner.group_index("group-3"), 3, "地主牌组序号解析稳定")
	t.eq(HintPlanner.group_index("invalid"), 0, "非法地主牌组序号回退为 0")


static func _signature(hint: Dictionary) -> String:
	var ids: Array = []
	for card in hint.get("cards", []):
		ids.append(str(card.get("id", "")))
	ids.sort()
	return ",".join(ids)
