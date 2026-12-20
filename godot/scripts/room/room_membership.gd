extends RefCounted
## 房间成员与座位管理：只处理 seats / players / 模拟用户及成员查询。
## 牌局手牌、阶段、计分和网络会话均由 Room / GameServer 负责。

const Seats = preload("res://scripts/core/seats.gd")
const RoomPlayerQueries = preload("res://scripts/room/room_player_queries.gd")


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
	while seat < room.seats.size() and player_count(room) < int(room.mode_of()["playerCount"]):
		if room.seats[seat] == null or room.seats[seat] == "":
			room.botSerial += 1
			var name := ("战术AI·%d" if level == "advanced" else "经典AI·%d") % room.botSerial
			var id := "bot-%s-%d" % [room.code, room.botSerial]
			room.seats[seat] = id
			room.players[id] = {
				"id": id,
				"name": name,
				"seat": seat,
				"connected": true,
				"ready": true,
				"isBot": true,
				"aiLevel": level,
				"score": room.INITIAL_SCORE,
				"joinedAt": room.now_ms(),
			}
			room.push_history("%s 加入了房间" % name)
			added += 1
		seat += 1
	return added
