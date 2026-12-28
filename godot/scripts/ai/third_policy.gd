extends "res://scripts/ai/advanced_policy.gd"
## 第三版沿用战术评分，在敌方难接的终手上保护队友的领出权。

const Combo = preload("res://scripts/core/combo.gd")
const Pimc = preload("res://scripts/ai/pimc.gd")
const MAX_REPLY_RISK := 0.125

var _enemy_bombs: Array = []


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


func choose_action(obs: Dictionary, rng: Callable = Callable()) -> Dictionary:
	_enemy_bombs.clear()
	var action := super.choose_action(obs, rng)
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
