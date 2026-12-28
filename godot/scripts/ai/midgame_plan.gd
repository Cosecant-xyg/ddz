extends RefCounted
## 中盘按点数估算手数。先尝试两组连续牌，再把余下的单、对分给三张、飞机和多星炸。
## 代价单位为 1/12 手，未能带掉的低单额外占 4，使用整炸带牌额外占 5。

const TURN := 12
const MIN_RUN := [0, 5, 3, 2]  # 索引为每个点数的张数。


## x 为最少估计手数，y 为含散单和用炸成本的最低分。两个最优拆法可以不同。
static func estimate(counts: Array) -> Vector2i:
	return _search(counts.duplicate(), 2, 0, 0)


static func _search(counts: Array, depth: int, first_plane: int, second_plane: int) -> Vector2i:
	var best := _tail(counts, first_plane, second_plane)
	if depth == 0 or best.x <= 1:
		return best
	for width in range(3, 0, -1):
		var minimum: int = MIN_RUN[width]
		var start := 3
		while start <= 15 - minimum:
			var end := start
			while end <= 14 and counts[end] >= width and counts[end] < 4:
				end += 1
			if end - start >= minimum:
				for rank in range(start, end):
					counts[rank] -= width
				var plane := end - start if width == 3 else 0
				var rest := _search(counts, depth - 1, plane, first_plane)
				best.x = mini(best.x, 1 + rest.x)
				best.y = mini(best.y, TURN + rest.y)
				for rank in range(start, end):
					counts[rank] += width
			start = end + 1
	return best


static func _tail(counts: Array, first: int, second: int) -> Vector2i:
	var singles := 0
	var low := 0
	var pairs := 0
	var triples := 0
	var bombs := 0
	for rank in range(3, 16):
		match counts[rank]:
			0: continue
			1:
				singles += 1
				if rank <= 13:
					low += 1
			2: pairs += 1
			3: triples += 1
			_: bombs += 1
	var jokers: int = counts[16] + counts[17]
	if jokers == 1:
		singles += 1
	var fixed := triples + bombs + int(jokers > 1)
	var ungrouped := fixed + singles + pairs
	var best := Vector2i(ungrouped, TURN * ungrouped + 4 * low)
	# 每架飞机须带齐同一类副牌。炸弹可以保留，也可以带两单或两对。
	var options := [Vector2i.ZERO]
	for length in [first, second]:
		if length == 0:
			continue
		for index in options.size():
			var wing: Vector2i = options[index]
			if wing.x + length <= singles:
				options.append(wing + Vector2i(length, 0))
			if wing.y + length <= pairs:
				options.append(wing + Vector2i(0, length))
	for wing in options:
		var remaining: int = singles + pairs - wing.x - wing.y
		var max_single := mini(bombs, (singles - wing.x) / 2)
		var usable := mini(bombs, max_single + (pairs - wing.y) / 2)
		for used in usable + 1:
			var moves := fixed + maxi(0, remaining - 2 * used - triples)
			var loose := maxi(0, low - wing.x - 2 * mini(used, max_single) - triples)
			best.x = mini(best.x, moves)
			best.y = mini(best.y, TURN * moves + 4 * loose + 5 * used)
	return best
