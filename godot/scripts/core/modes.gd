extends RefCounted
## 游戏模式与测试模式配置。
## 对应网页版 server.js 的 GAME_MODES / getModeConfig / landlordGroupSizeFor / normalizeTestConfig / victoryNeeds。

const Util = preload("res://scripts/core/util.gd")

const GAME_MODES: Dictionary = {
	"classic3": {
		"id": "classic3",
		"name": "经典 3 人",
		"playerCount": 3,
		"deckCount": 1,
		"landlordSlots": 1,
		"farmerHandCount": 17,
		"landlordGroupSize": 3,
		"markerFlow": false,
	},
	"four2": {
		"id": "four2",
		"name": "4 人 · 2 副牌 · 2 地主",
		"playerCount": 4,
		"deckCount": 2,
		"landlordSlots": 2,
		"farmerHandCount": 25,
		"landlordGroupSize": 4,
		"markerFlow": true,
	},
	"five2": {
		"id": "five2",
		"name": "5 人 · 2 副牌",
		"playerCount": 5,
		"deckCount": 2,
		"landlordSlots": 2,
		"farmerHandCount": 20,
		"landlordGroupSize": 4,
		"markerFlow": true,
	},
	"eight3": {
		"id": "eight3",
		"name": "8 人 · 3 副牌 · 3 地主",
		"playerCount": 8,
		"deckCount": 3,
		"landlordSlots": 3,
		"farmerHandCount": 18,
		"landlordGroupSize": 6,
		"landlordGroupSizes": [6, 6, 6],
		"markerFlow": true,
	},
	"nine4": {
		"id": "nine4",
		"name": "9 人 · 4 副牌 · 3 地主",
		"playerCount": 9,
		"deckCount": 4,
		"landlordSlots": 3,
		"farmerHandCount": 22,
		"landlordGroupSize": 6,
		"landlordGroupSizes": [6, 6, 6],
		"markerFlow": true,
	},
	"ten4": {
		"id": "ten4",
		"name": "10 人 · 4 副牌 · 4 地主",
		"playerCount": 10,
		"deckCount": 4,
		"landlordSlots": 4,
		"farmerHandCount": 20,
		"landlordGroupSize": 4,
		"landlordGroupSizes": [4, 4, 4, 4],
		"markerFlow": true,
	},
	"eleven5": {
		"id": "eleven5",
		"name": "11 人 · 5 副牌 · 4 地主",
		"playerCount": 11,
		"deckCount": 5,
		"landlordSlots": 4,
		"farmerHandCount": 23,
		"landlordGroupSize": 5,
		"landlordGroupSizes": [5, 4, 4, 4],
		"markerFlow": true,
	},
	"seven3": {
		"id": "seven3",
		"name": "7 人 · 3 副牌 · 3 地主",
		"playerCount": 7,
		"deckCount": 3,
		"landlordSlots": 3,
		"farmerHandCount": 22,
		"landlordGroupSize": 3,
		"landlordGroupSizes": [3, 3, 2],
		"markerFlow": true,
	},
	"six3": {
		"id": "six3",
		"name": "6 人 · 3 副牌",
		"playerCount": 6,
		"deckCount": 3,
		"landlordSlots": 2,
		# 正式标准局面：农民 26 张、2 组地主牌各 3 张（地主 29 张）。
		"farmerHandCount": 26,
		"landlordGroupSize": 3,
		"markerFlow": true,
	},
	"twelve6": {
		"id": "twelve6",
		"name": "12 人 · 6 副牌 · 4 地主",
		"playerCount": 12,
		"deckCount": 6,
		"landlordSlots": 4,
		# 平衡性调整：农民 25→26 张，4 组地主牌 6→3 张（地主 29 张）。
		# 324 张 = 12×26 + 4×3；地主/农民胜利条件保持默认 2 个名额 / 4 人。
		"farmerHandCount": 26,
		"landlordGroupSize": 3,
		"markerFlow": true,
	},
	"six2": {
		"id": "six2",
		"name": "6 人 · 2 副牌",
		"playerCount": 6,
		"deckCount": 2,
		"landlordSlots": 2,
		"farmerHandCount": 17,
		"landlordGroupSize": 3,
		"markerFlow": true,
	},
	"six3test": {
		"id": "six3test",
		"name": "6人·3副·2地主（测试模式）",
		"playerCount": 6,
		"deckCount": 3,
		"landlordSlots": 2,
		"farmerHandCount": 25,
		"landlordGroupSize": 6,
		"markerFlow": true,
		"testMode": true,
	},
}

const PUBLIC_MODE_IDS: Array = [
	"classic3",
	"four2",
	"five2",
	"six3",
	"seven3",
	"eight3",
	"nine4",
	"ten4",
	"eleven5",
	"twelve6",
]


# 测试模式可调项：农民手牌（必须能整除地主牌池）、地主胜场所需名额、农民胜场所需人数、地主牌是否可见。
const TEST_FARMER_HANDS: Array = [23, 24, 25, 26]
const TEST_LANDLORD_WIN_NEEDS: Array = [1, 2]
const TEST_FARMER_WIN_NEEDS: Array = [2, 3]
const DEFAULT_TEST_CONFIG: Dictionary = {
	"farmerHandCount": 25,
	"landlordWinNeed": 1,
	"farmerWinNeed": "auto",
	"landlordCardsVisible": true,
}


static func get_mode_config(mode_id) -> Dictionary:
	if mode_id != null and GAME_MODES.has(mode_id):
		return GAME_MODES[mode_id]
	return GAME_MODES["classic3"]


static func public_mode_ids() -> Array:
	return PUBLIC_MODE_IDS.duplicate()


## 返回配置自身可验证的结构错误；测试和创建房间前都应保持为空。
static func validation_errors(mode: Dictionary) -> Array:
	var errors: Array = []
	var player_count := int(mode.get("playerCount", 0))
	var deck_count := int(mode.get("deckCount", 0))
	var landlord_slots := int(mode.get("landlordSlots", 0))
	var farmer_hand_count := int(mode.get("farmerHandCount", 0))
	var group_sizes := landlord_group_sizes_for(mode)
	if player_count < 3 or player_count > 12:
		errors.append("人数必须在 3~12 人之间")
	if deck_count < 1:
		errors.append("牌副数必须大于 0")
	if landlord_slots < 1 or landlord_slots > player_count:
		errors.append("地主名额必须在 1~人数之间")
	if farmer_hand_count < 1:
		errors.append("农民手牌必须大于 0")
	if group_sizes.size() != landlord_slots:
		errors.append("地主牌组数量必须等于地主名额")
	for size in group_sizes:
		if int(size) < 1:
			errors.append("地主牌组必须至少 1 张")
			break
	var dealt := player_count * farmer_hand_count
	for size in group_sizes:
		dealt += int(size)
	if dealt != 54 * deck_count:
		errors.append("发牌总数必须等于牌堆总数")
	return errors


## 返回地主牌组大小。旧模式只有标量，新模板可通过数组使用不等长牌组。
static func landlord_group_sizes_for(mode: Dictionary) -> Array:
	var configured = mode.get("landlordGroupSizes")
	if configured is Array and not configured.is_empty():
		var result: Array = []
		for size in configured:
			result.append(int(size))
		return result
	var result: Array = []
	for _index in int(mode.get("landlordSlots", 0)):
		result.append(int(mode.get("landlordGroupSize", 0)))
	return result


static func landlord_group_size_for(mode: Dictionary, farmer_hand_count: int):
	var pool := 54 * int(mode["deckCount"]) - int(mode["playerCount"]) * farmer_hand_count
	if pool <= 0 or pool % int(mode["landlordSlots"]) != 0:
		return null
	var size := pool / int(mode["landlordSlots"])
	return size if size >= 1 else null


## 返回 { "error": String 或 null, "config": Dictionary }
static func normalize_test_config(input: Dictionary, mode: Dictionary) -> Dictionary:
	var farmer_hand_count = _to_int(input.get("farmerHandCount"))
	if not TEST_FARMER_HANDS.has(farmer_hand_count):
		return { "error": "农民手牌数只能是 %s 张" % "/".join(TEST_FARMER_HANDS.map(func(v): return str(v))), "config": {} }
	var landlord_group_size = landlord_group_size_for(mode, farmer_hand_count)
	if landlord_group_size == null:
		return { "error": "农民手牌 %d 张无法均匀分配地主牌" % farmer_hand_count, "config": {} }
	var landlord_win_need = _to_int(input.get("landlordWinNeed"))
	if not TEST_LANDLORD_WIN_NEEDS.has(landlord_win_need):
		return { "error": "地主胜利条件只能是 1 或 2 个名额", "config": {} }
	var raw_farmer_win_need = input.get("farmerWinNeed")
	var farmer_win_need
	if raw_farmer_win_need == null or (typeof(raw_farmer_win_need) == TYPE_STRING and raw_farmer_win_need == "auto"):
		farmer_win_need = "auto"
	else:
		farmer_win_need = _to_int(raw_farmer_win_need)
		if not TEST_FARMER_WIN_NEEDS.has(farmer_win_need):
			return { "error": "农民胜利条件只能是自动、2 人或 3 人", "config": {} }
	return {
		"error": null,
		"config": {
			"farmerHandCount": farmer_hand_count,
			"landlordWinNeed": landlord_win_need,
			"farmerWinNeed": farmer_win_need,
			"landlordCardsVisible": input.get("landlordCardsVisible") != false,
		},
	}


static func victory_needs(mode: Dictionary, total_markers: int, farmer_count: int) -> Dictionary:
	var landlord_win_need = mode.get("landlordWinNeed")
	if not (Util.is_number(landlord_win_need) and landlord_win_need > 0):
		landlord_win_need = ceili(float(total_markers) / 2.0)
	var farmer_win_need = mode.get("farmerWinNeed")
	if not (Util.is_number(farmer_win_need) and farmer_win_need > 0):
		farmer_win_need = ceili(float(farmer_count) / 2.0)
	return { "landlordWinNeed": landlord_win_need, "farmerWinNeed": farmer_win_need }


static func test_config_summary(config: Dictionary) -> String:
	var farmer_win := "自动（普通 2 / 独龙 3）" if config.get("farmerWinNeed") == "auto" else "%d 人" % int(config.get("farmerWinNeed"))
	return "农民 %d 张；地主需 %d 个名额；农民需 %s；地主牌%s" % [
		int(config.get("farmerHandCount")),
		int(config.get("landlordWinNeed")),
		farmer_win,
		"可见" if config.get("landlordCardsVisible") else "隐藏",
	]


static func _to_int(value):
	if typeof(value) == TYPE_INT:
		return value
	if typeof(value) == TYPE_FLOAT:
		return int(value)
	if typeof(value) == TYPE_STRING and value.is_valid_int():
		return int(value)
	return null
