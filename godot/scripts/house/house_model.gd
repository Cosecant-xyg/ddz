extends RefCounted
## 可扩展牌室数据模型。成员数量不设固定上限，牌局模式另行限制参与人数。

const HouseCrypto = preload("res://scripts/house/house_crypto.gd")
const SCHEMA_VERSION := 1


static func create_house(name: String, owner_account_id: String, owner_display_name: String, owner_public_key: String = "") -> Dictionary:
	var now := Time.get_unix_time_from_system()
	var member := _member(owner_account_id, owner_display_name, owner_public_key, "owner", now)
	return {
		"schemaVersion": SCHEMA_VERSION,
		"houseId": HouseCrypto.random_id("house"),
		"name": name.strip_edges().substr(0, 80),
		"createdAt": now,
		"updatedAt": now,
		"maxMembers": 0,
		"ownerAccountId": owner_account_id,
		"members": [member],
		"invites": [],
		"confirmedMatches": [],
		"pendingMatches": [],
		"settings": {"recordMultiplayerMatches": true},
	}


static func set_member_limit(house: Dictionary, limit: int) -> Dictionary:
	house["maxMembers"] = maxi(0, limit)
	house["updatedAt"] = Time.get_unix_time_from_system()
	return house


static func create_invite(house: Dictionary, issuer_account_id: String, uses: int = 1, expires_at: int = 0) -> Dictionary:
	if not is_owner(house, issuer_account_id):
		return {"ok": false, "error": "只有牌室所有者可以创建邀请。"}
	var invite := {
		"inviteId": HouseCrypto.random_id("invite", 12),
		"code": HouseCrypto.random_id("join", 10).replace("-", "").to_upper(),
		"createdBy": issuer_account_id,
		"createdAt": Time.get_unix_time_from_system(),
		"expiresAt": maxi(0, expires_at),
		"remainingUses": maxi(1, uses),
		"revoked": false,
	}
	house["invites"].append(invite)
	house["updatedAt"] = Time.get_unix_time_from_system()
	return {"ok": true, "invite": invite.duplicate(true)}


static func revoke_invite(house: Dictionary, invite_id: String, issuer_account_id: String) -> bool:
	if not is_owner(house, issuer_account_id):
		return false
	for invite in house.get("invites", []):
		if str(invite.get("inviteId", "")) == invite_id:
			invite["revoked"] = true
			house["updatedAt"] = Time.get_unix_time_from_system()
			return true
	return false


static func accept_invite(house: Dictionary, code: String, account_id: String, display_name: String, public_key: String = "") -> Dictionary:
	var normalized := code.strip_edges().to_upper()
	if member(house, account_id) != null:
		return {"ok": true, "member": member(house, account_id).duplicate(true), "alreadyMember": true}
	if int(house.get("maxMembers", 0)) > 0 and members(house).size() >= int(house["maxMembers"]):
		return {"ok": false, "error": "牌室成员数量已达到当前上限。"}
	for invite in house.get("invites", []):
		if str(invite.get("code", "")) != normalized or bool(invite.get("revoked", false)):
			continue
		var expires := int(invite.get("expiresAt", 0))
		if expires > 0 and Time.get_unix_time_from_system() > expires:
			return {"ok": false, "error": "邀请已过期。"}
		if int(invite.get("remainingUses", 0)) <= 0:
			return {"ok": false, "error": "邀请次数已用完。"}
		var joined := _member(account_id, display_name, public_key, "member", Time.get_unix_time_from_system())
		house["members"].append(joined)
		invite["remainingUses"] = int(invite["remainingUses"]) - 1
		house["updatedAt"] = Time.get_unix_time_from_system()
		return {"ok": true, "member": joined.duplicate(true), "alreadyMember": false}
	return {"ok": false, "error": "邀请无效。"}


static func remove_member(house: Dictionary, account_id: String, issuer_account_id: String) -> bool:
	if not is_owner(house, issuer_account_id) or account_id == str(house.get("ownerAccountId", "")):
		return false
	for index in house.get("members", []).size():
		if str(house["members"][index].get("accountId", "")) == account_id:
			house["members"].remove_at(index)
			house["updatedAt"] = Time.get_unix_time_from_system()
			return true
	return false


static func add_pending_match(house: Dictionary, match: Dictionary) -> Dictionary:
	var copy := match.duplicate(true)
	copy["status"] = "pending"
	copy["receivedAt"] = Time.get_unix_time_from_system()
	copy["matchId"] = str(copy.get("matchId", HouseCrypto.random_id("match")))
	house["pendingMatches"].append(copy)
	house["updatedAt"] = Time.get_unix_time_from_system()
	return copy


static func confirm_match(house: Dictionary, match_id: String, issuer_account_id: String) -> bool:
	if not is_owner(house, issuer_account_id):
		return false
	for index in house.get("pendingMatches", []).size():
		var pending_match: Dictionary = house["pendingMatches"][index]
		if str(pending_match.get("matchId", "")) != match_id:
			continue
		pending_match["status"] = "confirmed"
		house["confirmedMatches"].append(pending_match)
		house["pendingMatches"].remove_at(index)
		house["updatedAt"] = Time.get_unix_time_from_system()
		return true
	return false


static func member(house: Dictionary, account_id: String):
	for entry in house.get("members", []):
		if str(entry.get("accountId", "")) == account_id:
			return entry
	return null


static func members(house: Dictionary) -> Array:
	return house.get("members", []) as Array


static func is_owner(house: Dictionary, account_id: String) -> bool:
	return str(house.get("ownerAccountId", "")) == account_id


static func _member(account_id: String, display_name: String, public_key: String, role: String, joined_at: int) -> Dictionary:
	return {
		"accountId": account_id,
		"displayName": display_name.strip_edges().substr(0, 40),
		"publicKey": public_key,
		"role": role,
		"joinedAt": joined_at,
		"revoked": false,
		"devices": [],
	}
