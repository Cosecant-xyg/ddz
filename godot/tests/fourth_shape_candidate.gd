extends "res://scripts/ai/fourth_policy.gd"
## 六人领出散单实验，仅由对照脚本和固定局面测试加载。


func choose_action(obs: Dictionary, rng: Callable = Callable()) -> Dictionary:
	var action := choose_before_wings(obs, rng)
	if obs.modeId != "six3" or obs.get("currentCombo"):
		return action
	return _review_lead(obs, action)


static func _single_cost(counts: Array, move: Dictionary) -> int:
	var after := Evaluate.subtract_cards(counts, move.cards)
	var cost := 0
	for rank in range(3, 14):
		if after[rank] == 1:
			cost += 10 if counts[rank] > 1 else 6
	return cost


func _review_lead(obs: Dictionary, action: Dictionary) -> Dictionary:
	if obs.hand.size() <= 10 or action.action != "play" or action.move.cards.size() == obs.hand.size():
		return action
	var combo: Dictionary = action.move.combo
	var with_wings: bool = combo.type == "attachment" and combo.n <= 4 and combo.attachType != "none"
	if not with_wings and combo.type not in ["straight", "plane"]:
		return action
	var counts := Evaluate.counts_from_cards(obs.hand)
	# 至少拆出一张单牌或留下两张 3～K 的单牌时，才复核原来的领出。
	if _single_cost(counts, action.move) < 10:
		return action
	var original_score := INF
	var best_score := INF
	var best := {}
	for item in _base.score_moves(obs):
		if Policy.is_bomb(item.move):
			continue
		var score: float = item.score + _single_cost(counts, item.move)
		if item.move == action.move:
			original_score = score
		if score < best_score:
			best_score = score
			best = item.move
	if best_score < original_score - 0.001:
		return { "action": "play", "move": best }
	return action
