extends RefCounted
## 仿照 PerfectDou 的剩余手数特征。只拆自己的牌，对生成器给出的牌组做最少手数规划。
## 手牌不超过 10 张，每个点数用 4 位计数。固定先拆最小点数，避免重复搜索出牌顺序。
const Movegen = preload("res://scripts/ai/movegen.gd")

var _full: int
var _by_rank := {}
var _memo := { 0: 0 }


func _init(hand: Array) -> void:
	_full = _mask(hand)
	var seen := {}
	for move in Movegen.generate_moves(hand):
		var group := _mask(move.cards)
		if seen.has(group):
			continue
		seen[group] = true
		var first := _first(group)
		if not _by_rank.has(first):
			_by_rank[first] = []
		_by_rank[first].append(group)


static func _mask(cards: Array) -> int:
	var mask := 0
	for card in cards:
		mask += 1 << ((int(card.rank) - 3) * 4)
	return mask


static func _first(mask: int) -> int:
	var shift := 0
	while ((mask >> shift) & 15) == 0:
		shift += 4
	return shift


func after(cards: Array) -> int:
	return _steps(_full - _mask(cards))


func _steps(mask: int) -> int:
	if _memo.has(mask):
		return _memo[mask]
	var shift := _first(mask)
	var best := 11
	for group in _by_rank[shift]:
		if group == mask:
			best = 1
			break
		var part: int = group >> shift
		var available := mask >> shift
		while part != 0 and (part & 15) <= (available & 15):
			part >>= 4
			available >>= 4
		if part == 0:
			best = mini(best, 1 + _steps(mask - group))
	_memo[mask] = best
	return best
