extends RefCounted
## 已出完玩家的终手。出牌者已离场，潜在领出方是他的下一位未出完者。
## 一手走完、没有合法候选的情况已由 AdvancedPolicy 处理。
const Policy = preload("res://scripts/ai/policy.gd")
const Evaluate = preload("res://scripts/ai/evaluate.gd")
const NextReplyModel = preload("res://scripts/ai/next_reply_model.gd")
const FinishTrick = preload("res://scripts/core/finish_trick.gd")


static func choose(obs: Dictionary, base) -> Dictionary:
	var active := []
	for player in obs.players:
		if not player.finished and player.count > 0:
			active.append(player.seat)
	var heir = FinishTrick.leader_after_pass(active, obs.lastPlaySeat,
		func(seat): return Policy.next_active_seat(obs, seat))
	if heir == null:
		return { "action": "pass" }
	var leader: Dictionary = obs.players[heir]
	# 农民已走，紧随其后的地主原本就能获得领出权，没必要再交一手牌。
	if heir == obs.seat and obs.role == "landlord" and obs.players[obs.lastPlaySeat].role == "farmer":
		return { "action": "pass" }

	var our_lead: bool = leader.role == obs.role
	var last_response: bool = obs.passCount + 1 >= FinishTrick.required_passes(active, obs.lastPlaySeat)
	var next_seat: int = Policy.next_active_seat(obs, obs.seat)
	var next: Dictionary = obs.players[next_seat]
	var teammate: bool = next.role == obs.role
	# 最后一家过牌直接清桌。已经表过态的座位不能再接原终手，但自己压牌会让他们重新获得跟牌机会。
	if our_lead and (last_response or teammate):
		return { "action": "pass" }
	var replies := NextReplyModel.new(obs, next_seat)
	var pass_chance := Vector2.ZERO if last_response else replies.chances(obs.currentCombo)
	if our_lead and pass_chance.y < 0.08:
		return { "action": "pass" }
	if teammate and pass_chance.y >= 0.5:
		return { "action": "pass" }

	# 对方将领出时可以接管己方已经离场队友的牌。优先普通牌，敌方临近胜利才交炸或拆炸。
	var wins_on_finish: bool = (obs.farmerFinishedCount + 1 >= obs.farmerWinNeed) if leader.role == "farmer" \
		else (obs.landlordFinishedMarkers + maxi(1, int(leader.entitlement)) >= obs.landlordWinNeed)
	var urgent: bool = (not our_lead and leader.count <= 2 and wins_on_finish) \
		or (not teammate and pass_chance.y >= 0.25)
	var counts := Evaluate.counts_from_cards(obs.hand)
	var candidates := []
	for move in obs.legalMoves:
		if not urgent and (Policy.is_bomb(move) or Policy.bomb_break_count(counts, move) > 0):
			continue
		candidates.append(move)
	if candidates.is_empty():
		return { "action": "pass" }
	var best := {}
	var lowest := INF
	for item in base.score_moves(obs, candidates):
		var reply := replies.chances(item.move.combo)
		# 本方本就能领出，只有确实降低敌方一手走完风险才拦截。
		if our_lead and reply.y >= pass_chance.y:
			continue
		var score := float(item.score)
		if teammate:
			score -= 240.0 * reply.y
		else:
			score += 480.0 * reply.y + (26.0 if urgent else 5.0) * reply.x
		if score < lowest:
			lowest = score
			best = item.move
	return { "action": "pass" } if best.is_empty() else { "action": "play", "move": best }
