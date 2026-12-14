extends RefCounted
## 合法出牌生成：对应网页版 ai/movegen.js。

const Combo = preload("res://scripts/core/combo.gd")
const Util = preload("res://scripts/core/util.gd")

const NON_JOKER_RANKS: Array = [3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]
const ALL_RANKS: Array = [3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17]


static func group_by_rank(cards: Array) -> Dictionary:
	var groups: Dictionary = {}
	for card in cards:
		if not groups.has(card.rank):
			groups[card.rank] = []
		groups[card.rank].append(card)
	for list in groups.values():
		Util.stable_sort(list, func(a, b) -> int:
			var left := str(a.id)
			var right := str(b.id)
			if left == right:
				return 0
			return -1 if left < right else 1)
	return groups


static func pick_singles(available: Array, count: int):
	if available.size() < count:
		return null
	var groups := group_by_rank(available)
	var candidates: Array = []
	for rank in groups.keys():
		var cards: Array = groups[rank]
		var penalty := 80 if cards.size() >= 4 else (40 if cards.size() == 3 else (15 if cards.size() == 2 else 0))
		var joker_penalty := 30 if int(rank) >= 16 else 0
		for index in cards.size():
			candidates.append({
				"card": cards[index],
				"score": float(rank) + penalty + joker_penalty + index * 0.01,
			})
	Util.stable_sort(candidates, func(a: Dictionary, b: Dictionary) -> int:
		return int(signf(float(a["score"]) - float(b["score"]))))
	var result: Array = []
	for index in mini(count, candidates.size()):
		result.append(candidates[index]["card"])
	return result


static func pick_pairs(available: Array, count: int):
	var groups := group_by_rank(available)
	var candidates: Array = []
	for rank in groups.keys():
		var cards: Array = groups[rank]
		if int(rank) >= 16 or cards.size() < 2:
			continue
		var penalty := 60 if cards.size() >= 4 else (25 if cards.size() == 3 else 0)
		var max_pairs := cards.size() / 2
		for index in max_pairs:
			candidates.append({
				"cards": cards.slice(index * 2, index * 2 + 2),
				"score": float(rank) + penalty + index * 0.1,
			})
	Util.stable_sort(candidates, func(a: Dictionary, b: Dictionary) -> int:
		return int(signf(float(a["score"]) - float(b["score"]))))
	if candidates.size() < count:
		return null
	var result: Array = []
	for index in count:
		result.append_array(candidates[index]["cards"])
	return result


static func _cards_excluding_rank(cards: Array, rank: int) -> Array:
	var result: Array = []
	for card in cards:
		if int(card.rank) != rank:
			result.append(card)
	return result


static func _single_rank_attachments(available: Array, main_rank: int) -> Array:
	var groups := group_by_rank(available)
	var ranks: Array = groups.keys()
	ranks.sort()
	var result: Array = []
	for rank in ranks:
		if int(rank) == main_rank:
			continue
		result.append([groups[rank][0]])
	return result


static func _pair_rank_attachments(available: Array, main_rank: int) -> Array:
	var groups := group_by_rank(available)
	var ranks: Array = groups.keys()
	ranks.sort()
	var result: Array = []
	for rank in ranks:
		if int(rank) == main_rank or int(rank) >= 16:
			continue
		var cards: Array = groups[rank]
		if cards.size() >= 2:
			result.append(cards.slice(0, 2))
	return result


static func generate_moves(hand: Array) -> Array:
	var moves: Array = []
	var seen: Dictionary = {}
	var groups := group_by_rank(hand)
	var ranks: Array = groups.keys()
	ranks.sort()

	var add := func(cards: Array, fields: Dictionary) -> void:
		if cards.is_empty():
			return
		var ids: Array = []
		for card in cards:
			ids.append(str(card.id))
		ids.sort()
		var signature := "%s|%s|%s|%s|%s|%s|%s|%s" % [
			str(fields.get("type", "")),
			str(fields.get("bombKind", "")),
			str(fields.get("n", "")),
			str(fields.get("attachType", "")),
			str(fields.get("a", "")),
			str(fields.get("mainRank", "")),
			str(fields.get("cardCount", "")),
			",".join(ids),
		]
		if seen.has(signature):
			return
		seen[signature] = true
		moves.append({ "cards": cards, "combo": Combo.create_combo(fields) })

	# 单张
	for rank in ranks:
		add.call([groups[rank][0]], { "type": "single", "mainRank": rank, "cardCount": 1 })

	# 对子（王牌归王炸，不作为对子）
	for rank in ranks:
		if int(rank) >= 16:
			continue
		if groups[rank].size() >= 2:
			add.call(groups[rank].slice(0, 2), { "type": "pair", "mainRank": rank, "cardCount": 2 })

	# 星炸：4~n 张同点；多张同点也算能出低星炸
	for rank in ranks:
		if int(rank) >= 16:
			continue
		var count: int = groups[rank].size()
		for n in range(4, count + 1):
			add.call(groups[rank].slice(0, n), {
				"type": "bomb",
				"bombKind": "star",
				"n": n,
				"mainRank": rank,
				"cardCount": n,
			})

	# 王炸：所有可行的大王/小王组合
	var big_jokers: Array = groups.get(17, [])
	var small_jokers: Array = groups.get(16, [])
	for big in range(0, big_jokers.size() + 1):
		for small in range(0, small_jokers.size() + 1):
			var total := big + small
			if total < 2:
				continue
			var cards: Array = big_jokers.slice(0, big)
			cards.append_array(small_jokers.slice(0, small))
			add.call(cards, {
				"type": "bomb",
				"bombKind": "king",
				"m": total,
				"bigCount": big,
				"smallCount": small,
				"mainRank": 17,
				"cardCount": total,
			})

	# 顺子
	for start in range(3, 15):
		var end := start
		while end <= 14 and groups.has(end):
			end += 1
		var max_length := end - start
		for length in range(5, max_length + 1):
			var cards: Array = []
			for rank in range(start, start + length):
				cards.append(groups[rank][0])
			add.call(cards, { "type": "straight", "mainRank": start, "cardCount": length })

	# 连对
	for start in range(3, 15):
		var end := start
		while end <= 14 and groups.get(end, []).size() >= 2:
			end += 1
		var max_length := end - start
		for length in range(3, max_length + 1):
			var cards: Array = []
			for rank in range(start, start + length):
				cards.append_array(groups[rank].slice(0, 2))
			add.call(cards, {
				"type": "pairStraight",
				"mainRank": start,
				"cardCount": length * 2,
				"groupCount": length,
			})

	# N 带 M：三张 m=1；四张及以上星炸带牌固定 m=2 组。
	# 纯四张及以上同点牌不生成 attachment，只由上方星炸逻辑处理。
	for main_rank in ranks:
		if int(main_rank) >= 16:
			continue
		var main_cards: Array = groups[main_rank]
		for n in range(3, main_cards.size() + 1):
			var main: Array = main_cards.slice(0, n)
			var main_ids: Dictionary = {}
			for card in main:
				main_ids[card.id] = true
			var available: Array = []
			for card in hand:
				if not main_ids.has(card.id):
					available.append(card)

			if n == 3:
				# 四张及以上同点牌不能拆成“三张”，否则会绕过炸弹规则。
				if main_cards.size() == 3:
					add.call(main, {
						"type": "attachment",
						"n": n,
						"m": 1,
						"attachType": "none",
						"mainRank": main_rank,
						"cardCount": n,
					})
				# 三带牌必须至少有一张异点牌；按带牌点数逐一生成，
				# 便于提示按带牌点数从小到大轮换。
				for attachment in _single_rank_attachments(available, int(main_rank)):
					var single_cards: Array = main.duplicate()
					single_cards.append_array(attachment)
					add.call(single_cards, {
						"type": "attachment",
						"n": n,
						"m": 1,
						"attachType": "single",
						"mainRank": main_rank,
						"cardCount": n + 1,
					})
				for attachment in _pair_rank_attachments(available, int(main_rank)):
					var pair_cards: Array = main.duplicate()
					pair_cards.append_array(attachment)
					add.call(pair_cards, {
						"type": "attachment",
						"n": n,
						"m": 1,
						"attachType": "pair",
						"mainRank": main_rank,
						"cardCount": n + 2,
					})
				continue

			var m := 2
			var other_available := _cards_excluding_rank(available, int(main_rank))
			var same_rank_available: Array = []
			for card in available:
				if int(card.rank) == int(main_rank):
					same_rank_available.append(card)

			# 四张及以上星炸带二单：可从纯异点牌中选择；
			# 若有同点余牌，也允许“同点余牌 + 最小异点牌”的合法混合带牌。
			var single_attachments = pick_singles(other_available, m)
			if single_attachments != null:
				var cards: Array = main.duplicate()
				cards.append_array(single_attachments)
				add.call(cards, {
					"type": "attachment",
					"n": n,
					"m": m,
					"attachType": "single",
					"mainRank": main_rank,
					"cardCount": n + m,
				})
			if not same_rank_available.is_empty():
				var other_single = pick_singles(other_available, 1)
				if other_single != null:
					var mixed_single: Array = main.duplicate()
					mixed_single.append(same_rank_available[0])
					mixed_single.append_array(other_single)
					add.call(mixed_single, {
						"type": "attachment",
						"n": n,
						"m": m,
						"attachType": "single",
						"mainRank": main_rank,
						"cardCount": n + m,
					})

			# 四张及以上星炸带二对：带牌至少包含一个异点对子。
			var pair_attachments = pick_pairs(other_available, m)
			if pair_attachments != null:
				var cards: Array = main.duplicate()
				cards.append_array(pair_attachments)
				add.call(cards, {
					"type": "attachment",
					"n": n,
					"m": m,
					"attachType": "pair",
					"mainRank": main_rank,
					"cardCount": n + m * 2,
				})
			if same_rank_available.size() >= 2:
				var other_pair = pick_pairs(other_available, 1)
				if other_pair != null:
					var mixed_pair: Array = main.duplicate()
					mixed_pair.append_array(same_rank_available.slice(0, 2))
					mixed_pair.append_array(other_pair)
					add.call(mixed_pair, {
						"type": "attachment",
						"n": n,
						"m": m,
						"attachType": "pair",
						"mainRank": main_rank,
						"cardCount": n + m * 2,
					})

	# 飞机：a 组连续三张；带牌必须全带单/全带对/全不带
	for start in range(3, 15):
		var end := start
		while end <= 14 and groups.get(end, []).size() >= 3:
			end += 1
		var run: Array = []
		for rank in range(start, end):
			run.append(rank)
		for a in range(2, run.size() + 1):
			for offset in range(0, run.size() - a + 1):
				var sequence: Array = run.slice(offset, offset + a)
				var main: Array = []
				for rank in sequence:
					main.append_array(groups[rank].slice(0, 3))
				var main_ids: Dictionary = {}
				for card in main:
					main_ids[card.id] = true
				var available: Array = []
				for card in hand:
					if not main_ids.has(card.id):
						available.append(card)
				var b: int = sequence[sequence.size() - 1]

				add.call(main, {
					"type": "plane",
					"a": a,
					"b": b,
					"mainRank": b,
					"attachType": "none",
					"cardCount": a * 3,
				})

				var single_attachments = pick_singles(available, a)
				if single_attachments != null:
					var cards: Array = main.duplicate()
					cards.append_array(single_attachments)
					add.call(cards, {
						"type": "plane",
						"a": a,
						"b": b,
						"mainRank": b,
						"attachType": "single",
						"cardCount": a * 3 + a,
					})

				var pair_attachments = pick_pairs(available, a)
				if pair_attachments != null:
					var cards: Array = main.duplicate()
					cards.append_array(pair_attachments)
					add.call(cards, {
						"type": "plane",
						"a": a,
						"b": b,
						"mainRank": b,
						"attachType": "pair",
						"cardCount": a * 3 + a * 2,
					})

	return moves
