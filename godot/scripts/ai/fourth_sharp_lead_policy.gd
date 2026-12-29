extends "res://scripts/ai/fourth_policy.gd"
## V4 Sharp Lead：只增加末位农民领出时避免低单，不改 V4 的带牌决策。


func choose_action(obs: Dictionary, rng: Callable = Callable()) -> Dictionary:
	var action := super.choose_action(obs, rng)
	if obs.modeId != "six3" or obs.role != "farmer":
		return action
	if obs.currentCombo != null and not obs.currentCombo.is_empty():
		return action
	if not _is_last_farmer(obs):
		return action
	return _avoid_low_single_lead(obs, action)


static func _is_last_farmer(obs: Dictionary) -> bool:
	var active_farmer := 0
	for player in obs.players:
		if player.role == "farmer" and not player.finished:
			active_farmer += 1
	return active_farmer <= 1


func _avoid_low_single_lead(obs: Dictionary, action: Dictionary) -> Dictionary:
	if action.action != "play" or action.move.cards.size() >= obs.hand.size():
		return action
	var best: Dictionary = action.move
	var best_score: float = _base.score_moves(obs, [action.move])[0].score
	for move in obs.legalMoves:
		if move.cards.size() >= obs.hand.size() or move.combo.type in ["bomb", "kingBomb"]:
			continue
		if move.combo.type == "single" and int(move.combo.mainRank) <= 10:
			continue
		var score: float = _base.score_moves(obs, [move])[0].score
		if score < best_score - 8.0:
			best = move
			best_score = score
	return {"action": "play", "move": best}
