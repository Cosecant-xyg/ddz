extends RefCounted
## 牌室对局审计基础。负责事件哈希链、参与者字段和结构完整性检查。

const HouseCrypto = preload("res://scripts/house/house_crypto.gd")


static func verify_record(record: Dictionary) -> Dictionary:
	var reasons: Array[String] = []
	var events: Array = record.get("events", [])
	var previous := ""
	for event in events:
		if not event is Dictionary:
			reasons.append("event 不是对象")
			continue
		var copy: Dictionary = event.duplicate(true)
		var actual: String = str(copy.get("hash", ""))
		copy.erase("hash")
		if str(event.get("previousHash", "")) != previous:
			reasons.append("事件哈希链断裂")
		var expected: String = HouseCrypto.canonical_digest(copy)
		if actual == "" or actual != expected:
			reasons.append("事件哈希不匹配")
		previous = actual
	var event_digest: String = str(record.get("eventDigest", ""))
	var calculated: String = HouseCrypto.canonical_digest(events)
	if event_digest != "" and event_digest != calculated:
		reasons.append("事件摘要不匹配")
	var players: Array = record.get("playerIds", [])
	var signatures: Dictionary = record.get("signatures", {})
	for player_id in players:
		if str(signatures.get(str(player_id), "")) == "":
			reasons.append("缺少参与者签名")
	var status: String = "verified" if reasons.is_empty() else "suspicious"
	return {"status": status, "reasons": reasons, "eventCount": events.size(), "eventRoot": previous, "checkedAt": Time.get_unix_time_from_system()}
