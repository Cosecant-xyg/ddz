extends RefCounted
## 出牌语音纯逻辑模型测试：保证牌型映射、去重签名和文本解释稳定。

const PlayVoiceModel = preload("res://scripts/ui/play_voice_model.gd")
const AudioSettingsStore = preload("res://scripts/ui/audio_settings_store.gd")
const VOICE_DIR := "res://audio/voice/"


static func title() -> String:
	return "出牌语音模型"


static func run(t) -> bool:
	var start := {
		"round": 1,
		"lastPlaySeat": 0,
		"currentCombo": {
			"type": "attachment", "key": "attach:3:pair:3", "bombKind": "",
			"label": "三带二", "mainRank": 3, "n": 3, "m": 1,
			"attachType": "pair", "cardCount": 5,
		},
		"currentCards": [
			{ "id": "c-3-1" }, { "id": "c-3-2" }, { "id": "c-3-3" },
			{ "id": "c-4-1" }, { "id": "c-4-2" },
		],
	}
	_assert(t, PlayVoiceModel.clip_plan(start) == ["attach_3_pair"], "三带二映射为“三带二”语音")
	_assert(t, PlayVoiceModel.announcement_text(start) == "三带二", "三带二文本为“三带二”")
	_assert(t, not PlayVoiceModel.play_signature(start).is_empty(), "出牌状态生成去重签名")

	var bomb := {
		"round": 1,
		"lastPlaySeat": 1,
		"currentCombo": {
			"type": "bomb", "bombKind": "star", "key": "star:4:3",
			"label": "四星炸", "n": 4, "m": 0, "mainRank": 3, "cardCount": 4,
		},
		"currentCards": [
			{ "id": "c-3-1" }, { "id": "c-3-2" }, { "id": "c-3-3" }, { "id": "c-3-4" },
		],
	}
	_assert(t, PlayVoiceModel.clip_plan(bomb) == ["number_4", "rank_3", "bomb_cry"],
		"四星炸按“四个三，炸弹！”拆分为有序片段")
	_assert(t, PlayVoiceModel.announcement_text(bomb) == "四个三，炸弹！", "四星炸文本为“四个三，炸弹！”")

	var king_bomb := {
		"round": 1,
		"lastPlaySeat": 2,
		"currentCombo": {
			"type": "bomb", "bombKind": "king", "key": "king:3:2",
			"label": "三王炸", "m": 3, "n": 0, "mainRank": 17,
			"bigCount": 2, "smallCount": 1, "cardCount": 3,
		},
		"currentCards": [
			{ "id": "c-17-1" }, { "id": "c-17-2" }, { "id": "c-16-1" },
		],
	}
	_assert(t, PlayVoiceModel.clip_plan(king_bomb) == ["king_bomb_3"], "三王炸映射为“三王炸”")
	_assert(t, PlayVoiceModel.announcement_text(king_bomb) == "三王炸", "两大王一小王文本为“三王炸”")

	var same_round_other_seat := bomb.duplicate(true)
	same_round_other_seat["lastPlaySeat"] = 2
	_assert(t, PlayVoiceModel.play_signature(same_round_other_seat) != PlayVoiceModel.play_signature(bomb),
		"不同玩家出相同牌型仍生成不同语音签名")
	var same_state := bomb.duplicate(true)
	_assert(t, PlayVoiceModel.play_signature(same_state) == PlayVoiceModel.play_signature(bomb),
		"相同状态签名一致，便于重复广播去重")
	var pass_state := {
		"round": 1,
		"lastActionSeq": 7,
		"lastAction": { "seq": 7, "type": "pass", "seat": 1, "round": 1 },
		"currentCombo": null,
		"currentCards": [],
	}
	_assert(t, PlayVoiceModel.play_signature(pass_state) == "pass:1:7", "不要动作生成独立去重签名")
	_assert(t, PlayVoiceModel.clip_plan(pass_state) == ["pass"], "不要动作映射为“不要”语音")
	_assert(t, PlayVoiceModel.announcement_text(pass_state) == "不要", "不要动作文本为“不要”")

	var bid_pass := {
		"round": 1,
		"lastActionSeq": 8,
		"lastAction": { "seq": 8, "type": "bid", "seat": 0, "round": 1, "score": 0 },
		"currentCombo": null,
		"currentCards": [],
	}
	_assert(t, PlayVoiceModel.play_signature(bid_pass) == "bid:1:8:0", "不叫生成带分值的独立签名")
	_assert(t, PlayVoiceModel.clip_plan(bid_pass) == ["bid_pass"], "不叫映射为“不叫”语音")
	_assert(t, PlayVoiceModel.announcement_text(bid_pass) == "不叫", "不叫语音文本为“不叫”")
	var bid_three := {
		"round": 1,
		"lastActionSeq": 9,
		"lastAction": { "seq": 9, "type": "bid", "seat": 1, "round": 1, "score": 3 },
		"currentCombo": null,
		"currentCards": [],
	}
	_assert(t, PlayVoiceModel.play_signature(bid_three) == "bid:1:9:3", "三分生成带分值的独立签名")
	_assert(t, PlayVoiceModel.clip_plan(bid_three) == ["bid_3"], "三分映射为“三分”语音")
	_assert(t, PlayVoiceModel.announcement_text(bid_three) == "3分", "三分语音文本为“3分”")
	var double_card := {
		"round": 1,
		"lastActionSeq": 10,
		"lastAction": { "seq": 10, "type": "doubleCard", "seat": 2, "round": 1 },
		"currentCombo": null,
		"currentCards": [],
	}
	_assert(t, PlayVoiceModel.play_signature(double_card) == "doubleCard:1:10", "加倍动作生成独立去重签名")
	_assert(t, PlayVoiceModel.clip_plan(double_card) == ["double_card"], "加倍映射为“加倍”语音")
	_assert(t, PlayVoiceModel.announcement_text(double_card) == "加倍", "加倍语音文本为“加倍”")
	var open_hand := {
		"round": 1,
		"lastActionSeq": 11,
		"lastAction": { "seq": 11, "type": "openHand", "seat": 0, "round": 1 },
		"currentCombo": null,
		"currentCards": [],
	}
	_assert(t, PlayVoiceModel.play_signature(open_hand) == "openHand:1:11", "明牌动作生成独立去重签名")
	_assert(t, PlayVoiceModel.clip_plan(open_hand) == ["open_hand"], "明牌映射为“明牌”语音")
	_assert(t, PlayVoiceModel.announcement_text(open_hand) == "明牌", "明牌语音文本为“明牌”")
	_assert(t, PlayVoiceModel.clip_plan({ "currentCombo": { "type": "single", "cardCount": 1 } }) == ["single"],
		"无点数单张语音映射正确")
	_assert(t, PlayVoiceModel.clip_plan({ "currentCombo": { "type": "plane", "a": 2, "attachType": "none" } }) == ["plane"],
		"不带飞机统一映射为“飞机”")
	_assert(t, PlayVoiceModel.clip_plan({ "currentCombo": { "type": "plane", "a": 2, "attachType": "single" } }) == ["plane"],
		"飞机带单统一映射为“飞机”")
	_assert(t, PlayVoiceModel.clip_plan({ "currentCombo": { "type": "plane", "a": 2, "attachType": "pair" } }) == ["plane"],
		"飞机带对统一映射为“飞机”")
	_assert(t, PlayVoiceModel.announcement_text({ "currentCombo": { "type": "plane", "a": 3, "attachType": "pair" } }) == "飞机",
		"飞机文本统一为“飞机”")
	var single_k := {
		"currentCombo": { "type": "single", "key": "single:13", "mainRank": 13, "cardCount": 1 },
	}
	_assert(t, PlayVoiceModel.clip_plan(single_k) == ["single_rank_13"], "单张 K 使用单点数语音片段")
	_assert(t, PlayVoiceModel.announcement_text(single_k) == "K", "单张 K 文本只读“K”")
	var single_two := {
		"currentCombo": { "type": "single", "key": "single:15", "mainRank": 15, "cardCount": 1 },
	}
	_assert(t, PlayVoiceModel.clip_plan(single_two) == ["single_rank_15"], "单张 2 使用单点数语音片段")
	_assert(t, PlayVoiceModel.announcement_text(single_two) == "2", "单张 2 文本只读“2”")

	var pair_three := {
		"currentCombo": { "type": "pair", "key": "pair:3", "mainRank": 3, "cardCount": 2 },
	}
	_assert(t, PlayVoiceModel.clip_plan(pair_three) == ["pair_rank_3"], "对三映射为“对三”语音")
	_assert(t, PlayVoiceModel.announcement_text(pair_three) == "对三", "对子文本为“对三”")

	var pair_k := {
		"currentCombo": { "type": "pair", "key": "pair:13", "mainRank": 13, "cardCount": 2 },
	}
	_assert(t, PlayVoiceModel.clip_plan(pair_k) == ["pair_rank_13"], "对 K 映射为“对K”语音")
	_assert(t, PlayVoiceModel.announcement_text(pair_k) == "对K", "对子文本为“对K”")

	var cleaned := ["pass", "plane", "bid_pass", "bid_1", "bid_2", "bid_3", "double_card", "open_hand"]
	for rank in range(3, 18):
		cleaned.append("single_rank_%d" % rank)
	for key in cleaned:
		var variants := _voice_variant_paths(key)
		_assert(t, not variants.is_empty(), "%s 至少存在一个编号男声变体" % key)
		for path in variants:
			var stream := load(path) as AudioStream
			_assert(t, stream != null and stream.get_length() > 0.15 and stream.get_length() < 4.0,
				"%s 导入后语音时长在合理范围内" % path.get_file())

	_assert(t, not _voice_variant_paths("single_rank_13").is_empty(), "存在单张 K 男声语音资源")
	_assert(t, not _voice_variant_paths("single_rank_15").is_empty(), "存在单张 2 男声语音资源")
	_assert(t, not _voice_variant_paths("pass").is_empty(), "存在“不要”男声语音资源")
	_assert(t, not _voice_variant_paths("plane").is_empty(), "存在“飞机”男声语音资源")
	_assert(t, not _voice_variant_paths("pair_rank_3").is_empty(), "存在对三男声语音资源")
	_assert(t, not _voice_variant_paths("pair_rank_13").is_empty(), "存在对 K 男声语音资源")
	_assert(t, not _voice_variant_paths("bid_pass").is_empty(), "存在“不叫”男声语音资源")
	_assert(t, not _voice_variant_paths("bid_1").is_empty(), "存在“一分”男声语音资源")
	_assert(t, not _voice_variant_paths("bid_2").is_empty(), "存在“二分”男声语音资源")
	_assert(t, not _voice_variant_paths("bid_3").is_empty(), "存在“三分”男声语音资源")
	_assert(t, not _voice_variant_paths("double_card").is_empty(), "存在“加倍”男声语音资源")
	_assert(t, not _voice_variant_paths("open_hand").is_empty(), "存在“明牌”男声语音资源")

	_assert(t, is_equal_approx(AudioSettingsStore.volume_db_from_percent(0), -80.0),
		"音量为 0% 时转换为 -80 dB 静音")
	_assert(t, absf(AudioSettingsStore.volume_db_from_percent(50) - linear_to_db(0.5)) < 0.001,
		"音量百分比按线性增益转换为分贝")
	_assert(t, is_equal_approx(AudioSettingsStore.volume_db_from_percent(150), linear_to_db(1.0)),
		"音量百分比超过 100 时会被钳制")

	var test_config := "user://mfl_audio_settings_test.cfg"
	var legacy := ConfigFile.new()
	legacy.set_value("audio", "voiceVolumePercent", 0)
	legacy.save(test_config)
	_assert(t, AudioSettingsStore.load_effects_percent(test_config) == 0, "旧版静音设置迁移后音效也为静音")
	AudioSettingsStore.save_effects_percent(64, test_config)
	_assert(t, AudioSettingsStore.load_percent(test_config) == 0, "保存音效不改动语音")
	AudioSettingsStore.save_percent(37, test_config)
	_assert(t, AudioSettingsStore.load_effects_percent(test_config) == 64, "保存语音不改动音效")
	for item in ["card", "egg", "flower", "tomato", "silver", "gold", "diamond"]:
		var clip = load("res://audio/effects/%s.wav" % item)
		_assert(t, clip is AudioStreamWAV and clip.get_length() > 0.1 and clip.get_length() < 1, "有效短音效 " + item)
	_assert(t, AudioSettingsStore.load_percent(test_config) == 37, "出牌提示音音量可保存并读回")
	AudioSettingsStore.save_percent(140, test_config)
	_assert(t, AudioSettingsStore.load_percent(test_config) == 100, "保存音量时自动钳制到 100%")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_config))

	return true


static func _voice_variant_paths(key: String) -> Array[String]:
	var paths: Array[String] = []
	var prefix := key + "_"
	for file_name in DirAccess.get_files_at(VOICE_DIR):
		if not file_name.begins_with(prefix) or not file_name.ends_with(".wav"):
			continue
		var number := file_name.trim_prefix(prefix).trim_suffix(".wav")
		if number.is_valid_int() and int(number) > 0:
			paths.append(VOICE_DIR + file_name)
	paths.sort()
	return paths


static func _assert(t, condition: bool, message: String) -> void:
	t.eq(condition, true, message)
