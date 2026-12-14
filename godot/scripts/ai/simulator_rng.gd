extends RefCounted
## 模拟器随机数：与网页版 mulberry32 保持一致的固定种子序列。


class Rng:
	extends RefCounted

	var state: int

	func _init(seed_value: int) -> void:
		state = seed_value & 0xFFFFFFFF
		if state == 0:
			state = 0x9e3779b9

	func next() -> float:
		state = (state + 0x6d2b79f5) & 0xFFFFFFFF
		var t: int = state
		t = _imul(t ^ (t >> 15), t | 1)
		t = (t ^ ((t + _imul(t ^ (t >> 7), t | 61)) & 0xFFFFFFFF)) & 0xFFFFFFFF
		return float((t ^ (t >> 14)) & 0xFFFFFFFF) / 4294967296.0

	static func _imul(a: int, b: int) -> int:
		return ((a & 0xFFFFFFFF) * (b & 0xFFFFFFFF)) & 0xFFFFFFFF


static func make_rng(seed_value: int) -> Callable:
	var generator := Rng.new(seed_value)
	return func() -> float: return generator.next()


static func shuffle(cards: Array, rng: Callable) -> Array:
	var arr: Array = cards.duplicate()
	for i in range(arr.size() - 1, 0, -1):
		var j := int(floor(float(rng.call()) * float(i + 1)))
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
	return arr