extends RefCounted
## 战术AI：复用原有合法候选、手牌结构和价值模型评分，额外比较下一家接牌与出完的机会。
## 分数越低越好。策略只接受脱敏观测，不能访问 Room。
const Policy = preload("res://scripts/ai/policy.gd")
const Evaluate = preload("res://scripts/ai/evaluate.gd")
const HandDistance = preload("res://scripts/ai/hand_distance.gd")
const LeadPlanner = preload("res://scripts/ai/advanced_lead_planner.gd")
const Endgame = preload("res://scripts/ai/advanced_endgame.gd")
const FinishedTrickPolicy = preload("res://scripts/ai/finished_trick_policy.gd")
const NextReplyModel = preload("res://scripts/ai/next_reply_model.gd")

var _base: RefCounted
var _search: bool
## 默认启用。六人同牌对照时可单独关闭，只测这一项战术带来的变化。
var consider_finished_lead := true


func _init(base: RefCounted, search: bool = true) -> void:
	_base = base
	_search = search


static func _wins_on_finish(obs: Dictionary, player: Dictionary) -> bool:
	if player.role == "landlord":
		return obs.landlordFinishedMarkers + maxi(1, int(player.entitlement)) >= obs.landlordWinNeed
	return obs.farmerFinishedCount + 1 >= obs.farmerWinNeed


func _six_search_limit(_obs: Dictionary) -> int:
	return 7


func _six_table_limit(_obs: Dictionary) -> int:
	return 48


func _can_contest(_obs: Dictionary, _move: Dictionary) -> bool:
	return false


func _adjust_candidates(_obs: Dictionary, _ranked: Array, _plan, _closest_enemy: int) -> void:
	pass


func choose_action(obs: Dictionary, rng: Callable = Callable()) -> Dictionary:
	var moves: Array = obs.legalMoves
	if moves.is_empty():
		return { "action": "pass" }
	for move in moves:
		if move.cards.size() == obs.hand.size():
			return { "action": "play", "move": move }

	var next_seat = Policy.next_active_seat(obs, int(obs.seat))
	if next_seat == null or next_seat == obs.seat:
		return { "action": "play", "move": moves[0] }
	var next: Dictionary = obs.players[next_seat]
	var ally: bool = next.role == obs.role
	var follow: bool = obs.currentCombo != null and not obs.currentCombo.is_empty()
	var owner: Dictionary = obs.players[obs.lastPlaySeat] if follow else {}
	# 出完者的终手仍在桌上。先判断全过后的领出方，再考虑一般跟牌策略。
	if consider_finished_lead and follow and owner.finished:
		return FinishedTrickPolicy.choose(obs, _base)
	var friendly_lead: bool = follow and owner.role == obs.role
	var threatened: bool = follow and not friendly_lead and owner.count in [1, 2]
	var distance := Evaluate.estimate_moves(Evaluate.counts_from_cards(obs.hand))
	if _search and not follow and obs.playerCount == 3 and obs.deckCount == 1 and obs.hand.size() > 8 and next.count > 6 \
			and not Policy.has_one_card_opponent(obs):
		var lead := LeadPlanner.new().choose(obs)
		if not lead.is_empty():
			return { "action": "play", "move": lead }
	# 常规阶段沿用经典 AI 的拆牌和保炸策略，避免在对手手牌充足时过早交出控制牌。
	var search_limit := _six_search_limit(obs) if obs.playerCount == 6 else 8
	var in_search_range: bool = _search and obs.hand.size() <= search_limit
	if not in_search_range and obs.hand.size() > 8 and next.count > 6 and not friendly_lead and not threatened:
		return _base.choose_action(obs, rng)
	var model := NextReplyModel.new(obs, next_seat)
	# 过牌后轮回上次出牌人时，对方直接领出，不需要再压自己的牌。
	var returns_lead: bool = follow and next_seat == obs.lastPlaySeat
	var after_pass := Vector2.ZERO
	if follow and not returns_lead:
		after_pass = model.chances(obs.currentCombo)
	if friendly_lead:
		# 只有下家对手可能直接走完，才考虑接管队友牌权。
		if ally or after_pass.y < 0.08:
			return { "action": "pass" }
	elif follow and ally and not returns_lead:
		if after_pass.y >= 0.8 or (not threatened and distance >= 3 and (
				after_pass.y >= 0.25 or (next.count <= 5 and after_pass.x >= 0.55))):
			return { "action": "pass" }

	var cost_to_finish := 480.0 if _wins_on_finish(obs, next) else 130.0
	var pressure := 0.0
	if not ally and next.count <= NextReplyModel.MAX_SAMPLE_HAND:
		pressure = 26.0 if distance >= 3 else 10.0
	elif not ally and distance >= 4 and next.count < obs.hand.size():
		pressure = 6.0
	var closest_enemy := 99
	for player in obs.players:
		if player.role != obs.role and player.count > 0 and not player.finished:
			closest_enemy = mini(closest_enemy, int(player.count))

	# 短手比较每个候选之后还需几手，尽量避免孤立小牌。
	var plan := HandDistance.new(obs.hand) if obs.hand.size() <= 10 and moves.size() > 1 else null
	var ranked := []
	var scored: Array = _base.score_moves(obs, moves)
	for item in scored:
		var move: Dictionary = item.move
		var combo: Dictionary = move.combo
		var score := float(item.score)
		if plan != null:
			score += 12.0 * plan.after(move.cards)
		var reply := model.chances(combo)
		# 明确能让下家队友接完并达到阵营胜利时，不再用推演覆盖确定的胜局。
		if ally and reply.y == 1.0 and _wins_on_finish(obs, next) \
				and obs.get("knownHands", {}).get(next_seat, []).size() == next.count:
			return { "action": "play", "move": move }
		var bomb := Policy.is_bomb(move)
		if friendly_lead and reply.y >= after_pass.y:
			continue
		# 桌面是敌方但没有紧急威胁时，不为接小牌轻易交炸。
		if follow and bomb and not friendly_lead and not threatened and closest_enemy > 2 and distance > 2 and not _can_contest(obs, move):
			continue
		if ally:
			if not threatened or reply.y >= 0.8:
				score -= cost_to_finish * reply.y
				if next.count <= 4 and distance >= 3:
					score -= 9.0 * reply.x
		else:
			score += cost_to_finish * reply.y + pressure * reply.x
			if next.count == 2 and combo.type == "pair":
				score += 12.0
		# 后面还有报单的对手时，避免给他递小单。队友能先接走时优先送队友。
		if closest_enemy == 1 and combo.type == "single" and (ally and reply.y < 0.5 or next.count != 1):
			score += 2.0 * (17 - int(combo.mainRank))
		ranked.append({ "move": move, "score": score })
	_adjust_candidates(obs, ranked, plan, closest_enemy)
	if ranked.is_empty():
		return { "action": "pass" }
	ranked.sort_custom(func(a, b): return a.score < b.score)
	if _search and not friendly_lead and next.count != 1:
		var search := Endgame.choose(obs, ranked, follow and not threatened, _base, search_limit, _six_table_limit(obs))
		if not search.is_empty():
			return search
	return { "action": "play", "move": ranked[0].move }
