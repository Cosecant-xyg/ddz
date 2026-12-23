extends RefCounted
## 牌室身份与事件使用的轻量密码学辅助。
## 密码只保存 PBKDF2-HMAC-SHA256 派生结果，私钥和完整牌室加密容器在后续阶段接入系统密钥环。

const HASH_TYPE := HashingContext.HASH_SHA256
const PASSWORD_ROUNDS := 120000
const SALT_BYTES := 16


static func random_bytes(size: int) -> PackedByteArray:
	return Crypto.new().generate_random_bytes(size)


static func random_id(prefix: String, bytes: int = 16) -> String:
	return "%s-%s" % [prefix, random_bytes(bytes).hex_encode()]


static func password_record(password: String, salt: PackedByteArray = PackedByteArray()) -> Dictionary:
	var actual_salt := salt if not salt.is_empty() else random_bytes(SALT_BYTES)
	return {
		"algorithm": "pbkdf2-hmac-sha256",
		"rounds": PASSWORD_ROUNDS,
		"salt": actual_salt.hex_encode(),
		"digest": _pbkdf2(password.to_utf8_buffer(), actual_salt, PASSWORD_ROUNDS).hex_encode(),
	}


static func verify_password(password: String, record: Dictionary) -> bool:
	if str(record.get("algorithm", "")) != "pbkdf2-hmac-sha256":
		return false
	var salt := _decode_hex(str(record.get("salt", "")))
	if salt.is_empty():
		return false
	var rounds := int(record.get("rounds", 0))
	if rounds < 10000 or rounds > 1000000:
		return false
	var expected := str(record.get("digest", "")).to_lower()
	var actual := _pbkdf2(password.to_utf8_buffer(), salt, rounds).hex_encode()
	return actual.length() == expected.length() and Crypto.new().constant_time_compare(actual.to_utf8_buffer(), expected.to_utf8_buffer())


static func digest_bytes(value: PackedByteArray) -> String:
	var context := HashingContext.new()
	context.start(HASH_TYPE)
	context.update(value)
	return context.finish().hex_encode()


static func hmac_sha256(secret: PackedByteArray, message: PackedByteArray) -> PackedByteArray:
	return Crypto.new().hmac_digest(HASH_TYPE, secret, message)


static func decode_hex(value: String) -> PackedByteArray:
	return _decode_hex(value)


static func canonical_digest(value: Variant) -> String:
	return digest_bytes(JSON.stringify(value, "", false, true).to_utf8_buffer())


static func _pbkdf2(password: PackedByteArray, salt: PackedByteArray, rounds: int) -> PackedByteArray:
	var crypto := Crypto.new()
	var block := salt + PackedByteArray([0, 0, 0, 1])
	var value := crypto.hmac_digest(HASH_TYPE, password, block)
	var result := value.duplicate()
	for _index in range(1, rounds):
		value = crypto.hmac_digest(HASH_TYPE, password, value)
		for byte_index in value.size():
			result[byte_index] ^= value[byte_index]
	return result


static func _decode_hex(value: String) -> PackedByteArray:
	if value.length() % 2 != 0:
		return PackedByteArray()
	var output := PackedByteArray()
	for index in range(0, value.length(), 2):
		var byte_text := value.substr(index, 2)
		if not byte_text.is_valid_hex_number():
			return PackedByteArray()
		output.append(byte_text.hex_to_int())
	return output
