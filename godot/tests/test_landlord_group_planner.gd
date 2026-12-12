extends RefCounted
## 地主选组规划器：纯输入/输出，不依赖 Room 实例。

const Cards = preload("res://scripts/core/cards.gd")
const Evaluate = preload("res://scripts/ai/evaluate.gd")
const Planner = preload("res://scripts/game/landlord_group_planner.gd")


static func title() -> String:
	return "地主选组规划器"


static func run(t) -> bool:
	_gap_priority(t)
	_first_player_advantage(t)
	_multi_group_assignment(t)
	_two_group_plan(t)
	return true


static func _gap_priority(t) -> void:
	var info := Planner.landlord_gap_info([0, 4], 6)
	t.eq(info["gaps"], [
		{ "seat": 0, "farmersPassed": 3 },
		{ "seat": 4, "farmersPassed": 1 },
	], "地主间隔稳定")
	t.eq(info["candidates"], [0], "最大间隔地主获得唯一先手候选")
	t.eq(Planner.choose_by_first_player_priority(info, 0, 4), 0, "先手优先级选择最大间隔")
	t.eq(Planner.choose_by_first_player_priority(info, 4, 0), 0, "先手优先级与参数顺序无关")
	var tied := Planner.landlord_gap_info([0, 2, 4], 6)
	t.eq(tied["candidates"], [0, 2, 4], "等间隔时全部并列")
	t.eq(Planner.choose_by_first_player_priority(tied, 4, 2), 2, "等间隔时较小座位优先")


static func _first_player_advantage(t) -> void:
	var hands: Array = [
		_deck_ranks([3, 4, 5, 6, 7]),
		_deck_ranks([15, 15, 16, 17, 3]),
		_deck_ranks([9, 9, 9, 10, 10]),
	]
	var ranked := Planner.rank_first_player_advantages([0, 1], hands, Evaluate.hand_features)
	t.eq(ranked.size(), 2, "两名地主都有优势评分")
	t.eq(ranked[0]["seat"], 1, "王炸和高牌优先于普通顺子")
	t.ok(int(ranked[0]["bombs"]) > 0, "先手优势识别炸弹")
	t.eq(Planner.landlord_first_player_advantage(Evaluate.hand_features, hands[2], 2)["seat"], 2, "单名地主优势保留座位")


static func _multi_group_assignment(t) -> void:
	# 4 名地主各 1 个名额，4 组牌；每名 AI 都能拿到自己明显更适合的组。
	var hands: Array = [
		_deck_ranks([3, 3, 3, 4, 4, 4]),
		_deck_ranks([15, 15, 15, 16, 16, 16]),
		_deck_ranks([9, 9, 9, 10, 10, 10]),
		_deck_ranks([6, 6, 6, 7, 7, 7]),
	]
	var groups: Array = [
		_group("group-1", [3, 4]),
		_group("group-2", [15, 16]),
		_group("group-3", [9, 10]),
		_group("group-4", [6, 7]),
	]
	var context := _context(hands, groups, [0, 1, 2, 3], [1, 1, 1, 1])
	var result := Planner.build_plan(context)
	t.ok(result["plan"] is Dictionary, "多地主生成完整分配")
	t.eq(result["plan"].size(), 4, "每组地主牌都有归属")
	t.eq(result["plan"]["group-1"], 0, "座位 0 分配到主点数 3")
	t.eq(result["plan"]["group-2"], 1, "座位 1 分配到主点数 2")
	t.eq(result["plan"]["group-3"], 2, "座位 2 分配到主点数 9")
	t.eq(result["plan"]["group-4"], 3, "座位 3 分配到主点数 6")
	t.eq(result["preferences"].size(), 4, "每名地主都有偏好记录")
	t.eq(result["reason"], "多地主按各自手牌偏好全局分配", "多地主分配原因稳定")
	var formatted := Planner.format_preference_history(result["preferences"], result["assignment"], result["reason"])
	t.ok(str(formatted["text"]).begins_with("AI地主偏好："), "历史文案保持 AI 地主偏好格式")
	t.eq(formatted["event"]["type"], "aiPreference", "历史事件类型稳定")


static func _two_group_plan(t) -> void:
	var hands: Array = [
		_deck_ranks([3, 4, 5, 6, 7]),
		_deck_ranks([15, 15, 16, 17, 3]),
	]
	var groups: Array = [
		_group("group-1", [3, 4]),
		_group("group-2", [15, 16]),
	]
	var context := _context(hands, groups, [0, 1], [1, 1])
	context["gapInfo"] = Planner.landlord_gap_info([0, 1], 6)
	var result := Planner.build_plan(context)
	t.ok(result["plan"] is Dictionary, "两组地主生成完整分配")
	t.eq(result["plan"].size(), 2, "两组地主牌都有归属")
	t.eq(result["assignment"].size(), 2, "输出两份分配记录")
	t.ok(result["preferences"][0].has("moves"), "两组偏好保留评估手数")
	var disabled := context.duplicate(true)
	disabled["allLandlordsAreBots"] = false
	t.eq(Planner.build_plan(disabled)["plan"], null, "非全 AI 地主不生成规划")
	var hidden := context.duplicate(true)
	hidden["cardsVisible"] = false
	t.eq(Planner.build_plan(hidden)["plan"], null, "地主牌隐藏时不生成规划")


static func _context(hands: Array, groups: Array, landlord_seats: Array, entitlements: Array) -> Dictionary:
	var names: Array = []
	for index in hands.size():
		names.append("P%d" % index)
	return {
		"landlordSeats": landlord_seats,
		"landlordGroups": groups,
		"landlordEntitlements": entitlements,
		"hands": hands,
		"cardsVisible": true,
		"allLandlordsAreBots": true,
		"handFeatures": Evaluate.hand_features,
		"seatNames": names,
		"gapInfo": {},
	}


static func _deck_ranks(ranks: Array) -> Array:
	var result: Array = []
	for index in ranks.size():
		result.append(Cards.Card.new("t-%d-%d" % [index, ranks[index]], int(ranks[index]), "S", str(ranks[index]), str(ranks[index])))
	return result


static func _group(group_id: String, ranks: Array) -> Dictionary:
	return {
		"id": group_id,
		"cards": _deck_ranks(ranks),
		"claimedBy": null,
	}
