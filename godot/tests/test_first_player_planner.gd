extends RefCounted
## 先手规划器：纯决策与兼容代理测试。

const Cards = preload("res://scripts/core/cards.gd")
const Evaluate = preload("res://scripts/ai/evaluate.gd")
const FirstPlayerPlanner = preload("res://scripts/game/first_player_planner.gd")
const LandlordPlanner = preload("res://scripts/game/landlord_group_planner.gd")


static func title() -> String:
	return "先手规划器"


static func run(t) -> bool:
	_single_candidate(t)
	_manual_selection(t)
	_ai_advantage(t)
	_ai_advantage_uses_candidates(t)
	_legacy_proxies(t)
	return true


static func _single_candidate(t) -> void:
	var result := FirstPlayerPlanner.decide({
		"landlordSeats": [0, 4],
		"seatCount": 6,
	})
	t.eq(result["decision"], "startPlaying", "唯一先手候选直接开局")
	t.eq(result["source"], "singleCandidate", "唯一候选来源稳定")
	t.eq(result["firstSeat"], 0, "最大地主间隔者先出")
	t.eq(result["candidates"], [0], "候选列表稳定")


static func _manual_selection(t) -> void:
	var result := FirstPlayerPlanner.decide({
		"landlordSeats": [0, 2, 4],
		"seatCount": 6,
		"allLandlordsAreBots": false,
		"handFeatures": Evaluate.hand_features,
	})
	t.eq(result["decision"], "manualSelection", "并列候选需要玩家选择")
	t.eq(result["source"], "candidatesTied", "手动选择来源稳定")
	t.eq(result["firstSeat"], null, "手动选择阶段没有唯一先手")
	t.eq(result["candidates"], [0, 2, 4], "并列候选全部保留")
	t.eq(result["advantages"], [], "不进行 AI 优势比较")


static func _ai_advantage(t) -> void:
	var result := FirstPlayerPlanner.decide({
		"landlordSeats": [0, 3],
		"seatCount": 6,
		"hands": [
			_deck_ranks([3, 4, 5, 6, 7]),
			[],
			[],
			_deck_ranks([15, 15, 16, 17, 3]),
			[],
			[],
		],
		"allLandlordsAreBots": true,
		"handFeatures": Evaluate.hand_features,
	})
	t.eq(result["decision"], "startPlaying", "全 AI 地主并列时自动比较先手优势")
	t.eq(result["source"], "aiAdvantage", "AI 优势分支来源稳定")
	t.eq(result["firstSeat"], 3, "王炸和高牌地主优先")
	t.eq(result["advantages"].size(), 2, "所有候选地主都有优势评分")
	t.eq(result["advantages"][0]["seat"], 3, "优势列表按评分降序")


static func _ai_advantage_uses_candidates(t) -> void:
	# 十人桌四名地主中只有 [0, 4] 并列候选；座位 9 的牌最强但不是候选。
	var result := FirstPlayerPlanner.decide({
		"landlordSeats": [0, 4, 8, 9],
		"seatCount": 10,
		"hands": [
			_deck_ranks([3, 3, 4, 4, 5, 5]),
			[],
			[],
			[],
			_deck_ranks([9, 9, 9, 9, 16, 17]),
			[],
			[],
			[],
			[],
			_deck_ranks([15, 15, 15, 15, 16, 17]),
		],
		"allLandlordsAreBots": true,
		"handFeatures": Evaluate.hand_features,
	})
	t.eq(result["candidates"], [0, 4], "回归场景候选稳定")
	t.eq(result["decision"], "startPlaying", "部分候选时 AI 可自动决定先手")
	t.eq(result["firstSeat"], 4, "AI 先手必须来自候选席位")
	t.eq(result["advantages"].size(), 2, "只给候选地主计算优势")


static func _legacy_proxies(t) -> void:
	var gap := LandlordPlanner.landlord_gap_info([0, 4], 6)
	t.eq(gap["candidates"], [0], "旧地主间隔接口继续可用")
	t.eq(LandlordPlanner.choose_by_first_player_priority(gap, 4, 0), 0, "旧优先级接口继续可用")
	var hands: Array = [_deck_ranks([3, 4, 5]), _deck_ranks([15, 16, 17])]
	var ranked := LandlordPlanner.rank_first_player_advantages([0, 1], hands, Evaluate.hand_features)
	t.eq(ranked.size(), 2, "旧优势排序接口继续可用")
	t.eq(LandlordPlanner.landlord_first_player_advantage(Evaluate.hand_features, hands[1], 1)["seat"], 1, "旧单地主优势接口继续可用")


static func _deck_ranks(ranks: Array) -> Array:
	var result: Array = []
	for index in ranks.size():
		result.append(Cards.Card.new("t-%d-%d" % [index, ranks[index]], int(ranks[index]), "S", str(ranks[index]), str(ranks[index])))
	return result