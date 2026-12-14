extends RefCounted
## 合法出牌生成：对应网页版 test/ai.test.js 的“合法出牌生成”部分。

const Cards = preload("res://scripts/core/cards.gd")
const Combo = preload("res://scripts/core/combo.gd")
const Movegen = preload("res://scripts/ai/movegen.gd")
const Evaluate = preload("res://scripts/ai/evaluate.gd")


static func title() -> String:
	return "合法出牌生成"


static func pick(deck: Array, rank: int, count: int) -> Array:
	var result: Array = []
	for card in deck:
		if card.rank == rank and result.size() < count:
			result.append(card)
	return result


static func run(t) -> bool:
	var deck := Cards.create_deck(3)
	var sample: Array = []
	sample.append_array(pick(deck, 3, 4))
	sample.append_array(pick(deck, 4, 3))
	sample.append_array(pick(deck, 5, 3))
	sample.append_array(pick(deck, 6, 3))
	sample.append_array(pick(deck, 7, 2))
	sample.append_array(pick(deck, 8, 1))
	sample.append_array(pick(deck, 15, 3))
	sample.append_array(pick(deck, 16, 2))
	sample.append_array(pick(deck, 17, 2))
	t.eq(sample.size(), 23, "样本手牌 23 张")

	var moves := Movegen.generate_moves(sample)
	t.ok(moves.size() > 20, "生成 %d 种出牌" % moves.size())

	var labels: Dictionary = {}
	for move in moves:
		labels[str(move["combo"]["label"])] = true
	for required in ["单张", "对子", "顺子", "连对", "三带一", "三带二", "四带二单", "四带二对", "飞机", "飞机带单", "飞机带对", "4星炸", "2王炸"]:
		t.ok(labels.has(required), "覆盖牌型 %s" % required)
	var no_attachment_zero := true
	var no_four_with_one := true
	for move in moves:
		var combo: Dictionary = move["combo"]
		if combo.get("type") == "attachment" and int(combo.get("n")) >= 4 \
			and str(combo.get("attachType")) == "none":
			no_attachment_zero = false
		if combo.get("type") == "attachment" and int(combo.get("n")) == 4 \
			and int(combo.get("cardCount")) == 5:
			no_four_with_one = false
	t.ok(no_attachment_zero, "不生成四张及以上的带零牌型")
	t.ok(no_four_with_one, "不生成四带一牌型")

	var hand_ids: Dictionary = {}
	for card in sample:
		hand_ids[card.id] = true
	var all_valid := true
	var all_unique := true
	var all_from_hand := true
	for move in moves:
		var ids: Dictionary = {}
		for card in move["cards"]:
			ids[card.id] = true
			if not hand_ids.has(card.id):
				all_from_hand = false
		if ids.size() != move["cards"].size():
			all_unique = false
		var combos := Combo.list_combos(move["cards"])
		var matched := false
		for combo in combos:
			if str(combo["key"]) == str(move["combo"]["key"]):
				matched = true
				break
		if not matched:
			all_valid = false
	t.ok(all_unique, "出牌不重复")
	t.ok(all_from_hand, "出牌必须来自手牌")
	t.ok(all_valid, "生成的牌型必须能被牌型引擎识别")

	print("=== 同点牌与混合带牌 ===")
	var four_same := Movegen.generate_moves(pick(deck, 3, 4))
	t.eq(four_same.size(), 3, "4张同点只生成单张、对子和星炸，不能拆成三张或带牌")
	for move in four_same:
		t.ok(str(move["combo"].get("type", "")) != "attachment" or str(move["combo"].get("attachType", "")) == "none",
			"4张同点不生成同点带牌")

	var mixed_hand: Array = pick(deck, 3, 5)
	mixed_hand.append_array(pick(deck, 6, 1))
	var mixed_moves := Movegen.generate_moves(mixed_hand)
	var found_mixed_four_single := false
	for move in mixed_moves:
		var combo: Dictionary = move["combo"]
		if combo.get("type") == "attachment" and int(combo.get("n")) == 4 \
			and str(combo.get("attachType")) == "single":
			found_mixed_four_single = true
			break
	t.ok(found_mixed_four_single, "33333+6 能生成四带二单")

	var mixed_pair_hand: Array = pick(deck, 3, 6)
	mixed_pair_hand.append_array(pick(deck, 6, 2))
	var found_mixed_four_pair := false
	for move in Movegen.generate_moves(mixed_pair_hand):
		var combo: Dictionary = move["combo"]
		if combo.get("type") == "attachment" and int(combo.get("n")) == 4 \
			and str(combo.get("attachType")) == "pair":
			found_mixed_four_pair = true
			break
	t.ok(found_mixed_four_pair, "333333+66 能生成四带二对")

	print("=== 手牌特征 ===")
	var features := Evaluate.hand_features(sample)
	t.eq(int(features["total"]), 23, "总牌数")
	t.eq(int(features["bombs"]), 2, "1 个星炸 + 1 个王炸")
	t.eq(int(features["jokers"]), 4, "4 张王")
	t.eq(int(features["twos"]), 3, "3 张 2")
	t.eq(int(features["highCards"]), 7, "2 + 王 共 7 张高牌")
	t.ok(int(features["moves"]) > 0, "手数大于 0")
	t.eq(Evaluate.count_cards(Evaluate.counts_from_cards(sample)), 23, "计数与牌数一致")

	# 空手牌与单张
	t.eq(Movegen.generate_moves([]).size(), 0, "空手牌没有出牌")
	t.eq(Movegen.generate_moves([sample[0]]).size(), 1, "单张只有一种出牌")
	return true
