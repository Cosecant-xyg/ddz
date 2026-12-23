extends RefCounted
## 多人牌室对局的待确认记录。单人/AI 对局不会进入此模型。

const HouseCrypto = preload("res://scripts/house/house_crypto.gd")
const HouseScope = preload("res://scripts/house/house_scope.gd")


static func create(match_id: String, house_id: String, player_ids: Array, events: Array, signatures: Dictionary = {}, scope: String = HouseScope.HOUSE) -> Dictionary:
	var unique_players: Array = []
	for player_id in player_ids:
		var value := str(player_id)
		if value != "" and value not in unique_players:
			unique_players.append(value)
	var record := {
		"schemaVersion": 1,
		"matchId": match_id if match_id != "" else HouseCrypto.random_id("match"),
		"houseId": house_id,
		"scope": scope,
		"playerIds": unique_players,
		"events": events.duplicate(true),
		"signatures": signatures.duplicate(true),
		"eventDigest": HouseCrypto.canonical_digest(events),
		"status": "pending",
	}
	return record


static func is_multiplayer(record: Dictionary) -> bool:
	return record.get("playerIds", []).size() >= 2


static func can_enter_house(record: Dictionary) -> bool:
	return HouseScope.records_to_house(str(record.get("scope", "")), record.get("playerIds", []))


static func has_participant_signatures(record: Dictionary) -> bool:
	var signatures: Dictionary = record.get("signatures", {})
	for player_id in record.get("playerIds", []):
		if str(signatures.get(str(player_id), "")) == "":
			return false
	return not signatures.is_empty()


static func has_matching_digest(records: Array) -> bool:
	if records.is_empty():
		return false
	var digest := str(records[0].get("eventDigest", ""))
	if digest == "":
		return false
	for record in records:
		if str(record.get("eventDigest", "")) != digest:
			return false
	return true
