extends RefCounted
## 计分榜纯模型：汇总归档对局与房间玩家，计算胜率、累计分和单局分数变化。

const Util = preload("res://scripts/core/util.gd")


static func archive_player_key(player: Dictionary) -> String:
	var player_id := str(player.get("id", ""))
	if player_id != "":
		return player_id
	var name := str(player.get("name", ""))
	if name != "":
		return "name:" + name
	return "seat:%s" % str(player.get("seat", -1))


static func scoreboard_players(archives: Array, room_players: Array) -> Array:
	var map: Dictionary = {}
	var order: Array = []
	for archive in archives:
		if typeof(archive) != TYPE_DICTIONARY:
			continue
		for player in archive.get("players", []):
			if typeof(player) != TYPE_DICTIONARY:
				continue
			var key := archive_player_key(player)
			if not map.has(key):
				order.append(key)
				map[key] = {
					"key": key, "id": player.get("id"), "name": str(player.get("name", "")),
					"seat": int(player.get("seat", 99)), "isBot": bool(player.get("isBot", false)),
					"wins": 0, "rounds": 0, "total": 0.0, "current": false,
				}
			var item: Dictionary = map[key]
			if str(player.get("name", "")) != "":
				item["name"] = str(player["name"])
			item["seat"] = int(player.get("seat", item["seat"]))
			item["isBot"] = bool(player.get("isBot", false))
			if Util.is_number(player.get("score")):
				item["total"] = float(player["score"])
	for player in room_players:
		if typeof(player) != TYPE_DICTIONARY or bool(player.get("empty", false)):
			continue
		var key := archive_player_key(player)
		if not map.has(key):
			order.append(key)
			map[key] = {
				"key": key, "id": player.get("id"), "name": str(player.get("name", "")),
				"seat": int(player.get("seat", 99)), "isBot": bool(player.get("isBot", false)),
				"wins": 0, "rounds": 0, "total": 0.0, "current": false,
			}
		var item: Dictionary = map[key]
		item["current"] = true
		item["seat"] = int(player.get("seat", item["seat"]))
		if Util.is_number(player.get("score")):
			item["total"] = float(player["score"])
	var result: Array = []
	for key in order:
		var item: Dictionary = map[key]
		for archive in archives:
			if typeof(archive) != TYPE_DICTIONARY:
				continue
			var entry = null
			for candidate in archive.get("players", []):
				if typeof(candidate) == TYPE_DICTIONARY and archive_player_key(candidate) == key:
					entry = candidate
					break
			if entry == null:
				continue
			item["rounds"] = int(item["rounds"]) + 1
			var camp := str(archive.get("winnerCamp", ""))
			var role := str(entry.get("role", ""))
			if (camp == "landlord" and role == "地主") or (camp == "farmer" and role == "农民"):
				item["wins"] = int(item["wins"]) + 1
		result.append(item)
	result.sort_custom(func(a, b) -> bool:
		if int(a["seat"]) != int(b["seat"]):
			return int(a["seat"]) < int(b["seat"])
		return str(a["name"]) < str(b["name"]))
	return result


static func archive_delta_for(archive: Dictionary, player: Dictionary) -> Variant:
	var direct = null
	for entry in archive.get("players", []):
		if typeof(entry) == TYPE_DICTIONARY and archive_player_key(entry) == str(player["key"]):
			direct = entry
			break
	if direct != null and Util.is_number(direct.get("roundDelta")):
		return direct["roundDelta"]
	var settlement = archive.get("settlement")
	if typeof(settlement) == TYPE_DICTIONARY:
		var player_ids: Array = settlement.get("playerIds", [])
		var deltas: Array = settlement.get("deltas", [])
		var player_id = player.get("id")
		if player_id != null:
			var index := player_ids.find(player_id)
			if index >= 0 and index < deltas.size():
				return deltas[index]
		if direct != null:
			var seat := int(direct.get("seat", -1))
			if seat >= 0 and seat < deltas.size() and Util.is_number(deltas[seat]):
				return deltas[seat]
	return null
