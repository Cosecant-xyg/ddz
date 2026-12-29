extends "res://scripts/ai/advanced_policy.gd"
## V4 Sharp：在 V4 基础上收紧末位农民领出和大带牌偏好。

const Combo = preload("res://scripts/core/combo.gd")
const Heuristic = preload("res://scripts/ai/heuristic_policy.gd")
const Pimc = preload("res://scripts/ai/pimc.gd")
const MidgamePlan = preload("res://scripts/ai/midgame_plan.gd")
const LeadReply = preload("res://scripts/ai/lead_reply.gd")
const MAX_REPLY_RISK := 0.125

var _enemy_bombs: Array = []
var farmer_guard_limit := 16
var dynamic_roles := true
var contest_finish := true
var bomb_finish := true
var partner_cover := true
var reserve_high := true
var _landlord_base: Heuristic




func _six_search_limit(obs: Dictionary) -> int:
	return int(_base.weights[obs.role].get("pimcMaxCards", 7)) if obs.modeId == "six3" else 7


func _six_table_limit(obs: Dictionary) -> int:
	return 40 if obs.modeId == "six3" and obs.role == "farmer" else 48


static func _strong_finish(combo: Dictionary) -> bool:
	match combo.type:
		"bomb":
			return combo.m >= 3 if combo.bombKind == "king" else combo.n >= 6
		"plane":
			return combo.a >= 3 or combo.b >= 13
		"attachment":
			return combo.n >= 4 and combo.attachType in ["single", "pair"]
	return false


static func _safe_to_yield(obs: Dictionary) -> bool:
	var heir = Policy.next_active_seat(obs, obs.lastPlaySeat)
	if heir == null or heir == obs.seat or obs.players[heir].role != obs.role:
		return false
	# 只统计尚未表态的敌人，走到终手出牌人即停止。累加接牌概率作为保守估计。
	var risk := 0.0
	for offset in range(1, obs.players.size()):
		var seat: int = (obs.seat + offset) % obs.players.size()
		if seat == obs.lastPlaySeat:
			break
		var player: Dictionary = obs.players[seat]
		if player.finished or player.role == obs.role or player.count < 2:
			continue
		var reply := NextReplyModel.new(obs, seat, player.count).chances(obs.currentCombo)
		risk += reply.x
		if reply.y > 0.0 or risk > MAX_REPLY_RISK:
			return false
	return true


func _v4_choose_action(obs: Dictionary, rng: Callable = Callable()) -> Dictionary:
	# 地主提高每张 2 和王的使用成本。独立复制权重，避免影响农民推演和其他策略。
	var standard := _base
	if reserve_high and obs.modeId == "six3" and obs.role == "landlord":
		if _landlord_base == null:
			_landlord_base = Heuristic.new(standard.weights, standard.value_model, {
				"pimc": standard.enable_pimc, "endgameValueModel": standard.endgame_value_models,
			})
			_landlord_base.weights.landlord.highUsed = 5.0
		_base = _landlord_base
	var action := _choose_action(obs, rng)
	_base = standard
	if obs.modeId != "six3" or obs.role != "landlord" or not obs.currentCombo or action.action != "play":
		return action
	var owner: Dictionary = obs.players[obs.lastPlaySeat]
	if owner.finished or owner.role == obs.role or action.move.cards.size() == obs.hand.size():
		return action
	# 农民还剩四张以上，下一位地主可以接牌时，避免为跟单、对而拆组。
	if partner_cover and obs.hand.size() > 8 and owner.count > 3 and action.move.combo.type in ["single", "pair"]:
		var next = Policy.next_active_seat(obs, obs.seat)
		if next != null and obs.players[next].role == obs.role:
			if Evaluate.counts_from_cards(obs.hand)[action.move.combo.mainRank] > action.move.cards.size():
				return { "action": "pass" }
	if not bomb_finish or obs.hand.size() > 16 or not Policy.is_bomb(action.move):
		return action
	# 已决定用炸时，若更强的整炸能留下完整一手，优先确保下一次领出。
	var counts := Evaluate.counts_from_cards(obs.hand)
	var best := {}
	for move in obs.legalMoves:
		if not Policy.is_bomb(move) or not Combo.bomb_beats(move.combo, action.move.combo):
			continue
		if not _whole_bomb(move, counts) or (not best.is_empty() and not Combo.bomb_beats(move.combo, best.combo)):
			continue
		var left: Array = obs.hand.filter(func(card): return not move.cards.has(card))
		if not Combo.list_combos(left).is_empty():
			best = move
	return action if best.is_empty() else { "action": "play", "move": best }


func _choose_action(obs: Dictionary, rng: Callable) -> Dictionary:
	var action := choose_before_wings(obs, rng)
	if obs.modeId != "six3":
		return action
	if obs.role == "landlord" and not obs.currentCombo:
		action = review_wings(obs, action)
		if dynamic_roles and obs.hand.size() >= 6 and obs.hand.size() <= 15:
			return _review_low_cards(obs, action)
		return action
	if action.action != "pass" or not obs.currentCombo or obs.legalMoves.is_empty():
		return action
	var owner: Dictionary = obs.players[obs.lastPlaySeat]
	if owner.finished or owner.role == obs.role:
		return action
	if obs.role == "farmer":
		var next = Policy.next_active_seat(obs, obs.seat)
		if owner.count <= farmer_guard_limit and next != null and obs.players[next].role == "landlord":
			return _intercept(obs, action, true)
		# 独龙局只需压住一名地主。队友接近收尾或自己还有备用炸时，允许提前兑炸。
		if dynamic_roles and owner.count <= 20 and obs.landlordSeats.size() == 1 and _can_support(obs):
			return _intercept(obs, action, true)
	var minimum := 11 if obs.role == "landlord" else 5
	if not contest_finish or obs.hand.size() < minimum or obs.hand.size() > 16:
		return action
	var reply := _intercept(obs, action, true)
	if reply.action == "pass":
		return action
	var after := Evaluate.subtract_cards(Evaluate.counts_from_cards(obs.hand), reply.move.cards)
	return reply if _can_close_after_bomb(after) else action


# 夺权后最多三手。整炸可再争一次领出，高单、高对更容易跟出。
# 余下组合按每手 12 分估价，一次领出允许附加一张低单的 4 分代价。
static func _can_close_after_bomb(after: Array) -> bool:
	if MidgamePlan.estimate(after).x > 3:
		return false
	var bombs := Policy.count_bombs(after)
	var ordinary := after.duplicate()
	for rank in range(3, 18):
		if ordinary[rank] >= 4 or rank >= 15 or (rank == 14 and ordinary[rank] <= 2):
			ordinary[rank] = 0
	return MidgamePlan.estimate(ordinary).y <= MidgamePlan.TURN * bombs + 16


static func _can_support(obs: Dictionary) -> bool:
	var shortest := 99
	for player in obs.players:
		if player.role == "farmer" and not player.finished and player.seat != obs.seat:
			shortest = mini(shortest, player.count)
	return shortest <= 12 or (shortest < 99 and Policy.count_bombs(Evaluate.counts_from_cards(obs.hand)) >= 2)


# 低单、低对难跟出，按点数越低越难处理计分。组合和副牌收益由整手规划估算。
static func _low_cost(counts: Array) -> int:
	var cost := 0
	for rank in range(3, 11):
		if counts[rank] in [1, 2]:
			cost += 14 - rank
	return cost


static func _review_low_cards(obs: Dictionary, action: Dictionary) -> Dictionary:
	if action.action != "play" or action.move.cards.size() == obs.hand.size():
		return action
	var counts := Evaluate.counts_from_cards(obs.hand)
	var original := Evaluate.subtract_cards(counts, action.move.cards)
	var low := _low_cost(original)
	if low == 0:
		return action
	var best := action
	var score := MidgamePlan.estimate(original).y + low
	var bombs := Policy.count_bombs(counts)
	for move in obs.legalMoves:
		if Policy.is_bomb(move) or move.combo.mainRank >= 14:
			continue
		var after := Evaluate.subtract_cards(counts, move.cards)
		var cost := _low_cost(after)
		if cost >= low or Policy.count_bombs(after) < bombs:
			continue
		var candidate := MidgamePlan.estimate(after).y + cost
		# 每次换牌至少改善半手，避免小幅估值差异覆盖原有战术。
		if candidate + 6 < score:
			score = candidate
			best = { "action": "play", "move": move }
	return best


# 同一主体可以选择裸出、带单或带对。保留原评分，只复核剩牌结构和同型接牌风险。
func review_wings(obs: Dictionary, action: Dictionary) -> Dictionary:
	if obs.currentCombo or obs.hand.size() <= 10 or action.action != "play":
		return action
	var original: Dictionary = action.move
	var body: Dictionary = original.combo
	if body.type not in ["attachment", "plane"] or original.cards.size() == obs.hand.size():
		return action
	var next = Policy.next_active_seat(obs, obs.seat)
	if next == null or obs.players[next].count <= 6 or Policy.has_one_card_opponent(obs):
		return action
	var moves := [original]
	for move in obs.legalMoves:
		if move != original and same_body(move.combo, body):
			moves.append(move)
	if moves.size() == 1:
		return action

	var counts := Evaluate.counts_from_cards(obs.hand)
	var ranked: Array = _base.score_moves(obs, moves)
	var base_score: float = ranked[0].score
	var lowest := base_score
	var best := original
	var old_cost := MidgamePlan.estimate(Evaluate.subtract_cards(counts, original.cards)).y
	var reply: LeadReply
	for index in range(1, ranked.size()):
		var item: Dictionary = ranked[index]
		if item.score > base_score + 18:
			continue
		var move: Dictionary = item.move
		var after := Evaluate.subtract_cards(counts, move.cards)
		var score: float = item.score + 0.5 * (MidgamePlan.estimate(after).y - old_cost)
		if move.combo.key != body.key:
			if reply == null:
				reply = LeadReply.new(obs)
			score += 16.0 * (reply.chance(move.combo) - reply.chance(body))
		if score < lowest - 0.001:
			lowest = score
			best = move
	return { "action": "play", "move": best }


static func same_body(combo: Dictionary, body: Dictionary) -> bool:
	return combo.type == body.type and combo.mainRank == body.mainRank \
		and combo.get("a") == body.get("a") and combo.get("n") == body.get("n")


func choose_before_wings(obs: Dictionary, rng: Callable = Callable()) -> Dictionary:
	_enemy_bombs.clear()
	var action := _review_play(obs, super.choose_action(obs, rng))
	if obs.modeId != "six3" or action.action != "pass" or not obs.get("currentCombo"):
		return action
	var owner: Dictionary = obs.players[obs.lastPlaySeat]
	if owner.finished or owner.role == obs.role or owner.count < 3 or owner.count > 8:
		return action
	if not _wins_on_finish(obs, owner):
		return action
	return _intercept(obs, action, false)


static func _whole_bomb(move: Dictionary, counts: Array) -> bool:
	var size: int = counts[16] + counts[17] if move.combo.bombKind == "king" else counts[move.combo.mainRank]
	return move.cards.size() == size


static func _intercept(obs: Dictionary, action: Dictionary, whole_only: bool) -> Dictionary:
	# 紧急胜点可拆炸。常规末位拦截只比较整组炸弹，避免五星炸拆成四星加一张散牌。
	var counts := Evaluate.counts_from_cards(obs.hand) if whole_only else []
	var weakest := {}
	for move in obs.legalMoves:
		if not Policy.is_bomb(move):
			continue
		if whole_only and not _whole_bomb(move, counts):
			continue
		if weakest.is_empty() or Combo.bomb_beats(weakest.combo, move.combo):
			weakest = move
	return action if weakest.is_empty() else { "action": "play", "move": weakest }


static func _review_play(obs: Dictionary, action: Dictionary) -> Dictionary:
	if action.action != "play" or not obs.get("currentCombo"):
		return action
	if not Policy.is_bomb(action.move):
		if obs.modeId == "six3" and obs.hand.size() > 10 and _prefer_passing_pair(obs, action.move):
			return { "action": "pass" }
		return action
	var owner: Dictionary = obs.players[obs.lastPlaySeat]
	if not owner.finished or owner.role == obs.role or not _strong_finish(obs.currentCombo):
		return action
	if action.move.cards.size() == obs.hand.size() and _wins_on_finish(obs, obs.players[obs.seat]):
		return action
	if _safe_to_yield(obs):
		return { "action": "pass" }
	return action


# 中盘复核跟对，权衡拆牌损失和把牌权交回对手的风险。
static func _prefer_passing_pair(obs: Dictionary, move: Dictionary) -> bool:
	var owner: Dictionary = obs.players[obs.lastPlaySeat]
	if owner.finished or owner.role == obs.role or move.combo.type != "pair":
		return false
	for player in obs.players:
		if player.role != obs.role and not player.finished and player.count <= 5:
			return false
	var counts := Evaluate.counts_from_cards(obs.hand)
	var after := Evaluate.subtract_cards(counts, move.cards)
	var saved := Evaluate.estimate_moves(counts) - Evaluate.estimate_moves(after)
	if saved > 0:
		return false
	var rank := int(move.combo.mainRank)
	var play_cost := -12 * saved + 4 * maxi(0, rank - 13)
	if counts[rank] > 2:
		play_cost += 4
	var pass_cost := 12 if owner.count <= 10 else 9
	if owner.count <= 12:
		pass_cost += 3
	if Policy.next_active_seat(obs, obs.seat) == obs.lastPlaySeat:
		pass_cost += 6
	return play_cost > pass_cost


# 短手抢回牌权后最多再出两手。队友牌权和紧急拦截由上层处理。
func _can_contest(obs: Dictionary, move: Dictionary) -> bool:
	if obs.hand.size() > 10 or obs.players[obs.lastPlaySeat].role == obs.role:
		return false
	var remaining := Evaluate.subtract_cards(Evaluate.counts_from_cards(obs.hand), move.cards)
	if Evaluate.estimate_moves(remaining) > 2:
		return false
	if obs.modeId != "six3":
		return true
	_sample_enemy_bombs(obs)
	var beaten := 0
	for bomb in _enemy_bombs:
		if not bomb.is_empty() and Combo.bomb_beats(bomb, move.combo):
			beaten += 1
	# 超过一半的样本存在敌方反炸时，放弃额外开放的非紧急抢炸。
	return beaten * 2 <= _enemy_bombs.size()


# 同一决策中的所有候选共享样本。只保留各世界敌方最强的炸弹。
func _sample_enemy_bombs(obs: Dictionary) -> void:
	if not _enemy_bombs.is_empty():
		return
	var unseen := Pimc.unseen_cards(obs)
	var seed_value := Pimc.hash_observation(obs)
	for index in NextReplyModel.SAMPLE_COUNT:
		var world = Pimc.build_world(obs, unseen, seed_value + index, obs.get("knownHands", {}))
		if world == null:
			return
		var strongest := {}
		for player in obs.players:
			if player.finished or player.role == obs.role:
				continue
			var counts := Evaluate.counts_from_cards(world.hands[player.seat])
			for rank in range(3, 16):
				if counts[rank] >= 4:
					var star := { "bombKind": "star", "n": counts[rank], "mainRank": rank }
					if strongest.is_empty() or Combo.bomb_beats(star, strongest):
						strongest = star
			var jokers := int(counts[16]) + int(counts[17])
			if jokers >= 2:
				var king := { "bombKind": "king", "m": jokers, "bigCount": counts[17] }
				if strongest.is_empty() or Combo.bomb_beats(king, strongest):
					strongest = king
		_enemy_bombs.append(strongest)


static func _bomb_reserve(counts: Array) -> float:
	var value := 0.0
	for rank in range(3, 16):
		if counts[rank] >= 4:
			value += counts[rank] - 4 + 0.04 * (rank - 3)
	var jokers := int(counts[16]) + int(counts[17])
	if jokers >= 2:
		value += 2 * (jokers - 2) + (1 if counts[17] * 2 >= jokers else 0)
	return value


static func _is_last_bomb(counts: Array) -> bool:
	var size := Evaluate.count_cards(counts)
	if size >= 2 and counts[16] + counts[17] == size:
		return true
	return size >= 4 and counts.has(size)


func _adjust_candidates(obs: Dictionary, ranked: Array, plan, closest_enemy: int) -> void:
	if obs.hand.size() > 10 or ranked.is_empty():
		return
	var counts := Evaluate.counts_from_cards(obs.hand)
	# 六人农民保留四带拆炸成本，方便接牌时用整炸夺权。
	var refund_break: bool = obs.modeId != "six3" or obs.role == "landlord"
	var bombs := Policy.count_bombs(counts)
	var reserve := _bomb_reserve(counts)
	var follow: bool = obs.currentCombo != null and not obs.currentCombo.is_empty()
	var protect: bool = follow and closest_enemy > 2 and obs.players[obs.lastPlaySeat].role != obs.role
	for i in range(ranked.size() - 1, -1, -1):
		var item: Dictionary = ranked[i]
		var move: Dictionary = item.move
		if Policy.is_bomb(move):
			continue
		var after := Evaluate.subtract_cards(counts, move.cards)
		var broken := bombs > Policy.count_bombs(after)
		# 已有基础拆炸成本。避免把多星炸降级或把王当作普通带牌。
		var lost_power := reserve - _bomb_reserve(after)
		item.score += 9.0 * lost_power
		# 规则允许双小王作对子，出牌生成器却无法生成这类收尾。撤销不可执行的两手奖励。
		if lost_power > 0 and plan != null and plan.after(move.cards) > 1:
			var remaining: Array = obs.hand.filter(func(card): return not move.cards.has(card))
			if not Combo.list_combos(remaining).is_empty():
				item.score += 200.0
		if protect and broken and obs.hand.size() > 6 and Evaluate.estimate_moves(after) > 1:
			ranked.remove_at(i)
			continue
		if follow or plan == null or plan.after(move.cards) != 1:
			continue
		# 两手收尾时，优先整手留炸，便于被截后直接反炸走完。
		if obs.modeId == "six3" and _is_last_bomb(after):
			item.score -= 32.0
		if move.cards.size() >= 5:
			item.score -= 14.0
			if refund_break and broken and move.combo.type == "attachment" and move.combo.n > 4:
				item.score -= 4.0 * float(_base.weights[obs.role].breakBomb)


func choose_action(obs: Dictionary, rng: Callable = Callable()) -> Dictionary:
	var action := _v4_choose_action(obs, rng)
	if obs.modeId != "six3":
		return action
	if obs.role == "farmer" and (obs.currentCombo == null or obs.currentCombo.is_empty()) and _is_last_farmer(obs):
		action = _sharpen_last_farmer_lead(obs, action)
	return _sharpen_wing_choice(obs, action)


static func _is_last_farmer(obs: Dictionary) -> bool:
	var active_farmer := 0
	for player in obs.players:
		if player.role == "farmer" and not player.finished:
			active_farmer += 1
	return active_farmer <= 1


func _sharpen_last_farmer_lead(obs: Dictionary, action: Dictionary) -> Dictionary:
	if action.action != "play" or action.move.cards.size() == obs.hand.size():
		return action
	var best: Dictionary = action.move
	var best_score: float = _base.score_moves(obs, [action.move])[0].score
	for move in obs.legalMoves:
		if move.cards.size() >= obs.hand.size() or move.combo.type in ["bomb", "kingBomb"]:
			continue
		if move.combo.type == "single" and move.combo.mainRank <= 10:
			continue
		var score: float = _base.score_moves(obs, [move])[0].score
		if score < best_score - 8.0:
			best = move
			best_score = score
	return {"action": "play", "move": best}


func _sharpen_wing_choice(obs: Dictionary, action: Dictionary) -> Dictionary:
	if action.action != "play" or action.move.cards.size() == obs.hand.size():
		return action
	if action.move.combo.type != "attachment" or int(action.move.combo.get("n", 0)) < 4:
		return action
	var best: Dictionary = action.move
	var best_score: float = _base.score_moves(obs, [action.move])[0].score + 18.0
	for move in obs.legalMoves:
		if move.cards.size() >= obs.hand.size() or move.combo.type == "attachment":
			continue
		var score: float = _base.score_moves(obs, [move])[0].score
		if score < best_score:
			best = move
			best_score = score
	return {"action": "play", "move": best} if best != action.move else action
