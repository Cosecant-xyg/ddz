extends RefCounted
## 牌型引擎回归测试，移植自网页版 test/combo-engine.test.js。

const Combo = preload("res://scripts/core/combo.gd")


static func title() -> String:
	return "牌型引擎"


static func first(t, spec: Array, key_prefix: String):
	for combo in Combo.list_combos(t.cards(spec)):
		if str(combo["key"]).begins_with(key_prefix):
			return combo
	return null


static func compare(t, a, b, label: String, expected: bool) -> void:
	var result := Combo.can_beat(a, b)
	t.eq(result, expected, "%s => %s（期望 %s）" % [label, str(result), str(expected)])


static func test_list(t, label: String, spec: Array) -> Array:
	var list := Combo.list_combos(t.cards(spec))
	print("%s %s => %s" % [label, t.show(spec), t.names(list)])
	return list


static func run(t) -> bool:
	print("=== 4/5/6 张同点拆分 ===")
	var l4 := test_list(t, "4个6", [[6, 4]])
	t.eq(l4.size(), 1, "4个6 只解释为星炸，不能拆成三张")
	t.ok(_has_key(l4, "star:4:6"), "4个6 有 4星炸")
	t.ok(not _has(l4, "attachment", 4, "none"), "4个6 不再生成四带零")
	t.ok(not _has(l4, "attachment", -1, ""), "4个6 不能再把同点余牌当带牌")

	var l5 := test_list(t, "5个6", [[6, 5]])
	t.ok(_has_key(l5, "star:5:6"), "5个6 有 5星炸")
	t.ok(not _has(l5, "attachment", 5, "none"), "5个6 不再生成五带零")
	t.ok(not _has(l5, "attachment", -1, ""), "5个6 不能带同点余牌")
	t.ok(not _has(l5, "attachment", 4, ""), "5个6 没有四带一")

	var l6 := test_list(t, "6个6", [[6, 6]])
	t.ok(_has_key(l6, "star:6:6"), "6个6 有 6星炸")
	t.ok(not _has(l6, "attachment", 6, "none"), "6个6 不再生成六带零")
	t.ok(not _has(l6, "attachment", -1, ""), "6个6 不能带同点余牌")
	t.ok(not _has(l6, "attachment", 4, "pair"), "6个6 没有四带二对")

	print("=== N带M 合法/非法 ===")
	var three_one := test_list(t, "三带一", [[3, 3], [5, 1]])
	var three_pair := test_list(t, "三带二(对)", [[3, 3], [5, 2]])
	var three_pair_like := test_list(t, "三带二(两张不同单，应非法)", [[3, 3], [5, 1], [6, 1]])
	var four_single := test_list(t, "四带二单", [[3, 4], [5, 1], [6, 1]])
	var four_pair := test_list(t, "四带二对", [[3, 4], [5, 2], [6, 2]])
	var four_one := test_list(t, "四带一(应非法)", [[3, 4], [5, 1]])
	var five_single := test_list(t, "五带二单", [[3, 5], [5, 1], [6, 1]])
	var five_pair := test_list(t, "五带二对", [[3, 5], [5, 2], [6, 2]])
	var six_single := test_list(t, "六带二单", [[3, 6], [5, 1], [6, 1]])
	var six_pair := test_list(t, "六带二对", [[3, 6], [4, 2], [5, 2]])
	var mixed_four_single := test_list(t, "四带二单含同点余牌", [[3, 5], [6, 1]])
	var mixed_four_pair := test_list(t, "四带二对含同点余对", [[3, 6], [6, 2]])
	t.ok(_has(three_one, "attachment", 3, "single"), "三带一合法")
	t.ok(_has(three_pair, "attachment", 3, "pair"), "三带二合法")
	t.ok(three_pair_like.size() == 0, "三带两张不同单非法")
	t.ok(_has(four_single, "attachment", 4, "single"), "四带二单合法")
	t.ok(_has(four_pair, "attachment", 4, "pair"), "四带二对合法")
	t.ok(four_one.size() == 0, "四带一非法")
	t.ok(_has(five_single, "attachment", 5, "single"), "五带二单合法")
	t.ok(_has(five_pair, "attachment", 5, "pair"), "五带二对合法")
	t.ok(_has(six_single, "attachment", 6, "single"), "六带二单合法")
	t.ok(_has(six_pair, "attachment", 6, "pair"), "六带二对合法")
	t.ok(_has(mixed_four_single, "attachment", 4, "single"), "33333+6 可作四带二单")
	t.ok(_has(mixed_four_pair, "attachment", 4, "pair"), "333333+66 可作四带二对")

	print("=== 飞机 ===")
	var p_none2 := test_list(t, "飞机 x2 不带", [[3, 3], [4, 3]])
	var p_single2 := test_list(t, "飞机 x2 带2单", [[3, 3], [4, 3], [5, 1], [10, 1]])
	var p_partial := test_list(t, "飞机 x2 只带1单(非法)", [[3, 3], [4, 3], [5, 1]])
	var p_pair_like := test_list(t, "飞机 x2 带一对(按带单?)", [[3, 3], [4, 3], [5, 2]])
	var p_pair2 := test_list(t, "飞机 x2 带2对", [[3, 3], [4, 3], [5, 2], [10, 2]])
	var p_none3 := test_list(t, "飞机 x3 不带", [[3, 3], [4, 3], [5, 3]])
	var p_single3 := test_list(t, "飞机 x3 带3单", [[3, 3], [4, 3], [5, 3], [6, 1], [7, 1], [8, 1]])
	var p_pair3 := test_list(t, "飞机 x3 带3对", [[3, 3], [4, 3], [5, 3], [6, 2], [7, 2], [8, 2]])
	var p_amb := test_list(t, "333444555666", [[3, 3], [4, 3], [5, 3], [6, 3]])
	t.ok(p_none2.size() == 1 and p_none2[0]["key"] == "plane:2:none:4", "x2 不带 唯一")
	t.ok(p_single2.size() == 1 and p_single2[0]["key"] == "plane:2:single:4", "x2 两单 合法")
	t.ok(p_partial.size() == 0, "x2 只带1单 非法")
	t.ok(p_pair_like.size() == 1 and p_pair_like[0]["attachType"] == "single", "x2 一对 按带单处理")
	t.ok(p_pair2.size() == 1 and p_pair2[0]["attachType"] == "pair", "x2 两对 合法")
	t.ok(p_none3.size() == 1 and p_none3[0]["key"] == "plane:3:none:5", "x3 不带 唯一")
	t.ok(p_single3.size() == 1 and p_single3[0]["attachType"] == "single", "x3 三单 合法")
	t.ok(p_pair3.size() == 1 and p_pair3[0]["attachType"] == "pair", "x3 三对 合法")
	t.ok(_has_key(p_amb, "plane:4:none:6"), "333444555666 有 x4 不带")
	t.ok(_has_key(p_amb, "plane:3:single:5"), "333444555666 有 x3 带3单")

	print("=== 飞机/带牌比较 ===")
	compare(t, first(t, [[5, 3], [6, 3]], "plane:2:none"), first(t, [[3, 3], [4, 3]], "plane:2:none"), "飞机 666 压 444", true)
	compare(t, first(t, [[3, 3], [4, 3]], "plane:2:none"), first(t, [[5, 3], [6, 3]], "plane:2:none"), "飞机 444 压 666", false)
	compare(t, first(t, [[5, 3], [6, 3], [7, 1], [8, 1]], "plane:2:single"), first(t, [[3, 3], [4, 3], [5, 1], [6, 1]], "plane:2:single"), "飞机带单 666 压 444", true)
	compare(t, first(t, [[5, 3], [6, 3], [7, 2], [8, 2]], "plane:2:pair"), first(t, [[3, 3], [4, 3], [5, 1], [6, 1]], "plane:2:single"), "飞机带对 压 带单", false)
	compare(t, first(t, [[3, 3], [4, 3], [5, 3]], "plane:3:none"), first(t, [[3, 3], [4, 3]], "plane:2:none"), "飞机 a3 压 a2", false)

	print("=== 炸弹 ===")
	compare(t, first(t, [[7, 4]], "star:4"), first(t, [[6, 4]], "star:4"), "4星7 压 4星6", true)
	compare(t, first(t, [[3, 4]], "star:4"), first(t, [[6, 4]], "star:4"), "4星3 压 4星6", false)
	compare(t, first(t, [[3, 6]], "star:6"), first(t, [[14, 4]], "star:4"), "6星3 压 4星A", true)
	compare(t, first(t, [[14, 4]], "star:4"), first(t, [[3, 6]], "star:6"), "4星A 压 6星3", false)
	compare(t, first(t, [[17, 2]], "king:2:2"), first(t, [[16, 1], [17, 1]], "king:2:1"), "2大王 压 1大1小", true)
	compare(t, first(t, [[16, 1], [17, 1]], "king:2:1"), first(t, [[16, 2]], "king:2:0"), "1大1小 压 2小王", true)
	compare(t, first(t, [[16, 2]], "king:2:0"), first(t, [[16, 1], [17, 1]], "king:2:1"), "2小王 压 1大1小", false)
	compare(t, first(t, [[17, 2], [16, 1]], "king:3:2"), first(t, [[17, 2]], "king:2:2"), "3王 压 2王", true)
	compare(t, first(t, [[16, 1], [17, 1]], "king:2"), first(t, [[14, 4]], "star:4"), "王炸 压 4星炸", true)
	compare(t, first(t, [[14, 4]], "star:4"), first(t, [[16, 1], [17, 1]], "king:2"), "4星炸 压 王炸", false)
	compare(t, first(t, [[14, 4]], "star:4"), first(t, [[3, 4], [5, 1], [6, 1]], "attach:4:single"), "炸弹 压 四带二单", true)

	print("=== N带M 比较 ===")
	compare(t, first(t, [[4, 4], [5, 1], [6, 1]], "attach:4:single"), first(t, [[3, 4], [5, 1], [6, 1]], "attach:4:single"), "四带二单 主牌4 压 3", true)
	compare(t, first(t, [[3, 5], [5, 1], [6, 1]], "attach:5:single"), first(t, [[14, 4], [5, 1], [7, 1]], "attach:4:single"), "五带二单 压 四带二单（主牌张数优先，即使点数更小）", true)
	compare(t, first(t, [[3, 5], [5, 2], [6, 2]], "attach:5:pair"), first(t, [[14, 4], [5, 2], [7, 2]], "attach:4:pair"), "五带二对 压 四带二对（主牌张数优先，即使点数更小）", true)
	compare(t, first(t, [[14, 4], [5, 1], [7, 1]], "attach:4:single"), first(t, [[3, 5], [5, 1], [6, 1]], "attach:5:single"), "四带二单 不能压 五带二单", false)
	compare(t, first(t, [[4, 5], [5, 1], [6, 1]], "attach:5:single"), first(t, [[3, 5], [5, 1], [6, 1]], "attach:5:single"), "五带二单同张数时按主牌点数比较", true)
	compare(t, first(t, [[3, 4], [5, 2], [6, 2]], "attach:4:pair"), first(t, [[3, 4], [5, 1], [6, 1]], "attach:4:single"), "四带二对 压 四带二单", false)
	compare(t, first(t, [[3, 4], [5, 1], [6, 1]], "attach:4:single"), first(t, [[3, 4], [5, 2], [6, 2]], "attach:4:pair"), "四带二单 压 四带二对", false)
	compare(t, first(t, [[5, 3], [6, 1]], "attach:3:single"), first(t, [[4, 3], [5, 2]], "attach:3:pair"), "三带一 压 三带二", false)
	compare(t, first(t, [[4, 3], [5, 2]], "attach:3:pair"), first(t, [[3, 3]], "attach:3:none"), "三带二 压 三张", false)
	compare(t, first(t, [[4, 3], [5, 2]], "attach:3:pair"), first(t, [[5, 4], [6, 1], [7, 1]], "attach:4:single"), "三带二 压 四带二单", false)

	print("=== 经典牌型 & 王对子 ===")
	var joker_pair := Combo.list_combos(t.cards([[16, 2]]))
	print("2小王 => ", t.names(joker_pair))
	t.ok(joker_pair.size() == 1 and joker_pair[0]["type"] == "bomb" and joker_pair[0]["bombKind"] == "king", "2小王 只做 2王炸，不做对子")
	test_list(t, "顺子 34567", [[3, 1], [4, 1], [5, 1], [6, 1], [7, 1]])
	test_list(t, "连对 334455", [[3, 2], [4, 2], [5, 2]])
	test_list(t, "顺子含2", [[11, 1], [12, 1], [13, 1], [14, 1], [15, 1]])

	print("=== 同点降N比较 ===")
	compare(t, first(t, [[5, 4], [6, 1], [7, 1]], "attach:4:single"), first(t, [[4, 4], [6, 1], [7, 1]], "attach:4:single"), "四带二单主5 压 主4", true)
	compare(t, first(t, [[5, 4]], "star:4"), first(t, [[4, 4]], "star:4"), "4星炸5 压 4星炸4", true)
	return true


static func _has_key(list: Array, key: String) -> bool:
	for combo in list:
		if combo["key"] == key:
			return true
	return false


## n 传 -1 表示不限制 n；attach_type 传 "" 表示不限制带牌类型。
static func _has(list: Array, type: String, n: int, attach_type: String) -> bool:
	for combo in list:
		if combo["type"] != type:
			continue
		if n >= 0 and int(combo["n"]) != n:
			continue
		if attach_type != "" and combo["attachType"] != attach_type:
			continue
		return true
	return false
