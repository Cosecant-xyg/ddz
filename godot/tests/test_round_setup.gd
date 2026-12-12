extends RefCounted
## 发牌与初始牌局构造器：固定随机种子的纯单元测试。

const Cards = preload("res://scripts/core/cards.gd")
const Modes = preload("res://scripts/core/modes.gd")
const RoundSetup = preload("res://scripts/game/round_setup.gd")


static func title() -> String:
	return "初始牌局构造器"


static func run(t) -> bool:
	_classic_round(t)
	_marker_assignment_round(t)
	_marker_selection_round(t)
	return true


static func _classic_round(t) -> void:
	Cards.seed_rng(1)
	var mode := Modes.get_mode_config("classic3")
	var setup := RoundSetup.create_round(mode, int(mode["playerCount"]))
	t.eq(setup["markerFlow"], false, "经典模式不使用地主标记流程")
	t.eq(setup["phaseHint"], "bidding", "经典模式从叫分开始")
	t.eq(int(setup["bidTurnSeat"]), 0, "classic3 seed=1 叫分座位稳定")
	t.eq(int(setup["turnSeat"]), 0, "经典模式叫分座位同步为首个行动座位")
	t.eq(_card_ids(setup["bottomCards"]), [
		"0-5-H-10",
		"0-11-C-35",
		"0-11-H-34",
	], "classic3 seed=1 底牌稳定")
	t.eq(setup["markerCounts"], [0, 0, 0], "经典模式没有标记牌")
	t.eq(setup["landlordEntitlements"], [0, 0, 0], "经典模式在叫分前没有地主名额")
	t.eq(setup["landlordSeats"], [], "经典模式在叫分前没有地主")
	_assert_deal(t, setup, 3, 17, 1, 3)
	for hand in setup["hands"]:
		t.ok(_is_sorted_ascending(hand), "经典模式手牌按点数升序")

	Cards.seed_rng(2)
	var repeated := RoundSetup.create_round(mode, int(mode["playerCount"]))
	t.eq(_card_ids(repeated["bottomCards"]), [
		"0-12-C-39",
		"0-3-D-4",
		"0-14-C-47",
	], "同一种子产生相同底牌")
	t.eq(int(repeated["bidTurnSeat"]), 0, "同一种子的叫分座位稳定")


static func _marker_assignment_round(t) -> void:
	Cards.seed_rng(2)
	var mode := Modes.get_mode_config("six3")
	var setup := RoundSetup.create_round(mode, int(mode["playerCount"]))
	t.eq(setup["markerFlow"], true, "six3 使用地主标记流程")
	t.eq(setup["phaseHint"], "landlordAssignment", "six3 seed=2 进入指定地主阶段")
	t.eq(setup["markerCounts"], [0, 0, 0, 0, 0, 2], "six3 seed=2 标记分布稳定")
	t.eq(setup["landlordSeats"], [5], "six3 seed=2 首名地主稳定")
	t.eq(setup["landlordEntitlements"], [0, 0, 0, 0, 0, 2], "地主名额与标记数一致")
	t.eq(int(setup["pendingAssignmentSeat"]), 5, "six3 seed=2 指定者为座位 5")
	t.eq(setup["bidTurnSeat"], null, "标记流程不进入叫分")
	t.eq(setup["turnSeat"], null, "标记流程开局没有行动座位")
	t.eq(setup["landlordGroups"].size(), 2, "six3 地主牌分为两组")
	for group in setup["landlordGroups"]:
		t.eq(group["cards"].size(), 3, "six3 每组地主牌 3 张")
		t.ok(_is_sorted_descending(group["cards"]), "地主牌组按点数降序")
	_assert_deal(t, setup, 6, 26, 2, 3)
	_assert_marker_cards(t, setup, 2)


static func _marker_selection_round(t) -> void:
	Cards.seed_rng(3)
	var mode := Modes.get_mode_config("six3")
	var setup := RoundSetup.create_round(mode, int(mode["playerCount"]))
	t.eq(setup["phaseHint"], "landlordCardSelection", "six3 seed=3 直接进入地主选组阶段")
	t.eq(setup["markerCounts"], [1, 0, 0, 1, 0, 0], "six3 seed=3 标记分布稳定")
	t.eq(setup["landlordSeats"], [0, 3], "six3 seed=3 地主座位稳定")
	t.eq(setup["pendingAssignmentSeat"], null, "双地主不需要指定地主")
	t.eq(_card_ids(setup["bottomCards"]), [
		"1-14-D-102",
		"2-10-D-140",
		"0-8-D-24",
		"2-15-H-158",
		"2-9-H-134",
		"2-6-C-123",
	], "six3 seed=3 地主牌稳定")
	_assert_deal(t, setup, 6, 26, 2, 3)
	_assert_marker_cards(t, setup, 2)


static func _assert_deal(t, setup: Dictionary, seat_count: int, hand_size: int,
		group_count: int, group_size: int) -> void:
	t.eq(setup["hands"].size(), seat_count, "每位玩家一份手牌")
	var all_cards: Array = []
	for hand in setup["hands"]:
		t.eq(hand.size(), hand_size, "每位玩家手牌数稳定")
		all_cards.append_array(hand)
	t.eq(setup["bottomCards"].size(), group_count * group_size, "地主牌池总数稳定")
	t.eq(setup["landlordGroups"].size(), group_count, "地主牌组数稳定")
	all_cards.append_array(setup["bottomCards"])
	t.eq(all_cards.size(), seat_count * hand_size + group_count * group_size, "发牌覆盖整副牌")
	var ids: Dictionary = {}
	for card in all_cards:
		ids[card.id] = true
	t.eq(ids.size(), all_cards.size(), "发牌没有重复牌")


static func _assert_marker_cards(t, setup: Dictionary, expected_count: int) -> void:
	var marker_ids: Array = []
	var bottom_ids := {}
	for card in setup["bottomCards"]:
		bottom_ids[card.id] = true
	for hand in setup["hands"]:
		for card in hand:
			if card.isLandlordMarker:
				marker_ids.append(card.id)
				t.ok(not bottom_ids.has(card.id), "标记牌只出现在玩家手牌中")
	t.eq(marker_ids.size(), expected_count, "标记牌总数稳定")


static func _is_sorted_ascending(cards: Array) -> bool:
	for index in range(1, cards.size()):
		if int(cards[index - 1].rank) > int(cards[index].rank):
			return false
	return true


static func _is_sorted_descending(cards: Array) -> bool:
	for index in range(1, cards.size()):
		if int(cards[index - 1].rank) < int(cards[index].rank):
			return false
	return true


static func _card_ids(cards: Array) -> Array:
	var result: Array = []
	for card in cards:
		result.append(card.id)
	return result
