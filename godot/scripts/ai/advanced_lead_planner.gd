extends RefCounted
## 单副牌领出规划。按点数分解手牌，比较第一手之后还需要多少次牌权。
## 每个点数占 4 位，对同组牌的不同出牌顺序只算一次。达到预算时回退原策略。

const MAX_STATES := 2000
var _memo := { 0: 0.0 }
var _groups := {}
var _exhausted := false


static func _mask(cards: Array) -> int:
	var mask := 0
	for card in cards:
		mask += 1 << ((int(card.rank) - 3) * 4)
	return mask


func choose(obs: Dictionary) -> Dictionary:
	var hand_mask := _mask(obs.hand)
	var candidates := []
	for move in obs.legalMoves:
		var mask := _mask(move.cards)
		var rank := int(move.combo.get("mainRank", 0))
		var bomb: bool = move.combo.type == "bomb"
		# 散小单更依赖重新夺回牌权。保留炸弹和高牌，避免把控制牌当普通带牌。
		var cost := 1.0
		if bomb:
			cost = 0.1
		elif move.combo.type == "single":
			cost += clampf((11 - rank) * 0.05, -0.45, 0.4)
		elif move.combo.type == "pair" and rank >= 13:
			cost -= 0.3
		var lead_cost := cost + 0.025 * rank + (1.6 if bomb else 0.0)
		for card in move.cards:
			if card.rank >= 15:
				lead_cost += 0.45
		var candidate := { "move": move, "mask": mask, "cost": cost, "lead": lead_cost }
		candidates.append(candidate)
		var first := mask
		var shift := 0
		while (first & 15) == 0:
			first >>= 4
			shift += 4
		if not _groups.has(shift):
			_groups[shift] = []
		_groups[shift].append(candidate)
	var best := {}
	var lowest := INF
	for candidate in candidates:
		var score: float = candidate.lead + _remaining(hand_mask - int(candidate.mask))
		if _exhausted:
			return {}
		if score < lowest:
			lowest = score
			best = candidate.move
	return best


func _remaining(mask: int) -> float:
	if _memo.has(mask):
		return _memo[mask]
	if _memo.size() >= MAX_STATES:
		_exhausted = true
		return INF
	var shift := 0
	while ((mask >> shift) & 15) == 0:
		shift += 4
	var best := INF
	for candidate in _groups[shift]:
		var rest := mask - int(candidate.mask)
		# 单副牌每位最多 4 张，减法后任一半字节的最高位为 1 即发生借位。
		if (rest & 0x888888888888888) != 0:
			continue
		best = minf(best, float(candidate.cost) + _remaining(rest))
	_memo[mask] = best
	return best
