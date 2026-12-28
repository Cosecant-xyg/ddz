extends "res://scripts/ai/fourth_policy.gd"
## 六人领出对照。所有候选共用按公开牌面采样的敌方手牌。
const Moves = preload("res://scripts/ai/movegen.gd")
const LEADS := ["attachment", "plane", "straight", "pairStraight"]
var variant := "control"


func choose_action(obs: Dictionary, rng: Callable = Callable()) -> Dictionary:
	var action := choose_before_wings(obs, rng)
	if variant == "intercept":
		return action
	if variant == "wings":
		return review_wings(obs, action)
	if obs.modeId != "six3" or obs.currentCombo or action.action != "play" or action.move.cards.size() == obs.hand.size():
		return action
	if obs.hand.size() < 5 or Policy.has_one_card_opponent(obs):
		return action
	var move := review(obs, action.move, variant)
	return { "action": "play", "move": move }


# 若对手接牌后我方仍可用全部余牌反压，该接牌不会直接打断收尾。
static func _stops(replies: Array, move: Dictionary, last: Dictionary) -> int:
	var stopped := 0
	for moves in replies:
		for reply in moves:
			if Combo.can_beat(reply.combo, move.combo) and (reply.out or not Combo.can_beat(last, reply.combo)):
				stopped += 1
				break
	return stopped


func _finish(obs: Dictionary, original: Dictionary) -> Dictionary:
	var choices := []
	for move in obs.legalMoves:
		var rest: Array = obs.hand.filter(func(card): return not move.cards.has(card))
		if Combo.list_combos(rest).is_empty():
			continue
		for last in Moves.generate_moves(rest):
			if last.cards.size() == rest.size():
				choices.append({ "move": move, "last": last.combo })
				break
	if choices.is_empty() or (choices.size() == 1 and choices[0].move == original):
		return original
	var replies := []
	for hands in LeadReply.sample_hands(obs):
		var moves := []
		for hand in hands:
			for reply in Moves.generate_moves(hand):
				moves.append({ "combo": reply.combo, "out": reply.cards.size() == hand.size() })
		replies.append(moves)
	if replies.is_empty():
		return original
	var best := original
	var lowest := LeadReply.SAMPLES + 1
	for choice in choices:
		var score := _stops(replies, choice.move, choice.last)
		if score < lowest or (score == lowest and choice.move == original):
			lowest = score
			best = choice.move
	return best


static func _uses_surplus(counts: Array, after: Array) -> bool:
	for rank in range(3, 16):
		if counts[rank] > after[rank] and after[rank] >= 4:
			return Policy.count_bombs(after) >= Policy.count_bombs(counts)
	return false


func review(obs: Dictionary, original: Dictionary, mode: String) -> Dictionary:
	if mode == "finish":
		return _finish(obs, original) if obs.hand.size() <= 15 else original
	var next = Policy.next_active_seat(obs, obs.seat)
	if obs.hand.size() <= 10 or next == null or obs.players[next].count <= 6:
		return original
	var counts := Evaluate.counts_from_cards(obs.hand)
	if mode == "surplus":
		if counts.slice(3, 16).max() < 5:
			return original
	elif original.combo.type not in LEADS:
		return original

	var ranked: Array = _base.score_moves(obs)
	var base_score := INF
	for item in ranked:
		if item.move == original:
			base_score = item.score
			break
	var best := original
	var lowest := base_score
	var reply: LeadReply
	var old := Evaluate.subtract_cards(counts, original.cards)
	var plan := MidgamePlan.estimate(old) if mode == "surplus" else Vector2i.ZERO
	for item in ranked:
		var move: Dictionary = item.move
		if move == original or item.score > base_score + 18 or Policy.is_bomb(move):
			continue
		var score: float = item.score
		if mode == "surplus":
			var after := Evaluate.subtract_cards(counts, move.cards)
			if not _uses_surplus(counts, after) or MidgamePlan.estimate(after).x >= plan.x:
				continue
			score -= 12.0
		elif move.combo.type not in LEADS:
			continue
		elif move.combo.key != original.combo.key:
			if reply == null:
				reply = LeadReply.new(obs)
			# reserve 尝试先出容易被接的牌，保留难接的组合到后面。
			var weight := -12.0 if mode == "reserve" else 16.0
			score += weight * (reply.chance(move.combo) - reply.chance(original.combo))
		if score < lowest - 0.001:
			lowest = score
			best = move
	return best
