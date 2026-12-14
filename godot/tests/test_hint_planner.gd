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
		t.eq(hint.get("cards", []).size(), 4, "领出三张时优先带一张异点牌")
		t.eq(str(hint.get("combo", {}).get("attachType", "")), "single", "只有单张附件时提示三带一")
		if hint.get("cards", []).size() == 4:
			t.ok(_card_ranks(hint).has(3) and _card_ranks(hint).has(7), "首选为 333+7")

	# 最小附件点数是 4 的对子时，三带对优先于更大的单张 7。
	room.hands[0] = t.cards([[3, 3], [4, 2], [7, 1]])
	hint = HintPlanner.hint_for(room, 0, 0)
	t.ok(hint is Dictionary, "三带对场景返回提示")
	if hint is Dictionary:
		t.eq(hint.get("cards", []).size(), 5, "最小附件为对子时优先三带对")
		t.eq(str(hint.get("combo", {}).get("attachType", "")), "pair", "对子附件类型正确")

	# 单张附件 4 小于对子附件 6 时，应先提示三带一。
	room.hands[0] = t.cards([[3, 3], [4, 1], [6, 2]])
	hint = HintPlanner.hint_for(room, 0, 0)
	t.ok(hint is Dictionary, "单张/对子混合场景返回提示")
	if hint is Dictionary:
		t.eq(hint.get("cards", []).size(), 4, "最小附件为单张时优先三带一")
		t.eq(_card_ranks(hint).count(3), 3, "三带一保留三张主牌")
		t.ok(_card_ranks(hint).has(4), "三带一使用最小单张附件 4")

	# 同一最小点数既有单张又有对子时，对子优先。
	room.hands[0] = t.cards([[3, 3], [4, 2], [9, 1]])
	hint = HintPlanner.hint_for(room, 0, 0)
	if hint is Dictionary:
		t.eq(str(hint.get("combo", {}).get("attachType", "")), "pair", "同最小附件点数时对子优先")

	# 不能因为“拆对子有惩罚”而跳过点数为 4 的单张，改去带更大的 7。
	room.hands[0] = t.cards([[3, 3], [4, 1], [6, 2], [7, 1]])
	hint = HintPlanner.hint_for(room, 0, 0)
	if hint is Dictionary:
		t.eq(str(hint.get("combo", {}).get("attachType", "")), "single", "三带一优先使用最小单张")
		t.ok(_card_ranks(hint).has(4), "最小附件 4 不会被拆牌惩罚跳过")
		t.ok(not _card_ranks(hint).has(7), "不会越过 4 去带更大的 7")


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


static func _card_ranks(hint: Dictionary) -> Array:
	var ranks: Array = []
	for card in hint.get("cards", []):
		ranks.append(int(card.get("rank", 0)))
	return ranks


static func _signature(hint: Dictionary) -> String:
	var ids: Array = []
	for card in hint.get("cards", []):
		ids.append(str(card.get("id", "")))
	ids.sort()
	return ",".join(ids)
