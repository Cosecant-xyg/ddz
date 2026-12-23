extends RefCounted
## GitHub Release 更新元数据解析和文件校验，不负责覆盖正在运行的程序。

const REPOSITORY := "Cosecant-xyg/ddz"
const API_URL := "https://api.github.com/repos/%s/releases?per_page=20" % REPOSITORY
const WINDOWS_ASSET := "MFL-DDZ-windows-x86_64.zip"
const LINUX_ASSET := "MFL-DDZ-linux-x86_64.AppImage"
const CHECKSUM_ASSET_NAMES := ["SHA256SUMS.txt", "sha256sums.txt", "checksums.txt"]


static func current_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "0.0.0-dev"))


static func platform_asset_name(platform: String = OS.get_name()) -> String:
	if platform == "Windows":
		return WINDOWS_ASSET
	if platform == "Linux":
		return LINUX_ASSET
	if platform == "Android":
		return ""
	return ""


static func parse_release(body: PackedByteArray, platform: String = OS.get_name()) -> Dictionary:
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not (parsed is Dictionary or parsed is Array):
		return {"error": "GitHub 返回的 Release 数据格式不正确。"}
	var release: Dictionary = {}
	if parsed is Array:
		var fallback: Dictionary = {}
		for item in parsed:
			if not item is Dictionary or bool(item.get("draft", false)):
				continue
			if fallback.is_empty():
				fallback = item
			if not bool(item.get("prerelease", false)):
				release = item
				break
		if release.is_empty():
			release = fallback
	elif parsed is Dictionary:
		release = parsed
	if release.is_empty():
		return {"error": "这个 GitHub 仓库目前没有已发布的 Release。"}
	var tag := str(release.get("tag_name", "")).strip_edges()
	var version_label := tag
	var release_name := str(release.get("name", "")).strip_edges()
	if not _looks_like_version(tag) and _looks_like_version(release_name):
		version_label = release_name
	var asset_name := platform_asset_name(platform)
	if tag.is_empty():
		return {"error": "当前平台没有可用的发行包。"}
	if platform == "Android":
		return {
			"version": version_label,
			"release_url": str(release.get("html_url", "")),
			"asset_name": "",
			"asset_url": "",
			"asset_size": 0,
			"checksum_url": "",
			"expected_hash": "",
			"symbolic": true,
		}
	var asset: Dictionary = {}
	var checksum_asset: Dictionary = {}
	for item in release.get("assets", []):
		if not item is Dictionary:
			continue
		var candidate: Dictionary = item
		var name := str(candidate.get("name", ""))
		if name == asset_name:
			asset = candidate
		if name in CHECKSUM_ASSET_NAMES or name.to_lower().ends_with(".sha256"):
			checksum_asset = candidate
	if asset.is_empty():
		return {"error": "Release 缺少当前平台的 %s。" % asset_name}
	var digest := str(asset.get("digest", ""))
	if digest.begins_with("sha256:"):
		digest = digest.trim_prefix("sha256:").strip_edges().to_lower()
	if checksum_asset.is_empty() and digest.length() != 64:
		return {"error": "Release 缺少 SHA-256 校验信息。"}
	return {
		"version": version_label,
		"release_url": str(release.get("html_url", "")),
		"asset_name": asset_name,
		"asset_url": str(asset.get("browser_download_url", "")),
		"asset_size": int(asset.get("size", 0)),
		"checksum_url": str(checksum_asset.get("browser_download_url", "")),
		"expected_hash": digest,
	}


static func is_newer(latest: String, current: String) -> bool:
	if current.strip_edges().is_empty():
		return true
	var latest_numbers := _version_numbers(latest)
	var current_numbers := _version_numbers(current)
	for index in range(maxi(latest_numbers.size(), current_numbers.size())):
		var latest_value := int(latest_numbers[index]) if index < latest_numbers.size() else 0
		var current_value := int(current_numbers[index]) if index < current_numbers.size() else 0
		if latest_value != current_value:
			return latest_value > current_value
	return current.to_lower().contains("dev") and not latest.to_lower().contains("dev")


static func expected_hash(checksum_text: String, asset_name: String) -> String:
	for raw_line in checksum_text.split("\n"):
		var line := str(raw_line).strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var pieces := line.split(" ", false)
		if pieces.size() < 2:
			pieces = line.split("\t", false)
		if pieces.size() < 2:
			continue
		var hash := str(pieces[0]).strip_edges().to_lower()
		var name := str(pieces[pieces.size() - 1]).strip_edges()
		if name.begins_with("*"):
			name = name.substr(1)
		if (name == asset_name or name.ends_with("/" + asset_name)) and hash.length() == 64:
			return hash
	return ""


static func verify_sha256(path: String, expected: String) -> bool:
	var actual := FileAccess.get_sha256(path).to_lower()
	return not actual.is_empty() and actual == expected.strip_edges().to_lower()


static func _version_numbers(value: String) -> Array[int]:
	var clean := value.strip_edges().trim_prefix("v")
	clean = clean.split("-", false)[0]
	var numbers: Array[int] = []
	for part in clean.split("."):
		var digits := ""
		for character in str(part):
			if character >= "0" and character <= "9":
				digits += character
			else:
				break
		numbers.append(int(digits) if not digits.is_empty() else 0)
	return numbers


static func _looks_like_version(value: String) -> bool:
	var regex := RegEx.new()
	regex.compile("^v?[0-9]+\\.[0-9]+(?:\\.[0-9]+)?")
	return regex.search(value.strip_edges()) != null
