extends "res://scripts/ai/fourth_policy.gd"

## 六人中盘领出实验。默认保持主体，只比较不同副牌。
const MAX_CANDIDATES := 10

var variant := "plan"


func choose_action(obs: Dictionary, rng: Callable = Callable()) -> Dictionary:
	var action := choose_before_wings(obs, rng)
	if obs.modeId != "six3" or obs.get("currentCombo") or obs.hand.size() <= 10 or action.action != "play":
		return action
	var move: Dictionary = action.move
	if move.cards.size() == obs.hand.size():
		return action
	if move.combo.type not in ["attachment", "plane"] and (variant == "plan" or move.combo.type not in ["straight", "pairStraight"]):
		return action
	var next = Policy.next_active_seat(obs, obs.seat)
	if next == null or obs.players[next].count <= 6 or Policy.has_one_card_opponent(obs):
		return action
	return _review_lead(obs, action)


func _adjustment(after: Array, role: String) -> float:
	var plan := MidgamePlan.estimate(after)
	if variant == "blend":
		return 0.75 * plan.y
	var weight: float = _base.weights[role].afterMoves
	var previous := weight * Evaluate.estimate_moves(after)
	return (weight * plan.x if variant == "turns" else plan.y) - previous


func _review_lead(obs: Dictionary, action: Dictionary) -> Dictionary:
	var original: Dictionary = action.move
	var body: Dictionary = original.combo
	var counts := Evaluate.counts_from_cards(obs.hand)
	var ranked: Array = _base.score_moves(obs)
	ranked.sort_custom(func(a, b): return a.score < b.score)
	var best := original
	var best_score := INF
	var original_score := INF
	var taken := 0
	for item in ranked:
		var move: Dictionary = item.move
		if Policy.is_bomb(move):
			continue
		taken += 1
		if taken > MAX_CANDIDATES and move != original:
			continue
		if variant == "plan" and not same_body(move.combo, body):
			continue
		var after := Evaluate.subtract_cards(counts, move.cards)
		var score: float = item.score + _adjustment(after, obs.role)
		if move == original:
			original_score = score
		if score < best_score:
			best_score = score
			best = move
	if best_score < original_score - 0.001:
		return { "action": "play", "move": best }
	return action
