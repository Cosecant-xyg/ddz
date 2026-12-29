extends "res://scripts/ai/fourth_policy.gd"
## V4 Team Follow：队友领出后，在下家地主大概率接不住时顺势消耗弱牌。

var team_mode := "both"

func choose_action(obs: Dictionary, rng: Callable = Callable()) -> Dictionary:
	var action := super.choose_action(obs, rng)
	if action.action != "pass" or obs.modeId != "six3" or obs.role != "farmer":
		return action
	if obs.currentCombo == null or obs.currentCombo.is_empty() or obs.lastPlaySeat == null:
		return action
	var owner: Dictionary = obs.players[obs.lastPlaySeat]
	if owner.role != obs.role or owner.finished:
		return action
	var active_farmers := 0
	for player in obs.players:
		if player.role == "farmer" and not player.finished and player.count > 0:
			active_farmers += 1
	if active_farmers < 2:
		return action
	var next = Policy.next_active_seat(obs, obs.seat)
	if next == null:
		return action
	if obs.players[next].role == "landlord":
		if team_mode == "middle":
			return action
		return _last_farmer_cover(obs, action)
	if team_mode == "last":
		return action
	return _middle_farmer_follow(obs, int(next), action)


func _middle_farmer_follow(obs: Dictionary, next: int, action: Dictionary) -> Dictionary:
	var candidates := []
	for move in obs.legalMoves:
		if move.cards.size() >= obs.hand.size() or Policy.is_bomb(move):
			continue
		if not _small_follow(obs.currentCombo, move.combo):
			continue
		if not _reduces_weak_cards(obs, move):
			continue
		# 只有下一位农民有一定概率接住同型牌时，才把这次消耗交给他完成。
		if _teammate_reply_chance(obs, next, move.combo) < 0.35:
			continue
		var landlord: Variant = Policy.next_active_seat(obs, next)
		if landlord == null or obs.players[landlord].role != "landlord":
			continue
		if _reply_risk(obs, int(landlord), move.combo) > 0.08:
			continue
		candidates.append(move)
	if candidates.is_empty():
		return action
	var ranked: Array = _base.score_moves(obs, candidates)
	ranked.sort_custom(func(a, b): return a.score < b.score)
	return {"action": "play", "move": ranked[0].move}


func _last_farmer_cover(obs: Dictionary, action: Dictionary) -> Dictionary:
	if obs.currentCombo.type not in ["single", "pair"] or int(obs.currentCombo.mainRank) > 10:
		return action
	var candidates := []
	for move in obs.legalMoves:
		if move.cards.size() >= obs.hand.size() or Policy.is_bomb(move):
			continue
		if not _strong_cover(move.combo):
			continue
		candidates.append(move)
	if candidates.is_empty():
		return action
	var ranked: Array = _base.score_moves(obs, candidates)
	ranked.sort_custom(_cover_better)
	return {"action": "play", "move": ranked[0].move}


static func _strong_cover(combo: Dictionary) -> bool:
	if combo.type in ["single", "pair"]:
		return int(combo.mainRank) >= 14
	if combo.type == "attachment":
		return int(combo.mainRank) >= 14 and int(combo.n) <= 3
	if combo.type in ["straight", "pairStraight"]:
		return int(combo.mainRank) >= 12
	return false


static func _cover_rank(combo: Dictionary) -> float:
	return float(combo.mainRank) + float(combo.cardCount) / 100.0


static func _cover_better(a: Dictionary, b: Dictionary) -> bool:
	var a_rank := _cover_rank(a.move.combo)
	var b_rank := _cover_rank(b.move.combo)
	return a_rank > b_rank or (a_rank == b_rank and a.score < b.score)


static func _small_follow(current: Dictionary, move: Dictionary) -> bool:
	if move.type == "single":
		return int(move.mainRank) <= 10
	if move.type == "pair":
		return int(move.mainRank) <= 10
	if move.type == "attachment":
		return int(move.n) <= 3 and int(move.mainRank) <= 10
	if move.type == "straight":
		return int(move.mainRank) <= 10
	if move.type == "pairStraight":
		return int(move.mainRank) <= 10
	return false


static func _low_cost(counts: Array) -> int:
	var cost := 0
	for rank in range(3, 11):
		if counts[rank] in [1, 2]:
			cost += 14 - rank
	return cost


static func _reduces_weak_cards(obs: Dictionary, move: Dictionary) -> bool:
	var before := _low_cost(Evaluate.counts_from_cards(obs.hand))
	var after := Evaluate.subtract_cards(Evaluate.counts_from_cards(obs.hand), move.cards)
	return _low_cost(after) < before or move.cards.size() >= 2


static func _reply_risk(obs: Dictionary, seat: int, combo: Dictionary) -> float:
	var count := int(obs.players[seat].count)
	if count <= 6:
		return NextReplyModel.new(obs, seat, count).chances(combo).x
	return LeadReply.new(obs).chance(combo)


static func _teammate_reply_chance(obs: Dictionary, seat: int, combo: Dictionary) -> float:
	var count := int(obs.players[seat].count)
	if count <= 6:
		return NextReplyModel.new(obs, seat, count).chances(combo).x
	return 0.0
