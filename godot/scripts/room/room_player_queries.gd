extends RefCounted
## 房间成员查询：只读 seats / players，不修改牌局或连接状态。


static func seat_of(players: Dictionary, player_id) -> int:
	var player = players.get(player_id)
	return int(player["seat"]) if player != null else -1


static func player_count(seats: Array) -> int:
	var total := 0
	for player_id in seats:
		if player_id != null and player_id != "":
			total += 1
	return total


static func connected_count(players: Dictionary) -> int:
	var total := 0
	for player in players.values():
		if player.get("connected", false):
			total += 1
	return total


static func seat_player_name(seats: Array, players: Dictionary, seat) -> String:
	if seat == null or typeof(seat) != TYPE_INT or seat < 0 or seat >= seats.size():
		return "空位"
	var player_id = seats[seat]
	if player_id == null or player_id == "":
		return "空位"
	var player = players.get(player_id)
	return str(player["name"]) if player != null else "空位"


static func is_landlord_seat(landlord_seats: Array, seat: int) -> bool:
	return landlord_seats.has(seat)


static func farmer_seats(seats: Array, landlord_seats: Array) -> Array:
	var result: Array = []
	for seat in seats.size():
		if not is_landlord_seat(landlord_seats, seat):
			result.append(seat)
	return result
