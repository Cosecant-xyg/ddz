extends RefCounted
## 房间成员与座位管理：只处理 seats / players / 模拟用户及成员查询。
## 牌局手牌、阶段、计分和网络会话均由 Room / GameServer 负责。

const Seats = preload("res://scripts/core/seats.gd")
const RoomPlayerQueries = preload("res://scripts/room/room_player_queries.gd")

## AI 随机昵称池：同一房间内不重复，耗尽后由编号兜底继续保证唯一。
const AI_NAME_POOL: Array = [
	"小满", "阿七", "星野", "糖豆", "晚风", "云朵", "南枝", "青禾",
	"月见", "栗子", "小鹿", "半夏", "知夏", "白桃", "轻舟", "葡萄",
	"可乐", "糯米", "松果", "星河", "听雨", "阿梨", "元宝", "豆包",
	"花卷", "团子", "小葵", "折耳", "橘子", "霜降", "夏至", "谷雨",
	"茶茶", "慢慢", "阿布", "小野", "眠眠", "米粒", "凉糕", "小舟",
	"灯灯", "桃桃", "阿圆", "年年", "朝朝", "暮暮", "鹿鸣", "风铃",
	"木木", "朵朵", "小雀", "苇苇", "阿卷", "小鱼", "柠檬", "北北",
	"月牙", "点点", "胖橘", "小满月", "青柠", "杏仁", "栗栗", "布丁",
	"咕咕", "小汤圆", "阿糖", "柚柚", "云片", "小豆", "七七", "小乔",
]


static func seat_of(room, player_id) -> int:
	return RoomPlayerQueries.seat_of(room.players, player_id)


static func player_count(room) -> int:
	return RoomPlayerQueries.player_count(room.seats)


static func connected_count(room) -> int:
	return RoomPlayerQueries.connected_count(room.players)


static func seat_player_name(room, seat) -> String:
	return RoomPlayerQueries.seat_player_name(room.seats, room.players, seat)


static func is_landlord_seat(room, seat: int) -> bool:
	return RoomPlayerQueries.is_landlord_seat(room.landlordSeats, seat)


static func farmer_seats(room) -> Array:
	return RoomPlayerQueries.farmer_seats(room.seats, room.landlordSeats)


## 规范化并写回地主席位列表；去重、排序，并同步兼容字段 landlordSeat。
static func set_landlord_seats(room, new_seats: Array) -> void:
	var unique: Array = []
	for seat in new_seats:
		if not unique.has(seat):
			unique.append(seat)
	unique.sort()
	room.landlordSeats = unique
	room.landlordSeat = unique[0] if unique.size() > 0 else null


static func add_simulated_users(room, level: String = "classic") -> int:
	var added := 0
	var seat := 0
	var used_names := _existing_names(room)
	var random := RandomNumberGenerator.new()
	random.randomize()
	var name_pool := AI_NAME_POOL.duplicate()
	_shuffle_names(name_pool, random)
	var next_pool_index := 0
	var fallback_serial := 0
	while seat < room.seats.size() and player_count(room) < int(room.mode_of()["playerCount"]):
		if room.seats[seat] == null or room.seats[seat] == "":
			room.botSerial += 1
			var name := ""
			while name.is_empty():
				if next_pool_index < name_pool.size():
					var candidate := str(name_pool[next_pool_index])
					next_pool_index += 1
					if not used_names.has(candidate):
						name = candidate
				else:
					fallback_serial += 1
					var candidate := "牌友AI·%d" % fallback_serial
					if not used_names.has(candidate):
						name = candidate
			used_names[name] = true
			var id := "bot-%s-%d" % [room.code, room.botSerial]
			room.seats[seat] = id
			room.players[id] = {
				"id": id,
				"name": name,
				"seat": seat,
				"connected": true,
				"ready": true,
				"isBot": true,
				"isDemonPrincess": false,
				"aiLevel": level,
				"score": room.INITIAL_SCORE,
				"charm": 0,
				"beans": 0,
				"joinedAt": room.now_ms(),
			}
			room.push_history("%s 加入了房间" % name)
			added += 1
		seat += 1
	return added


static func _existing_names(room) -> Dictionary:
	var names := {}
	for player in room.players.values():
		if typeof(player) == TYPE_DICTIONARY:
			var name := str(player.get("name", "")).strip_edges()
			if not name.is_empty():
				names[name] = true
	return names


static func _shuffle_names(names: Array, random: RandomNumberGenerator) -> void:
	for index in range(names.size() - 1, 0, -1):
		var swap_index := random.randi_range(0, index)
		var temporary = names[index]
		names[index] = names[swap_index]
		names[swap_index] = temporary
