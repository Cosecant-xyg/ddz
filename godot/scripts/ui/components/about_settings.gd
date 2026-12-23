extends VBoxContainer
## 关于页和 GitHub Release 更新检查。

const UpdateChecker = preload("res://scripts/ui/update_checker.gd")
const MAX_UPDATE_BYTES := 256 * 1024 * 1024

@onready var _version_label: Label = %VersionLabel
@onready var _check_button: Button = %CheckUpdatesButton
@onready var _open_link_button: LinkButton = %OpenGitHubButton
@onready var _status_label: Label = %UpdateStatusLabel
@onready var _progress: ProgressBar = %UpdateProgress

var _api_request: HTTPRequest
var _checksum_request: HTTPRequest
var _asset_request: HTTPRequest
var _release: Dictionary = {}
var _download_path := ""


func _ready() -> void:
	_version_label.text = "当前版本 %s" % UpdateChecker.current_version()
	_open_link_button.pressed.connect(func() -> void: OS.shell_open("https://github.com/%s" % UpdateChecker.REPOSITORY))
	_check_button.pressed.connect(_check_updates)
	_progress.visible = false
	_api_request = _make_request(_on_release_completed)
	_checksum_request = _make_request(_on_checksum_completed)
	_asset_request = _make_request(_on_asset_completed)


func _make_request(callback: Callable) -> HTTPRequest:
	var request := HTTPRequest.new()
	request.timeout = 20.0
	request.use_threads = true
	request.request_completed.connect(callback)
	add_child(request)
	return request


func _check_updates() -> void:
	if _api_request.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	_check_button.disabled = true
	_open_link_button.disabled = true
	_progress.visible = false
	_status_label.text = "正在检查 GitHub Release……"
	var error := _api_request.request(UpdateChecker.API_URL, [
		"Accept: application/vnd.github+json",
		"User-Agent: MFL-DDZ-Update-Checker",
	])
	if error != OK:
		_finish_with_error("无法连接 GitHub：%s" % error_string(error))


func _on_release_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if response_code == 404:
		_finish_with_error("这个 GitHub 仓库目前还没有已发布的 Release。")
		return
	if response_code == 403:
		_finish_with_error("GitHub API 暂时限制了请求，请稍后再试。")
		return
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		_finish_with_error("GitHub Release 检查失败（HTTP %d）。" % response_code)
		return
	var parsed := UpdateChecker.parse_release(body)
	if parsed.has("error"):
		_finish_with_error(str(parsed["error"]))
		return
	_release = parsed
	var latest := str(_release.get("version", ""))
	if not UpdateChecker.is_newer(latest, UpdateChecker.current_version()):
		_status_label.text = "当前已是最新版本（%s）。" % latest
		_check_button.disabled = false
		_open_link_button.disabled = false
		return
	if bool(_release.get("symbolic", false)):
		_status_label.text = "发现 %s。Android 版本请打开 Release 页面手动下载安装。" % latest
		_open_link_button.disabled = false
		_check_button.disabled = false
		OS.shell_open(str(_release.get("release_url", "https://github.com/%s/releases" % UpdateChecker.REPOSITORY)))
		return
	if not str(_release.get("expected_hash", "")).is_empty():
		_status_label.text = "发现 %s，正在使用 Release 的 SHA-256 下载……" % latest
		_start_asset_download(str(_release.get("expected_hash", "")))
		return
	_status_label.text = "发现 %s，正在下载校验清单……" % latest
	var error := _checksum_request.request(str(_release.get("checksum_url", "")), [
		"Accept: text/plain",
		"User-Agent: MFL-DDZ-Update-Checker",
	])
	if error != OK:
		_finish_with_error("无法下载 SHA256SUMS.txt：%s" % error_string(error))


func _on_checksum_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		_finish_with_error("SHA256SUMS.txt 下载失败（HTTP %d）。" % response_code)
		return
	var expected := UpdateChecker.expected_hash(body.get_string_from_utf8(), str(_release.get("asset_name", "")))
	if expected.is_empty():
		_finish_with_error("校验清单中没有当前平台安装包的 SHA-256。")
		return
	_release["expected_hash"] = expected
	_start_asset_download(expected)


func _start_asset_download(expected: String) -> void:
	_release["expected_hash"] = expected
	var size := int(_release.get("asset_size", 0))
	if size <= 0 or size > MAX_UPDATE_BYTES:
		_finish_with_error("更新包大小不符合限制。")
		return
	var directory := ProjectSettings.globalize_path("user://mfl_updates")
	DirAccess.make_dir_recursive_absolute(directory)
	_download_path = directory.path_join(str(_release.get("asset_name", "")) + ".download")
	_asset_request.download_file = _download_path
	_progress.visible = true
	_progress.value = 0.0
	_status_label.text = "正在下载 %s……" % _release.get("asset_name", "")
	var error := _asset_request.request(str(_release.get("asset_url", "")), [
		"Accept: application/octet-stream",
		"User-Agent: MFL-DDZ-Update-Checker",
	])
	if error != OK:
		_finish_with_error("更新包下载失败：%s" % error_string(error))


func _on_asset_completed(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	_progress.visible = false
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		_finish_with_error("更新包下载失败（HTTP %d）。" % response_code)
		return
	if not FileAccess.file_exists(_download_path):
		_finish_with_error("更新包没有成功写入本地。")
		return
	if not UpdateChecker.verify_sha256(_download_path, str(_release.get("expected_hash", ""))):
		DirAccess.remove_absolute(_download_path)
		_finish_with_error("SHA-256 校验失败，已删除未验证的文件。")
		return
	var update_file := FileAccess.open(_download_path, FileAccess.READ)
	var size := update_file.get_length() if update_file != null else 0
	if update_file != null:
		update_file.close()
	if size <= 0 or size > MAX_UPDATE_BYTES:
		DirAccess.remove_absolute(_download_path)
		_finish_with_error("校验后的更新包大小不符合限制。")
		return
	_status_label.text = "更新包已下载并通过 SHA-256 校验，已暂存于 %s。请关闭游戏后替换安装包，再重新启动。" % _download_path
	_check_button.disabled = false
	_open_link_button.disabled = false


func _finish_with_error(message: String) -> void:
	_progress.visible = false
	_status_label.text = message
	_check_button.disabled = false
	_open_link_button.disabled = false
