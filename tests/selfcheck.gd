extends SceneTree
## 自動檢查：規則正確性，加上讓 AI 代打整輪看能不能跑完、難度會不會卡死。
## 用法：godot --headless --path . --script res://tests/selfcheck.gd
## 後面加 -- rules 只跑規則；-- 2 1 只跑第 2 隊的第 1 份（隊伍 0-4、每隊 0-2 三份），可以同時開多個來加速。

var fails := 0


func ok(cond: bool, what: String) -> void:
	if not cond:
		fails += 1
		printerr("失敗：", what)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var only := OS.get_cmdline_user_args()
	if only.is_empty() or only[0] == "rules":
		rules()
		deep_rules()
		terrain()
		feats()
		wits()
		tactics()
		team_plans()
		leaders()
		autoplay()
		masteries()
		sweep()
		unlocks()
		gear()
		legends()
		saves()
	Unit.bare = true
	var teams := [["fighter", "cleric", "wizard", "ranger"], ["barbarian", "rogue", "cleric", "warlock"],
		["monk", "barbarian", "rogue", "ranger"], ["warlock", "wizard", "cleric", "fighter"], ["monk", "monk", "cleric", "cleric"]]
	for t in teams:
		if not only.is_empty() and only[0] != str(teams.find(t)):
			continue
		var got := []
		var part := int(only[1]) if only.size() > 1 else -1
		for i in 12:
			if part >= 0 and i / 4 != part:
				continue
			got.append(play(t, i + 1))
		got.sort()
		print("%s：撐過 %s 場" % [t, got])
	print("喝采 ", _feats)
	print("目標 ", _goals)
	print("輸出 ", _output)
	print("自動檢查通過" if fails == 0 else "%d 項失敗" % fails)
	quit(1 if fails else 0)


func make_battle(id: int, party: Array[Unit], round_no: int, items := {}, contract := {}) -> Battle:
	var b := Battle.new()
	b.fast = true
	b.auto = true
	b.rng.seed = id
	root.add_child(b)
	b.setup(party, round_no, items, contract)
	return b


func rules() -> void:
	for id in Data.CLASSES.keys() + Data.ENEMIES.keys():
		ok(ResourceLoader.exists("res://models/%s.glb" % id), "缺少模型 " + id)
	for id in Data.CLASSES: # 技能列上每個圖示都要分得出來
		var c: Dictionary = Data.CLASSES[id]
		var seen := {}
		var hero := Unit.make(id, c, 0)
		var bar := [Data.attack(hero).icon]
		for k in c.skills + Data.COMMON.keys() + Data.ITEMS.keys():
			bar.append((Data.SKILLS.get(k, Data.COMMON.get(k, Data.ITEMS.get(k)))).icon)
		for path in c.paths:
			for k in c.paths[path].skills:
				bar.append(Data.SKILLS[k].icon)
		for i in bar:
			ok(not seen.has(i), "%s 有兩個一樣的圖示：%s" % [id, i])
			seen[i] = true
		hero.free()
	for i in 40:
		var run := Run.new()
		run.recruit(["fighter", "rogue", "wizard", "cleric"])
		var b := make_battle(i, run.party, 1 + i % 12, {}, {"theme": Data.THEMES.keys()[i % 5]})
		var ar := b.arena
		var u := run.party[0]
		for x in b.units:
			ok(not ar.grid.is_point_solid(ar.cell(x.position)), "出生點可站立")
		for q in ar.platforms:
			var topc := ar.grounded(Vector3(q.get_center().x, 0, q.get_center().y))
			var p := ar.path(u.position, topc, []) # 不算站在上面的單位
			ok(Arena.flat(p[-1], topc) < 0.6, "高台走得上去")
			for k in range(1, p.size()):
				ok(absf(p[k].y - p[k - 1].y) < 0.4, "路徑不會穿過高台側面")
				ok(Arena.flat(p[k], p[k - 1]) < 0.6, "路徑連續")
			# 站在高台邊把人往外推，一定會摔下去
			for r in ar.ramps:
				if not q.grow(0.1).intersects(r.rect):
					continue
				var out := Vector3(-r.dir.x, 0, -r.dir.y)
				var edge := topc + out * (absf(r.dir.dot(q.size)) / 2 - 0.6)
				ok(ar.shove(edge, out, 4.0, []).y < 0.1, "推下高台會落地")
		var e: Unit = b.units[4]
		for x in b.units.duplicate(): # 只留單純的對手，算式才好核對
			if x.team != 0 and x != e:
				b.units.erase(x)
				x.free()
		b.surfaces.clear()
		e.perks.clear()
		e.res = {}
		e.boss = false
		u.position = Vector3(0, 0, Arena.HOME)
		e.position = Vector3(0, 0, Arena.HOME - 1)
		var s := Data.resolve(u, Data.attack(u))
		var o := b.odds(u, s, e, u.position)
		ok(is_equal_approx(o.p, (21 - (e.ac - u.hit)) / 20.0), "命中率公式")
		e.status["prone"] = 1
		ok(b.odds(u, s, e, u.position).p > o.p, "倒地目標比較好打")
		u.status["disengage"] = 1
		var away := PackedVector3Array([Vector3(0, 0, Arena.HOME), Vector3(0, 0, Arena.HOME + 2)])
		e.status.clear()
		e.reaction = true
		e.atk = [1, 6, 1.8]
		ok(b._leaving(u, away[0], away[1]).is_empty(), "撤離不觸發藉機攻擊")
		u.status.clear()
		ok(b._leaving(u, away[0], away[1]).has(e), "離開會觸發藉機攻擊")
		b.hurt(u, 9999, e, "")
		ok(not u.alive() and u.hp == 0, "倒下")
		b._apply(run.party[3], Data.resolve(run.party[3], Data.SKILLS.cure), u, u.position)
		ok(u.alive() and u.hp <= u.max_hp, "治療能救起")
		for x in run.party:
			b.remove_child(x)
		b.free()
		run.dispose()
	var r := Run.new()
	r.gold = 10
	r.recruit(["fighter"])
	r.buy_weapon(r.party[0])
	ok(r.gold == 10 and r.party[0].weapon_lv == 0, "錢不夠不能買")
	r.gold = 999
	for i in 5:
		r.buy_item("ether")
	ok(r.items.ether == Run.ITEM_MAX and r.gold == 999 - Run.ITEM_MAX * Data.ITEMS.ether.price, "道具帶滿就不能再買，也不扣錢")
	r.dispose()


## 五種場地的地形：地面效果有出現、不蓋到出生區，AI 會繞開
func terrain() -> void:
	var seen := {}
	var detours := 0
	for i in 60:
		var id: String = Data.THEMES.keys()[i % 5]
		var run := Run.new()
		run.recruit(["fighter", "rogue", "wizard", "cleric"])
		var b := make_battle(i, run.party, 2, {}, {"theme": id})
		var ar := b.arena
		var from := ar.cell(Vector3(0, 0, Arena.HOME))
		for x in b.units:
			ok(b.surfaces_at(x.position).is_empty() or x.team == 2, "出生時不會站在地面效果上：" + id)
		for sf in b.surfaces:
			ok(sf.id == Data.THEMES[id].ground.id, "地面效果符合場地：" + id)
			ok(not ar.grid.get_id_path(from, ar.cell(ar.nearest_free(sf.pos, []))).is_empty(), "地面效果的位置走得到")
		for k in ["halls"] if id == "crypt" else ["pillars", "walls"]:
			seen[id + k] = seen.get(id + k, 0) + ar.blocks.filter(func(o): return o.kind == k).size()
		seen[id] = seen.get(id, 0) + b.surfaces.size() + (ar.platforms.size() if id == "night" else 0)
		if b.surfaces.size() > 0:
			var goal := Vector3(0, 0, -Arena.HOME)
			var u := run.party[0]
			var safe := b.hazards(u, b.route(u, goal, b.units[4])).size()
			ok(safe <= b.hazards(u, ar.path(u.position, goal, b.others(u, b.units[4]))).size(), "繞路不會更危險")
			detours += int(safe == 0)
			ok(ar.risky.keys().all(func(c): return ar.grid.get_point_weight_scale(c) == 1.0), "繞路的權重會還原")
		for x in run.party:
			b.remove_child(x)
		b.free()
		run.dispose()
	for id in Data.THEMES:
		if id != "crypt":
			ok(seen[id] >= 12, "場地特色有出現：%s %d" % [id, seen[id]])
	ok(seen.crypthalls >= 48, "墓窖有足夠的高牆：%d" % seen.crypthalls)
	ok(detours >= 30, "大多數路線能完全避開危險：%d / 36" % detours)
	print("地形 ", seen, " 避開 ", detours)


## 地面效果、火藥桶、召喚、首領狂暴等互動
func deep_rules() -> void:
	for i in 12:
		var run := Run.new()
		run.recruit(["wizard", "fighter", "warlock", "monk"])
		var b := make_battle(i, run.party, 3)
		b.units.filter(func(x): return x.team == 2).map(func(x): x.hp = 0)
		b.surfaces.clear()
		var u := run.party[0]
		var boss: Unit = b.units.filter(func(x): return x.boss)[0]
		var spot := b.arena.nearest_free(Vector3(0, 0, 8), [])
		b.active = u
		b.add_surface("oil", spot, 2.0, 4, 0)
		b.ignite(spot, 1.0)
		ok(b.surfaces.size() == 1 and b.surfaces[0].id == "fire", "油碰到火會變成火")
		b.add_surface("ice", spot, 2.0, 4, 0)
		ok(b.surfaces.size() == 1 and b.surfaces[0].id == "ice", "冰會蓋掉火")
		b.ignite(spot, 1.0)
		ok(b.surfaces.is_empty(), "火會融化冰")
		var foe: Unit = b.units.filter(func(x): return x.team == 1 and not x.boss)[0]
		foe.max_hp = 500
		foe.hp = 500
		foe.res = {}
		foe.position = spot
		for x in run.party:
			x.position = Vector3(-9, 0, 5)
		var keg := Unit.make("barrel", Data.ENEMIES.barrel, 2)
		b._place(keg, spot + Vector3(1.5, 0, 0))
		b.hurt(keg, 50, u, "", "fire")
		ok(not keg.alive() and foe.hp < 500, "火藥桶爆炸會波及旁邊")
		b.hurt(boss, boss.hp / 2 + 5, u, "")
		ok(boss.has("enrage"), "首領半血後狂暴")
		var before := [b.units.size(), b.surfaces.size()]
		b.order.assign(b.units.filter(func(x): return x.team != 2))
		boss.cls = Data.BOSS_ORDER[i % 5]
		b._phases()
		ok(boss.used.has("battle_phase"), "第二階段會發動")
		if boss.cls in ["ogre", "lich"]:
			ok(b.units.size() == before[0] + 2, "第二階段叫來兩個手下")
		elif boss.cls in ["demon", "drake"]:
			ok(b.surfaces.size() > before[1], "第二階段改變地面")
		var count := b.units.size()
		b._phases()
		ok(b.units.size() == count, "第二階段只發動一次")
		for x in run.party:
			x.position = Vector3(-9, 0, 5)
		boss.begin_turn(false)
		ok(boss.action == 2, "狂暴多一個動作")
		b.afflict(boss, "stun", 1, u)
		ok(not boss.has("stun"), "首領不會被暈眩")
		b.afflict(foe, "stun", 1, u)
		foe.begin_turn(false)
		ok(foe.action == 0 and foe.move == 0, "暈眩不能行動")
		b.order.assign(run.party)
		b._summon(run.party[2], "imp", 1)
		var imp: Unit = b.units[-1]
		ok(imp.owner_unit == run.party[2] and b.order.has(imp), "召喚物加入行動順序")
		ok(b.afford(run.party[2], Data.resolve(run.party[2], Data.SKILLS.imp, "imp")) != "", "召喚數量有上限")
		for x in run.party:
			x.hp = 0
		ok(b.winner() == 1, "只剩召喚物算輸")
		var hero := run.party[1]
		hero.hp = 10
		hero.temp = 6
		b.hurt(hero, 8, null, "")
		ok(hero.hp == 8 and hero.temp == 0, "護盾值先吸收傷害")
		hero.perks.append("phoenix")
		b.hurt(hero, 999, null, "")
		ok(hero.alive(), "不死鳥會救一次")
		b.hurt(hero, 999, null, "")
		ok(not hero.alive(), "不死鳥只救一次")
		for x in run.party:
			b.remove_child(x)
		b.free()
		run.dispose()
	# 每個技能、道具都實際放一次，確認不會出錯
	for id in Data.SKILLS.keys() + Data.ITEMS.keys():
		var run := Run.new()
		run.recruit(["fighter", "ranger", "wizard", "cleric"])
		var b := make_battle(7, run.party, 4, {"heal": 9, "ether": 9, "bomb": 9, "oil": 9, "haste": 9, "scroll": 9})
		var u := run.party[0]
		b.active = u
		b.order.assign(b.units)
		var s := Data.resolve(u, Data.SKILLS.get(id, Data.ITEMS.get(id)), id)
		if Data.ITEMS.has(id):
			s.item = id
		ok(ResourceLoader.exists("res://icons/%s.svg" % s.icon), "圖示存在：" + s.icon)
		u.sp = 9
		u.hp = 20
		u.begin_turn(false)
		var foe: Unit = b.units.filter(func(x): return x.team == 1)[0]
		foe.position = b.arena.nearest_free(u.position + Vector3(0, 0, -1.3), b.others(foe))
		var t: Unit = {"foe": foe, "ally": run.party[1], "self": u, "ground": null}[s.tgt]
		run.party[1].hp = 5
		run.party[1].position = b.arena.nearest_free(u.position + Vector3(1.4, 0, 0), b.others(run.party[1]))
		var sp := u.sp
		b.use(u, s, t, b.arena.nearest_free(Vector3(0, 0, 7), b.others(u)))
		ok(u.sp == sp - s.sp or s.has("gain") or s.has("dash"), "會扣能量：" + id)
		if s.has("heal") and s.tgt == "ally":
			ok(run.party[1].hp > 5, "治療有效：" + id)
		for x in run.party:
			b.remove_child(x)
		b.free()
		run.dispose()


var _feats := {} # 自動對戰裡各種精彩打法出現幾次
var _goals := {} # 目標 -> 有幾輪達成
var _output := {} # 職業／流派 -> [總傷害, 場數]


func feats() -> void:
	var run := Run.new()
	run.recruit(["fighter", "ranger", "wizard", "cleric"])
	var b := make_battle(3, run.party, 1, run.items, {"mod": "none", "theme": "sand", "foes": ["goblin", "goblin", "goblin", "goblin"]})
	var foes := b.units.filter(func(x): return x.team == 1)
	b.active = run.party[0]
	b.hurt(foes[0], 999, run.party[0], "")
	ok(b.feats.is_empty(), "普通擊倒沒有喝采")
	b.hurt(foes[1], 999, run.party[0], "重擊")
	ok(b.feats == ["finish", "chain"], "重擊終結與連斬")
	b.hurt(foes[2], 999, null, "摔落")
	b.hurt(foes[3], 999, null, "爆炸")
	ok(b.feats == ["finish", "chain", "trick"], "場地擊倒只算一次")
	var c := {"mod": "none", "gold": 100}
	ok(run.tips(c, b.feats) == 45, "打賞按獎金比例")
	var had := run.gold
	run.win(c, b.feats)
	ok(run.gold == had + 145, "打賞會入帳")
	for x in run.party:
		b.remove_child(x)
	b.free()
	run.dispose()


## 智力分級：指揮、命令失效、挑位置、拉開距離
func wits() -> void:
	var backed := 0
	for id in Data.ENEMIES:
		ok(Data.WITS.has(Data.ENEMIES[id].get("wits", 2)), "智力有對應說明：" + id)
	for i in 10:
		var run := Run.new()
		run.recruit(["fighter", "ranger", "wizard", "cleric"])
		var b := make_battle(i, run.party, 4, {}, {"theme": "sand", "foes": ["shaman", "archer", "skeleton", "warden"]})
		b.turn_no = 3 # 開場謹慎的會先叫弓手上高台
		b.surfaces.clear()
		var foes := b.units.filter(func(x): return x.team == 1)
		var boss: Unit = foes[0]
		Brain._lead(b, foes[1])
		ok(b.told().is_empty(), "不夠聰明的不會下命令")
		Brain._lead(b, boss)
		ok(b.told().id == "focus" and b.told().target.team == 0, "會下令圍攻")
		var prey: Unit = b.told().target
		ok(Brain._wanted(b, foes[1], prey) > Brain._wanted(b, foes[2], prey) and Brain._wanted(b, foes[2], prey) > 0, "笨的只聽懂一半")
		ok(Brain._wanted(b, run.party[0], prey) == 0, "玩家隊伍不受敵方命令影響")
		Brain._lead(b, foes[3])
		ok(b.told().by == boss, "同時只有一個指揮官")
		boss.status["stun"] = 1
		ok(b.told().is_empty(), "指揮官暈眩時命令失效")
		boss.status.clear()
		boss.hp = 1
		run.party[0].position = b.arena.nearest_free(boss.position + Vector3(1.5, 0, 0), b.others(run.party[0]))
		Brain._lead(b, boss)
		ok(b.told().id == "guard" and Brain._wanted(b, foes[1], run.party[0]) > 0, "受威脅時叫人保護")
		b.hurt(boss, 999, run.party[0], "")
		ok(b.command.is_empty(), "指揮官倒下命令就沒了")
		# 弓手打完會離開身邊的人，但不會遠到追不上
		var bow: Unit = foes[1]
		for x in b.units:
			if x != bow:
				x.position = Vector3(-12, 0, 0)
		bow.position = b.arena.nearest_free(Vector3.ZERO, [])
		run.party[0].position = b.arena.nearest_free(bow.position + Vector3(3, 0, 0), b.others(run.party[0]))
		bow.begin_turn(false)
		bow.action = 0
		var gap := Arena.flat(bow.position, run.party[0].position)
		var high := bow.position.y > Battle.LEDGE # 在高台上留著占高地也合理
		Brain._fall_back(b, bow)
		backed += int(high or Arena.flat(bow.position, run.party[0].position) > gap + 0.9)
		ok(bow.move >= -0.01, "後退不會超過移動力")
		# 挑過的位置不會比原本差，也真的能出手
		bow.position = b.arena.nearest_free(Vector3(0, 0, -5), [])
		bow.begin_turn(false)
		var s := Data.resolve(bow, Data.attack(bow), "attack")
		var t: Unit = run.party[0]
		if b.check(bow, s, t, t.position, bow.position) == "":
			var best := {"s": s, "t": t, "p": t.position, "path": PackedVector3Array([bow.position])}
			var before: float = b.odds(bow, s, t, bow.position).p
			Brain._stand(b, bow, best)
			ok(b.check(bow, s, t, t.position, best.path[-1]) == "" and b.odds(bow, s, t, best.path[-1]).p >= before - 0.001, "換的位置不會更差")
			ok(Arena.length(best.path) <= bow.move + 0.01, "換位置不會走超過移動力")
		for x in run.party:
			b.remove_child(x)
		b.free()
		run.dispose()
	ok(backed >= 8, "遠程打完多半會拉開距離，除非退後更危險：%d / 10" % backed)


## 懂戰術的 AI：範圍技多炸幾個、先鋪墊、借高台、開場不送頭
func tactics() -> void:
	var fell := 0
	var tried := 0
	for i in 20:
		var run := Run.new()
		run.recruit(["wizard", "warlock", "barbarian", "ranger"])
		var b := make_battle(i, run.party, 4, {}, {"theme": "sand", "foes": ["orc", "orc", "goblin"]})
		b.surfaces.clear()
		var foes := b.units.filter(func(x): return x.team == 1)
		b.units.filter(func(x): return x.team == 2).map(func(x): x.hp = 0)
		for x in b.units:
			x.position = Vector3(-14, 0, 0)
		var mage := run.party[0]
		var ball := Data.resolve(mage, Data.SKILLS.fireball, "fireball")
		foes[0].position = Vector3(-2.5, 0, 0)
		foes[1].position = Vector3(2.5, 0, 0)
		var aims := Brain._aims(b, mage, ball, foes[0])
		ok(aims.any(func(p): return Arena.flat(p, Vector3.ZERO) < 0.1), "範圍技會瞄兩人中間")
		mage.wits = 1
		ok(Brain._aims(b, mage, ball, foes[0]).size() == 1, "憑本能的只瞄腳下")
		# 鋪墊：能先詛咒就先詛咒
		var hexer := run.party[1]
		hexer.position = b.arena.nearest_free(Vector3(0, 0, 9), [])
		foes[0].position = b.arena.nearest_free(Vector3(0, 0, 4), [hexer.position])
		foes[1].hp = 0
		foes[2].hp = 0
		hexer.begin_turn(false)
		if b.check(hexer, Data.resolve(hexer, Data.SKILLS.hex, "hex"), foes[0], foes[0].position, hexer.position) == "":
			var first := Brain._plan(b, hexer)
			ok(not first.is_empty() and first.s.id == "hex", "先詛咒再攻擊")
		# 高台邊的人會被推下去
		var brute := run.party[2]
		for q in b.arena.platforms:
			for r in b.arena.ramps:
				if not q.grow(0.1).intersects(r.rect):
					continue
				var out := Vector3(-r.dir.x, 0, -r.dir.y)
				var top := b.arena.grounded(Vector3(q.get_center().x, 0, q.get_center().y))
				foes[0].position = top + out * (absf(r.dir.dot(q.size)) / 2 - 0.6)
				brute.position = b.arena.nearest_free(foes[0].position - out * 1.4 + Vector3(out.z, 0, out.x) * 0.9, [foes[0].position])
				if absf(brute.position.y - top.y) > 0.3:
					continue
				brute.begin_turn(false)
				var s := Data.resolve(brute, Data.COMMON.shove, "shove")
				var one := {"s": s, "t": foes[0], "p": foes[0].position, "path": PackedVector3Array([brute.position])}
				tried += 1
				Brain._stand(b, brute, one, Brain._around(b, brute, foes[0]))
				fell += int(Brain._shove_value(b, brute, foes[0], one.path[-1], s.push) == 10.0)
		# 開場不會自己走進對方衝得到的範圍
		foes[0].position = b.arena.nearest_free(Vector3(0, 0, -Arena.HOME), [])
		for x in run.party:
			x.position = Vector3(-14, 0, 0)
		brute.position = b.arena.nearest_free(Vector3(0, 0, Arena.HOME), [])
		foes[0].begin_turn(true)
		b.turn_no = 1
		Brain._advance(b, foes[0])
		ok(Arena.flat(foes[0].position, brute.position) >= brute.speed + brute.atk[2] - 0.01, "開場不會送上門")
		for x in run.party:
			b.remove_child(x)
		b.free()
		run.dispose()
	ok(tried >= 10 and fell * 10 >= tried * 9, "會繞到能推下高台的一側：%d / %d" % [fell, tried])


## 一人一個託管開關：只接手選到的人，沒選的照樣等玩家，召喚物跟著主人
func autoplay() -> void:
	var run := Run.new()
	run.recruit(["fighter", "ranger", "wizard", "warlock"])
	var b := make_battle(5, run.party, 1)
	b.auto = false
	b.run()
	ok(not b.over and not b.busy and b.active.team == 0, "沒開託管會停下來等玩家")
	ok(run.party.all(func(x): return x.wits == 3), "我方用最高智力")
	var first := b.active
	var other: Unit = run.party.filter(func(x): return x != first)[0]
	b.set_hosted([other], true)
	ok(b.active == first and not b.busy, "託管別人不會搶走目前這個人的回合")
	b.set_hosted([first], true)
	ok(b.over or not b.active.hosted, "選到的人由 AI 行動，再停在沒選的人")
	for i in 40: # 沒託管的人由玩家一直按結束回合
		if not b.over:
			ok(not b.busy and not b.piloted(b.active), "只有沒託管的人會等玩家")
			b.end_player_turn()
	b._summon(first, "imp", 1)
	ok(b.piloted(b.units[-1]), "召喚物跟著主人託管")
	first.hosted = false
	ok(not b.piloted(b.units[-1]), "收回主人也會收回召喚物")
	if not b.over:
		b.set_hosted(run.party, true)
	ok(b.over, "全部託管會打完整場")
	for x in run.party:
		b.remove_child(x)
	b.free()
	run.dispose()


## 敵隊戰術：抽得到、只有聽得懂的照做、五種打法各自看得出來
func team_plans() -> void:
	ok(Run.tactics_for(["wolf", "wolf", "skeleton"]).is_empty(), "全是憑本能的不會有戰術")
	ok(not Run.tactics_for(["orc", "orc", "wolf"]).has("kite"), "沒有遠程不會抽到消耗")
	for k in Data.TACTICS:
		ok(ResourceLoader.exists("res://icons/%s.svg" % Data.TACTICS[k].icon), "戰術圖示存在：" + k)
	var seen := {}
	for i in 30:
		var r := Run.new()
		r.rng.seed = i
		r.recruit(["fighter", "ranger", "wizard", "cleric"])
		r.make_contracts()
		ok(r.contracts[0].tactic == "", "第一場先不出戰術")
		r.round_no = 4
		r.make_contracts()
		var got: Array = r.contracts.map(func(c): return c.tactic).filter(func(k): return k != "")
		for k in got:
			ok(got.count(k) == 1, "三張合約的戰術不重複")
			seen[k] = true
		r.dispose()
	ok(seen.size() == Data.TACTICS.size(), "每種戰術都抽得到")
	for i in 10:
		for k in Data.TACTICS:
			var run := Run.new()
			run.recruit(["fighter", "ranger", "wizard", "cleric"])
			var b := make_battle(i, run.party, 4, {}, {"theme": "night", "tactic": k, "foes": ["orc", "archer", "wolf", "orc"]})
			var foes := b.units.filter(func(x): return x.team == 1)
			var orc: Unit = foes[0]
			b.turn_no = 1
			ok(Brain._tactic(b, orc) == k and Brain._tactic(b, foes[2]) == "" and Brain._tactic(b, run.party[0]) == "", "只有聽得懂的敵人照做")
			if k == "hunt":
				ok(Brain._wanted(b, orc, run.party[2]) > 0 and Brain._wanted(b, orc, run.party[0]) == 0, "獵殺後排盯上法師，不盯戰士")
			elif k == "kite":
				ok(Brain._post(b, orc).is_finite() and not Brain._post(b, foes[1]).is_finite(), "消耗時近戰護著弓手")
			elif k == "rush":
				orc.begin_turn(true)
				var gap := Arena.flat(orc.position, run.party[0].position)
				Brain._advance(b, orc)
				ok(Arena.flat(orc.position, run.party[0].position) < gap - orc.speed, "速攻第一回合就衝")
			else:
				var post := Brain._post(b, orc)
				ok(post.is_finite(), "有陣地可守：" + k)
				for n in 3:
					orc.begin_turn(false)
					Brain._advance(b, orc)
				ok(Arena.flat(orc.position, post) < 6.0, "會到陣地待著：%s %.1f" % [k, Arena.flat(orc.position, post)])
				b._waver()
				ok(b.tactic == k, "沒被打痛就繼續守")
				b.turn_no = 6
				b._waver()
				ok(b.tactic == "", "拖太久會衝出來")
			for x in run.party:
				b.remove_child(x)
			b.free()
			run.dispose()


## 固定搭配、指揮官個性、看打法應變、士氣
func leaders() -> void:
	var rng := RandomNumberGenerator.new()
	var met := {}
	for n in range(1, 25):
		for i in 60:
			var foes := Data.wave(n, rng)
			var cost: float = foes.reduce(func(sum, k): return sum + Data.ENEMIES[k].cost, 0.0)
			ok(cost <= 3.6 + n * 0.55 + 0.01 and foes.size() <= 8, "固定搭配不超支")
			ok(foes.all(func(k): return Data.ENEMIES[k].from <= n), "不會提早出現")
			met[Data.squad_in(foes)] = true
	for k in Data.SQUADS:
		ok(met.has(k), "每支固定搭配都會出場：" + k)
		ok(Data.TACTICS.has(Data.SQUADS[k].plan), "搭配的戰術存在：" + k)
	ok(Data.squad_in(["wolf", "goblin"]) == "", "湊不齊就沒有隊名")
	for k in Data.ENEMIES:
		ok((Data.ENEMIES[k].get("wits", 2) == 3) == Data.ENEMIES[k].has("style"), "會指揮的都有個性：" + k)
	var lit := 0
	for i in 10:
		var run := Run.new()
		run.recruit(["fighter", "ranger", "wizard", "cleric"])
		var b := make_battle(i, run.party, 4, {}, {"theme": "sand", "foes": ["bomber"]})
		b.surfaces.clear()
		var imp: Unit = b.units.filter(func(x): return x.team == 1)[0]
		for x in b.units:
			if x.team == 2:
				x.hp = 0
			elif x != imp:
				x.position = Vector3(-14, 0, 0)
		imp.position = b.arena.nearest_free(Vector3.ZERO, [])
		run.party[0].position = b.arena.nearest_free(Vector3(0, 0, 9), [imp.position])
		imp.begin_turn(false)
		var said := []
		b.logged.connect(func(t): said.append(t))
		Brain.take_turn(b, imp)
		var oil := said.find_custom(func(t): return "丟油瓶" in t)
		var fire := said.find_custom(func(t): return "擲火把" in t)
		lit += int(oil >= 0 and fire > oil)
		for x in run.party:
			b.remove_child(x)
		b.free()
		run.dispose()
	ok(lit >= 7, "火藥哥布林先潑油再點火：%d / 10" % lit)
	for i in 8:
		for head in ["shaman", "warden", "necromancer"]:
			var run := Run.new()
			run.recruit(["fighter", "ranger", "wizard", "cleric"])
			var b := make_battle(i, run.party, 4, {}, {"theme": "night", "foes": [head, "archer", "skeleton", "troll", "orc"]})
			b.surfaces.clear()
			b.turn_no = 3
			var foes := b.units.filter(func(x): return x.team == 1)
			var boss: Unit = foes[0]
			var bow: Unit = foes[1]
			b.blasts = 2
			Brain._lead(b, boss)
			ok(b.told().id == ("charge" if head == "warden" else "scatter"), "常用範圍技就叫人散開，好戰的不理：" + head)
			if head != "warden":
				ok(b.blasts == 0, "喊過就重新算")
				var beside: Vector3 = boss.position + Vector3(1, 0, 0)
				var alone := Vector3(0, 0, 9)
				ok(Brain._toll(b, bow, PackedVector3Array([alone])) < Brain._toll(b, bow, PackedVector3Array([beside])), "散開時不愛擠在一起")
			run.party[2].hp = 1
			Brain._lead(b, boss)
			ok(b.told().id == "charge" and b.told().target == run.party[2], "有人快倒就全部壓上")
			ok(Brain._wanted(b, foes[2], run.party[2]) == 5.0, "壓上連笨的都聽得懂")
			run.party[2].hp = run.party[2].max_hp
			if head == "shaman":
				foes[4].hp = 1
				Brain._lead(b, boss)
				ok(b.told().id == "regroup" and Brain._post(b, foes[4]) == boss.position and not Brain._post(b, bow).is_finite(), "只叫受傷的退回來")
				foes[4].hp = foes[4].max_hp
				b.turn_no = 1
				Brain._lead(b, boss)
				ok(b.told().id == "climb" and Brain._post(b, bow).y > 1.0 and not Brain._post(b, foes[4]).is_finite(), "開場叫弓手上高台")
			run.party[0].position = b.arena.nearest_free(boss.position + Vector3(1.5, 0, 0), b.others(run.party[0]))
			b.turn_no = 3
			Brain._lead(b, boss)
			ok((b.told().id == "guard") == (head == "necromancer"), "只有冷血的沒受傷就叫人擋：" + head)
			# 士氣：最後一個指揮官倒下才慌
			b._summon(boss, "shaman", 1)
			b.hurt(boss, 999, run.party[0], "")
			ok(not foes[2].has("rout"), "還有人指揮就不慌")
			b.hurt(b.units[-1], 999, run.party[0], "")
			ok(foes[2].has("rout") and foes[3].has("rage") and not bow.has("rout") and not foes[4].has("rout"), "骷髏潰逃、巨魔發狂，懂戰術的不受影響")
			var bone: Unit = foes[2]
			for x in run.party:
				x.position = Vector3(0, 0, 9)
			bone.position = b.arena.nearest_free(Vector3(0, 0, 5), b.others(bone))
			bone.begin_turn(false)
			var gap := Arena.flat(bone.position, run.party[0].position)
			var hp: int = run.party.reduce(func(sum, x): return sum + x.hp, 0)
			Brain.take_turn(b, bone)
			ok(not bone.alive() or Arena.flat(bone.position, run.party[0].position) > gap, "潰逃會跑遠")
			ok(hp == run.party.reduce(func(sum, x): return sum + x.hp, 0), "潰逃不攻擊")
			bone.reaction = true
			ok(not b._leaving(run.party[0], bone.position + Vector3(1, 0, 0), bone.position + Vector3(6, 0, 0)).has(bone), "潰逃也不會藉機攻擊")
			bone.end_turn()
			bone.end_turn()
			ok(not bone.has("rout"), "兩回合後回神")
			for x in run.party:
				b.remove_child(x)
			b.free()
			run.dispose()


## 每一條精通都真的有改到數值，而且不會動到原始資料
func masteries() -> void:
	var raw := var_to_str(Data.SKILLS)
	for c in Data.CLASSES:
		var u := Unit.make(c, Data.CLASSES[c], 0)
		var all: Array = Data.CLASSES[c].skills.duplicate()
		for p in Data.CLASSES[c].paths.values():
			all += p.skills
		for k in all:
			for w in Data.masteries(k):
				u.mastery = {}
				var before := Data.resolve(u, Data.SKILLS[k], k)
				u.mastery = {k: w}
				var after := Data.resolve(u, Data.SKILLS[k], k)
				var said: String = after.mastery
				after.erase("mastery")
				ok(after != before and said != "" and after.sp >= 0, "精通有效果：%s %s" % [k, w])
		u.free()
	ok(var_to_str(Data.SKILLS) == raw, "精通不會改到技能原始資料")


## 連擊會橫掃身邊的敵人，精通後不會反而變弱
func sweep() -> void:
	var run := Run.new()
	run.recruit(["fighter", "ranger", "wizard", "cleric"])
	var b := make_battle(5, run.party, 1, run.items, {"mod": "none", "theme": "sand", "foes": ["orc", "orc", "orc"]})
	var u := run.party[0]
	var foes := b.units.filter(func(x): return x.team == 1)
	u.hit = 99
	u.dmg = 8
	u.position = Vector3.ZERO
	for i in 3:
		foes[i].hp = 999
		foes[i].position = Vector3([1.5, -1.5, 6.0][i], 0, 0)
	run.party[1].position = Vector3(0, 0, 1.5)
	var ally := run.party[1].hp
	var s := Data.resolve(u, Data.SKILLS.double, "double")
	while foes[0].hp == 999: # 擲出 1 必定落空，再揮一次
		b._apply(u, s, foes[0], u.position)
	var lost: int = 999 - foes[0].hp
	ok(foes[1].hp == 999 - lost / 2, "橫掃造成一半傷害")
	ok(foes[2].hp == 999 and run.party[1].hp == ally, "橫掃不會打到遠處和隊友")
	u.lvl = 3
	ok(s.hits == 2 and Data.resolve(u, Data.SKILLS.double, "double").hits == 3, "連擊三級時多揮一刀")
	u.lvl = 1
	var before := b.expected(u, s, foes[0], u.position)
	u.mastery = {"double": "power"}
	ok(b.expected(u, Data.resolve(u, Data.SKILLS.double, "double"), foes[0], u.position) > before * 1.4, "精通連擊多一下是真的變強")
	for x in run.party:
		b.remove_child(x)
	b.free()
	run.dispose()


## 局外解鎖：條件、內容開關、保存、另一套起手
func unlocks() -> void:
	Settings.file = "user://selfcheck.cfg"
	var gated := []
	for k in Data.UNLOCKS:
		ok(ResourceLoader.exists("res://icons/%s.svg" % Data.UNLOCKS[k].icon), "解鎖圖示存在：" + k)
	for x in Data.GATED.values() + Data.BOONS.values():
		if x.has("need"):
			gated.append(x.need)
			ok(not x.has("icon") or ResourceLoader.exists("res://icons/%s.svg" % x.icon), "獎勵圖示存在：" + x.need)
	gated.sort()
	ok(gated == ["blood", "iron", "ram", "venom"], "每個目標都有對應的獎勵")
	for id in Data.CLASSES:
		var c: Dictionary = Data.CLASSES[id]
		ok(c.alt.size() == 2 and c.alt.all(func(k): return c.skills.has(k)) and c.alt != c.skills.slice(0, 2), "另一套起手是該職業的技能：" + id)
	var r := Run.new()
	r.recruit(["fighter", "fighter", "rogue", "wizard"], [true, false])
	ok(r.party[0].skills == ["surge", "trip"] and r.party[1].skills == ["double", "wind"], "同職業可以各用一套起手")
	r.points[r.party[0]] = 1
	r.upgrade(r.party[0], "double")
	ok(r.party[0].skills.has("double") and Data.CLASSES.fighter.alt.size() == 2, "沒選的起手之後學得到，也不會改到原始資料")
	var boss := {"mod": "boss"}
	ok(r.goals({"mod": "none"}, ["trick", "clean", "swift"]) == [], "三種打賞還不解鎖")
	ok(r.goals({"mod": "none"}, ["trick", "clean", "swift", "chain"]) == ["venom"], "四種打賞才解鎖")
	r.round_no = 7
	ok(r.goals(boss, ["trick"]) == ["start", "ram", "blood"], "第 8 場以前沒有百戰不倒")
	r.round_no = 8
	r.party[2].cls = "cleric"
	ok(r.goals(boss, []) == ["start", "iron"], "有牧師就沒有以血還血")
	r.rng.seed = 1
	for i in 200:
		r._roll_boons()
		ok((range(4).map(func(_i): return r.roll_gear(2).perk) + r.boon_offers).all(func(k): return not k in ["toxic", "crusher", "ironbody", "bloodfeast"]), "沒解鎖就抽不到")
	Settings.unlock(["blood", "iron"])
	ok(r.goals(boss, []) == ["start"], "達成過的不再通知")
	var seen := {}
	for i in 200:
		r._roll_boons()
		for k in range(4).map(func(_i): return r.roll_gear(2).perk) + r.boon_offers:
			seen[k] = true
	ok(seen.has("bloodfeast") and seen.has("ironbody") and not seen.has("crusher"), "解鎖後才抽得到")
	Settings.unlocked = []
	Settings.fetch()
	ok(Settings.unlocked == ["blood", "iron"], "解鎖會保存")
	Settings.unlocked = []
	DirAccess.remove_absolute(Settings.file)
	r.dispose()


func _gear(slot: String, mods := {}, perk := "", rare := 1, cls := "") -> Dictionary:
	return {"slot": slot, "rare": rare, "mods": mods, "perk": perk, "legend": "", "cls": cls}


func _legend(id: String) -> Dictionary:
	var l: Dictionary = Data.LEGENDS[id]
	return {"slot": l.slot, "rare": 3, "mods": l.get("mods", {}).duplicate(), "perk": l.get("perk", ""), "legend": id, "cls": l.get("cls", "")}


## 裝備：抽取、穿脫、買賣、存檔
func gear() -> void:
	for id in Data.LEGENDS:
		var l: Dictionary = Data.LEGENDS[id]
		ok(Data.SLOTS.has(l.slot) and (l.has("perk") != l.has("skill")) and Data.PERKS.has(l.get("perk", "keen")) and Data.SKILLS.has(l.get("skill", "double")), "傳奇資料完整：" + id)
		ok(l.slot != "weapon" or l.has("cls"), "武器要限定職業：" + id)
		ok(not l.has("path") or Data.CLASSES[l.cls].paths.has(l.path), "流派核心對得到流派：" + id)
	for c in Data.CLASSES:
		for p in Data.CLASSES[c].paths:
			ok(Data.LEGENDS.values().any(func(l): return l.get("path") == p), "每個流派都有核心裝：" + p)
	for k in Data.SLOTS:
		ok(ResourceLoader.exists("res://icons/%s.svg" % Data.SLOTS[k].icon) and Data.STATS.has_all(Data.SLOTS[k].stats) and Data.PERKS.has_all(Data.SLOTS[k].perks), "欄位資料完整：" + k)
	for k in Data.STATS:
		var t: Array = Data.STATS[k].t
		for i in t.size():
			ok(t[i][0] <= t[i][1] and (i == 0 or t[i][1] < t[i - 1][0]), "T1 最強且級別不重疊：" + k)
			for v in t[i]:
				ok(Data.tier(_gear("ring", {k: v}), k) == i + 1, "由數值查得到級別：%s %s" % [k, v])
		var early := Data.tier_odds(k, 0)
		ok(early[-1] > 0 and early.count(0) == t.size() - 1, "一開始只出最弱的一級：" + k)
		ok(Data.tier_odds(k, Data.T1_ROUND - 1)[0] == 0 and Data.tier_odds(k, Data.T1_ROUND).min() > 0, "後期才出 T1：" + k)
	ok(Data.mods_text(_gear("ring", {"dmg": 4, "hit": 1})) == "T1 傷害 +4、T3 命中 +1", "畫面寫得出級別")
	ok(Data.mods_text(_legend("martyr")) == "防禦 -1", "傳奇固定數值不分級")
	var r := Run.new()
	r.rng.seed = 5
	r.recruit(["fighter", "ranger", "wizard", "monk"])
	var count := [0, 0, 0, 0]
	for i in 600:
		r.round_no = i % 20
		var g := r.roll_gear()
		count[g.rare] += 1
		ok(Data.gear_ok(g) and Data.gear_name(g) != "", "抽到的裝備合法")
		ok(g.cls == "" or r.party.any(func(u): return u.cls == g.cls), "不會掉隊伍用不到的裝備")
		if g.legend == "":
			ok(g.mods.size() == Data.RARES[g.rare].stats and (g.perk != "") == (g.rare == 2), "詞條數量符合稀有度")
		for k in g.mods:
			var tier := Data.tier(g, k)
			ok(tier == 0 or Data.tier_odds(k, r.round_no)[tier - 1] > 0, "不會提早出高級詞條")
		var u: Unit = r.party.filter(func(x): return r.can_wear(x, g))[0]
		var had := Run.HERO_FIELDS.map(func(k): return var_to_str(u.get(k)))
		r.stash = [g]
		r.wear(u, g)
		ok(u.gear.values() == [g] and r.stash.is_empty(), "穿得上")
		r.take_off(u, u.gear.keys()[0])
		ok(Run.HERO_FIELDS.map(func(k): return var_to_str(u.get(k))) == had and r.stash == [g], "脫下會完整還原")
	ok(count.min() > 20, "四種稀有度都會出現：%s" % [count])
	for i in 100:
		ok(r.roll_gear(2).rare >= 2, "首領戰保底稀有")
	r.stash = Data.LEGENDS.keys().map(_legend)
	for i in 100:
		ok(r.roll_gear().legend == "", "已經有的傳奇不會再出")
	var u := r.party[0]
	r.stash = [_gear("ring", {"ac": 1}), _gear("ring", {"dmg": 1}), _gear("ring", {"max_hp": 9}), _gear("weapon", {"dmg": 1}, "", 1, "monk")]
	var bag: Array = r.stash.duplicate()
	u.hp = 5
	for g in bag:
		r.wear(u, g)
	ok(u.gear.ring1 == bag[2] and u.gear.ring2 == bag[1] and u.gear.size() == 2 and r.stash.has(bag[0]) and r.stash.has(bag[3]), "戒指兩格，武器只有本職業能用")
	ok(u.hp == 5, "穿裝備不會補血")
	r.wear(u, bag[0], "ring2")
	ok(u.gear.ring2 == bag[0] and u.gear.ring1 == bag[2], "可以指定換哪一只戒指")
	r.wear(u, bag[1], "head")
	ok(not u.gear.has("head"), "不能戴錯地方")
	r.gold = 59
	r.offers = [_gear("head", {"hit": 1, "save": 1})]
	var hat: Dictionary = r.offers[0]
	r.buy_gear(u, hat)
	ok(r.gold == 59 and r.offers.size() == 1, "錢不夠不能買")
	r.gold = 60
	r.buy_gear(u, hat)
	ok(r.gold == 0 and r.offers.is_empty() and u.gear.head == hat, "買到就穿上")
	r.take_off(u, "head")
	r.sell(hat)
	ok(r.gold == 15 and not r.stash.has(hat), "可以賣掉")
	r.sell(hat)
	ok(r.gold == 15, "不能重複賣")
	_forge(r, u)
	u.perks.append("keen") # 流派也給了同一個效果
	var glove := _gear("hands", {}, "keen", 2)
	r.stash = [glove]
	r.wear(u, glove)
	r.take_off(u, "hands")
	ok(u.perk("keen"), "脫下不會弄丟流派的效果")
	var orb := _legend("rewind")
	r.stash = [orb]
	r.wear(u, orb)
	ok(u.arts().has("rewind") and not u.skills.has("rewind"), "傳奇附帶技能")
	r.dispose()
	# 舊存檔的飾品
	Run.save_path = "user://selfcheck_gear.dat"
	r = Run.new()
	r.recruit(["fighter"])
	u = r.party[0]
	u.ac += 1
	u.max_hp += 14
	u.max_sp += 2
	u.perks.append("keen")
	r.store()
	var f := FileAccess.open(Run.save_path, FileAccess.READ)
	var data: Dictionary = f.get_var()
	f.close()
	data.heroes[0].erase("gear")
	data.heroes[0].trinkets = ["ring", "heart", "orb", "razor"]
	data.stash = ["horn", "scythe"]
	data.offers = ["eye"]
	f = FileAccess.open(Run.save_path, FileAccess.WRITE)
	f.store_var(data)
	f.close()
	var l := Run.restore()
	ok(l != null, "舊存檔讀得出來")
	if l:
		var x := l.party[0]
		ok(x.gear.keys() == ["ring1", "neck", "hands"] and x.ac == 17 and x.max_hp == 46 and x.max_sp == 4 and x.perks == ["keen"], "舊飾品換成裝備，數值不變")
		ok(l.stash.size() == 3 and l.stash.all(Data.gear_ok) and l.offers.is_empty(), "裝不下的放背包")
		l.dispose()
	r.dispose()
	Run.erase()


## 每件傳奇的效果都真的有用
## 鐵匠改裝
func _forge(r: Run, u: Unit) -> void:
	var kept := r.round_no
	var all := func(): return Run.HERO_FIELDS.map(func(k): return u.get(k) if k != "gear" else null)
	r.stash = []
	r.round_no = 0
	r.gold = 10000
	var bare: Array = all.call()
	var a := _gear("belt", {"max_hp": 4, "dmg": 1}, "alchemist", 2)
	var twin: Dictionary = a.duplicate(true)
	r.stash = [twin, a]
	r.wear(u, a)
	ok(r.stash.size() == 1 and is_same(r.stash[0], twin), "兩件一樣的裝備不會拿錯")
	ok(not r.work(a, "dmg", true) and r.gold == 10000 and not a.has("fix"), "還沒開放的級別不能升，也不扣錢")
	r.round_no = 12
	var hp := u.max_hp
	ok(r.work(a, "max_hp", true) and Data.tier(a, "max_hp") == 4 and a.mods.dmg == 1 and r.gold == 9950, "升一級並扣錢")
	ok(u.max_hp == hp - 4 + a.mods.max_hp and u.hp == u.max_hp and twin.mods.max_hp == 4, "身上的數值跟著變，另一件不受影響")
	ok(not r.work(a, "dmg", true) and not r.work(a, "perk", false), "選定後不能改別條")
	ok(Run.work_price(a, true) == 90 and Run.work_price(a, false) == 50, "越改越貴")
	for i in 20:
		var old: String = a.fix
		ok(r.work(a, old, false) and not a.mods.has(old) and a.mods.keys()[0] == a.fix and a.mods.size() == 2 and a.mods.dmg == 1, "重骰一定換成別種，位置不變")
		r.gold = 10000
	while Data.tier(a, a.fix) > 1:
		ok(r.work(a, a.fix, true), "一路升到 T1")
		r.gold = 10000
	ok(not r.work(a, a.fix, true) and Data.gear_ok(a), "T1 不能再升")
	r.take_off(u, "belt")
	ok(var_to_str(all.call()) == var_to_str(bare), "改過的裝備脫下也會完整還原")
	ok(r.work(twin, "perk", false) and twin.perk != "alchemist" and twin.fix == "perk" and not r.work(twin, "perk", true), "背包裡的也能改，特效只能重骰")
	var t := _legend("titan")
	t.mods.save = 1
	r.stash.append(t)
	ok(r.work_block(t, "perk", false) != "" and r.work_block(t, "max_hp", false) != "" and r.work(t, "save", true), "傳奇只有隨機那條能改")
	ok(not r.work(_gear("head", {"hit": 1}), "hit", false), "不是自己的裝備不能改")
	r.gold = 29
	var poor := _gear("head", {"hit": 1})
	r.stash.append(poor)
	ok(not r.work(poor, "hit", false) and r.gold == 29 and poor.mods == {"hit": 1}, "錢不夠不能改")
	for k in Data.SLOTS: # 每種裝備的每條詞條都換得掉
		for i in 30:
			var g := r.roll_gear(i % 3)
			for m in g.mods.keys() + (["perk"] if g.perk else []):
				ok(r.work_block(g, m, false) != "" or not r.fresh(g, m).is_empty(), "重骰有東西可換")
	r.round_no = kept


func legends() -> void:
	var stage := func(cls: String, id: String) -> Dictionary:
		var run := Run.new()
		run.recruit([cls, "fighter"])
		if id:
			var g := _legend(id)
			run.stash = [g]
			run.wear(run.party[0], g)
		var b := make_battle(3, run.party, 1, {"heal": 5}, {"foes": ["orc", "orc", "orc"], "theme": "night"})
		b.surfaces.clear()
		b.arena.platforms.clear()
		var foes := b.units.filter(func(x): return x.team == 1)
		for x in b.units:
			if x.team == 2:
				x.hp = 0
		var u := run.party[0]
		u.position = Vector3(0, 0, Arena.HOME)
		run.party[1].position = Vector3(2, 0, Arena.HOME)
		for i in 3:
			foes[i].max_hp = 400
			foes[i].hp = 400
			foes[i].position = Vector3(i * 1.5, 0, Arena.HOME - 1.3)
		u.hit = 60
		u.save = 60
		u.begin_turn(false)
		b.active = u
		b.order.assign(b.units)
		return {"run": run, "b": b, "u": u, "ally": run.party[1], "foes": foes, "hit": Data.resolve(u, Data.attack(u), "attack")}
	var done := func(t: Dictionary) -> void:
		for x in t.run.party:
			t.b.remove_child(x)
		t.b.free()
		t.run.dispose()
	var t: Dictionary = stage.call("fighter", "bulwark")
	t.foes[0].hp = 400
	t.b.walk(t.foes[0], PackedVector3Array([t.foes[0].position, t.foes[0].position + Vector3(0, 0, -3)]))
	ok(t.u.reaction, "不動壁壘：藉機攻擊不限次數")
	done.call(t)
	t = stage.call("fighter", "duel")
	ok(t.b.crit_at(t.u, t.foes[0]) == 20, "決鬥者之約：旁邊有人沒有加成")
	t.foes[1].hp = 0
	t.foes[2].hp = 0
	ok(t.b.crit_at(t.u, t.foes[0]) == 18, "決鬥者之約：落單才加成")
	done.call(t)
	t = stage.call("barbarian", "debt")
	var full: float = t.b.expected(t.u, t.hit, t.foes[0], t.u.position)
	t.u.hp = t.u.max_hp / 2
	ok(t.b.expected(t.u, t.hit, t.foes[0], t.u.position) == full + 5, "血債：少五成生命傷害 +5")
	done.call(t)
	t = stage.call("barbarian", "landslide")
	t.b._push(t.u.position, t.foes[0], 1.0, t.u)
	ok(t.foes[1].hp < 400, "山崩戰靴：震傷旁邊的敵人")
	ok(Data.resolve(t.u, Data.COMMON.shove, "shove").push == 6.0, "山崩戰靴：推得更遠")
	done.call(t)
	t = stage.call("rogue", "silent")
	t.foes[0].hp = 1
	t.u.status["hidden"] = 2
	for i in 5: # 擲出 1 會落空
		if t.foes[0].alive():
			t.u.status["hidden"] = 2
			t.b.use(t.u, t.hit, t.foes[0], t.foes[0].position)
	ok(t.u.has("hidden"), "無聲：擊倒後繼續隱身")
	t.b.use(t.u, t.hit, t.foes[1], t.foes[1].position)
	ok(not t.u.has("hidden"), "無聲：沒擊倒就現身")
	done.call(t)
	t = stage.call("rogue", "plague")
	t.foes[0].status["poison"] = 1
	t.b.hurt(t.foes[0], 999, t.u, "")
	ok(t.foes[1].has("poison"), "疫病之手：毒會傳開")
	for x in t.run.party:
		x.hp = 0
	t.b.hurt(t.foes[1], 999, null, "")
	ok(t.foes[1].hp == 0 and not t.foes[1].has("poison"), "對面全倒時也能正常倒下")
	done.call(t)
	t = stage.call("ranger", "alpha")
	t.b._summon(t.u, "packwolf", 1)
	ok(t.b.minions(t.u) == 2, "狼王項圈：一次兩隻")
	ok(t.b.afford(t.u, Data.resolve(t.u, Data.SKILLS.wolfcall, "wolfcall")) != "", "狼王項圈：上限兩隻")
	done.call(t)
	t = stage.call("ranger", "farshot")
	var close: float = t.b.expected(t.u, t.hit, t.foes[0], t.foes[0].position + Vector3(0, 0, 2))
	ok(t.b.expected(t.u, t.hit, t.foes[0], t.foes[0].position + Vector3(0, 0, 12)) > close * 2 and t.hit.rng == 20.0, "千里眼：越遠越痛")
	done.call(t)
	t = stage.call("wizard", "inferno")
	t.foes[0].status["burn"] = 1
	t.b.hurt(t.foes[0], 999, t.u, "")
	ok(t.foes[1].hp < 400 and t.b.surfaces.any(func(sf): return sf.id == "fire"), "焚世：爆炸並留下火焰")
	done.call(t)
	t = stage.call("wizard", "shatter")
	var bolt := Data.resolve(t.u, Data.SKILLS.missile, "missile")
	t.b._apply(t.u, bolt, t.foes[0], t.u.position)
	ok(not t.foes[0].has("rooted"), "永凍之冠：沒緩速不會定身")
	t.foes[0].status["slow"] = 1
	t.b._apply(t.u, bolt, t.foes[0], t.u.position)
	ok(t.foes[0].has("rooted"), "永凍之冠：緩速變定身")
	done.call(t)
	t = stage.call("cleric", "overflow")
	var cure := Data.resolve(t.u, Data.SKILLS.cure, "cure")
	ok(t.b.check(t.u, cure, t.ally, t.ally.position, t.u.position) == "", "聖者之淚：滿血也能治療")
	t.b._apply(t.u, cure, t.ally, t.u.position)
	ok(t.ally.temp > 0 and t.ally.temp <= 20, "聖者之淚：多的變成護盾")
	done.call(t)
	t = stage.call("cleric", "judgement")
	t.ally.hp = 1
	for i in 5:
		t.b._apply(t.u, t.hit, t.foes[0], t.u.position)
	ok(t.ally.hp > 1, "審判之槌：打人會治療隊友")
	done.call(t)
	t = stage.call("warlock", "soulchain")
	t.b._summon(t.u, "imp", 1)
	var pet: Unit = t.b.units[-1]
	pet.max_hp = 100
	pet.hp = 100
	t.b.hurt(t.u, 10, t.foes[0], "")
	ok(t.u.hp == t.u.max_hp - 5 and pet.hp == 95, "靈魂鎖鏈：召喚物分擔一半")
	done.call(t)
	t = stage.call("warlock", "whisper")
	t.u.sp = 0
	t.foes[0].status["hex"] = 1
	t.b.hurt(t.foes[0], 999, t.u, "")
	ok(t.u.sp == 1 and t.foes[1].has("hex") and not t.foes[2].has("hex"), "低語之書：詛咒跳到最近的敵人")
	done.call(t)
	t = stage.call("monk", "cloudstep")
	full = t.b.expected(t.u, t.hit, t.foes[0], t.u.position)
	t.b.walk(t.u, PackedVector3Array([t.u.position, t.u.position + Vector3(-4, 0, 0), t.u.position + Vector3(-8.1, 0, 0)]))
	ok(t.b.expected(t.u, t.hit, t.foes[0], t.u.position) == full + 9.0, "踏雲履：走八公尺多兩顆骰")
	for i in 5:
		t.b._apply(t.u, t.hit, t.foes[0], t.u.position)
	ok(not t.u.used.has("walked"), "踏雲履：打中就用掉")
	done.call(t)
	t = stage.call("monk", "riposte")
	t.u.ac = 99
	for i in 5:
		t.b._apply(t.foes[0], Data.resolve(t.foes[0], Data.attack(t.foes[0]), "attack"), t.u, t.foes[0].position)
		if t.u.reaction == false:
			break
	ok(not t.u.reaction, "金剛拳套：打空會被還擊")
	done.call(t)
	t = stage.call("rogue", "martyr")
	t.b.hurt(t.u, 9, t.foes[0], "")
	ok(t.foes[0].hp == 397, "殉道者胸甲：反彈三分之一")
	done.call(t)
	t = stage.call("rogue", "titan")
	t.b.afflict(t.u, "prone", 1, t.foes[0])
	ok(not t.u.has("prone") and t.b.immune(t.u, "push") and t.u.speed == 8.0, "巨人腰帶：推不動")
	done.call(t)
	t = stage.call("rogue", "bandolier")
	t.ally.hp = 5
	var potion := func() -> Dictionary: return t.b.ability_list(t.u).filter(func(s): return s.id == "heal")[0]
	t.b.use(t.u, potion.call(), t.ally, t.ally.position)
	ok(t.u.bonus == 1 and potion.call().cost == "b", "煉金師掛帶：每回合第一個道具免費")
	done.call(t)
	t = stage.call("fighter", "firebrand")
	ok(t.hit.elem == "fire", "盜火者：變成火焰傷害")
	for i in 5:
		t.b._apply(t.u, t.hit, t.foes[0], t.u.position)
	ok(t.b.surfaces.any(func(sf): return sf.id == "fire") and t.u.hp == t.u.max_hp, "盜火者：點燃目標腳下")
	done.call(t)
	t = stage.call("fighter", "")
	full = t.b.expected(t.u, t.hit, t.foes[0], t.u.position)
	done.call(t)
	t = stage.call("fighter", "glass")
	ok(t.b.expected(t.u, t.hit, t.foes[0], t.u.position) == full * 1.5 and t.b.resist(t.u, 10, "phys") == 15.0, "玻璃指環：攻守都多五成")
	done.call(t)
	t = stage.call("fighter", "miser")
	ok(t.run.prize({"gold": 100}) == 125, "守財奴之戒：獎金多兩成五")
	done.call(t)
	t = stage.call("fighter", "twin")
	ok(t.u.bonus == 2 and t.u.max_sp == 2, "雙子指環：兩個附贈動作")
	done.call(t)
	for id in ["mask", "passage", "comet", "rewind"]:
		t = stage.call("fighter", id)
		var skill: String = Data.LEGENDS[id].skill
		ok(t.b.ability_list(t.u).any(func(s): return s.id == skill), "技能列看得到：" + id)
		if Data.SKILLS[skill].has("once"):
			var s := Data.resolve(t.u, Data.SKILLS[skill], skill)
			t.b.use(t.u, s, t.u if s.tgt == "self" else null, t.foes[2].position)
			t.u.action = 1
			ok(t.b.afford(t.u, s) == "本場已使用", "每場一次：" + id)
		done.call(t)


func saves() -> void:
	Run.save_path = "user://selfcheck.dat"
	Run.erase()
	ok(Run.restore() == null, "沒有存檔時不會硬讀")
	var r := Run.new()
	r.recruit(["fighter", "rogue", "rogue", "wizard"])
	for i in 3:
		r.win({"mod": "elite"} if i == 1 else {})
	ok(r.store(), "可以存檔")
	r.gold = 999
	for g in r.offers.duplicate():
		r.buy_gear(r.party[1], g)
	r.buy_weapon(r.party[0])
	r.upgrade(r.party[3], "wave")
	r.buy_item("bomb")
	ok(r.store(), "可以覆蓋舊存檔")
	ok(r.boon_offers.size() == 3, "打贏首領可以三選一祝福")
	r.boon_offers = ["storm", "might", "fame"]
	r.take_boon("storm")
	r.take_boon("might")
	ok(r.boons == ["storm"] and r.party.all(func(x): return x.perk("storm")), "祝福只能選一個，全隊生效")
	r.boon_offers = ["storm", "might", "fame"]
	r.take_boon("fame")
	ok(r.prize({"gold": 100}) == 130, "聲名遠播多三成金幣")
	r._roll_boons()
	ok(not r.boon_offers.has("storm"), "特殊祝福不會重複出現")
	r.points[r.party[2]] = 1
	ok(r.can_choose_path(r.party[2]), "第一次營地就能選流派")
	r.upgrade(r.party[2], "assassin")
	ok(r.party[2].perk("opener") and r.party[2].skills.has("ambush"), "選流派會得到被動與技能")
	r.points[r.party[3]] = 1
	r.upgrade(r.party[3], "fireball:reach")
	ok(r.party[3].mastery == {"fireball": "reach"} and not r.upgrades(r.party[3]).any(func(o): return o.get("skill", "") == "fireball"), "每招只能精通一次")
	ok(r.store(), "流派與精通可以存檔")
	var l := Run.restore()
	ok(l != null, "可以讀檔")
	if l:
		ok([l.gold, l.items, l.round_no, l.offers, l.stash, l.contracts, l.difficulty, l.boons, l.boon_offers] == [r.gold, r.items, r.round_no, r.offers, r.stash, r.contracts, r.difficulty, r.boons, r.boon_offers], "進度一致")
		for i in 4:
			for k in Run.HERO_FIELDS + ["cls", "hp", "sp", "sneak", "atk"]:
				ok(l.party[i].get(k) == r.party[i].get(k), "英雄欄位一致：" + k)
			ok(l.points[l.party[i]] == r.points[r.party[i]], "升級點一致，不能重複領")
		l.dispose()
	r.dispose()
	var f := FileAccess.open(Run.save_path, FileAccess.WRITE)
	f.store_var({"version": 1, "gold": 5})
	f.close()
	ok(Run.restore() == null and FileAccess.file_exists(Run.save_path), "壞檔讀不出來，但不會被刪")
	Run.erase()
	ok(not FileAccess.file_exists(Run.save_path), "可以刪除存檔")


## 粗略估一件裝備值多少，給 AI 決定誰穿
func _worth(g: Dictionary) -> float:
	var v := 5.0 if g.legend else 4.0 if g.perk else 0.0
	for k in g.mods:
		v += g.mods[k] * {"dmg": 3.0, "hit": 3.0, "ac": 3.0, "max_hp": 0.5, "max_sp": 2.0, "leech": 2.0, "start_temp": 0.4, "speed": 0.7, "crit": 0.2, "area": 2.0}.get(k, 0.5)
	return v


## 給進步最多的人穿，都用不到就賣掉
func _dress(run: Run, g: Dictionary) -> void:
	if OS.has_environment("NAKED"): # 量平衡用：完全不穿裝備
		return
	var top := 0.0
	var who: Unit
	var at := ""
	for u in run.party:
		if run.can_wear(u, g):
			for k in Run.slots_for(g):
				var gain := _worth(g) - (_worth(u.gear[k]) if u.gear.has(k) else 0.0)
				if gain > top:
					top = gain
					who = u
					at = k
	if who == null:
		run.sell(g)
		return
	var old: Dictionary = who.gear.get(at, {})
	run.wear(who, g, at)
	if old:
		_dress(run, old)


func play(team: Array, id: int) -> int:
	var run := Run.new()
	run.rng.seed = id
	var open := OS.get_environment("OPEN") # 量平衡用：1 = 全部解鎖，alt = 再加上全隊用另一套起手
	Settings.unlocked = Data.UNLOCKS.keys() if open else []
	run.recruit(team, [true, true, true, true] if open == "alt" else [])
	var met := {}
	var spent := {}
	while run.round_no < 40:
		if run.contracts.is_empty():
			run.make_contracts()
		var contract: Dictionary = run.contracts[run.rng.randi() % run.contracts.size()]
		var b := make_battle(id * 1000 + run.round_no, run.party, run.round_no + 1, run.items, contract)
		b.run()
		ok(b.over, "戰鬥會分出勝負（第 %d 場）" % (run.round_no + 1))
		var win := b.winner() == 0
		var feats := b.feats
		for u in run.party:
			var k: String = u.cls + ("/" + u.path if u.path else "")
			var sum: Array = _output.get_or_add(k, [0, 0]) # 傷害、場數：看哪個職業太弱或太強
			sum[0] += u.tally.dmg - spent.get(u, 0)
			sum[1] += 1
			spent[u] = u.tally.dmg
			b.remove_child(u)
		b.free()
		if not win:
			if OS.has_environment("WHY"):
				print("  死於 %d %s %s" % [run.round_no + 1, contract.mod, contract.foes])
			break
		for k in feats:
			_feats[k] = _feats.get(k, 0) + 1
		for k in run.goals(contract, feats):
			met[k] = true
		var camp := run.win(contract, feats)
		for k in run.stash.duplicate():
			_dress(run, k)
		if camp:
			run.take_boon(run.boon_offers[run.rng.randi() % run.boon_offers.size()])
			for u in run.party:
				var opts := run.upgrades(u)
				var only := OS.get_environment("DEEP") # 量平衡用：1 = 能精通就精通，其他 = 只選代號這樣結尾的升級
				if only != "" and opts[0].kind != "path":
					var deep := opts.filter(func(o): return o.kind == "mastery" if only == "1" else o.id.ends_with(only))
					if not deep.is_empty():
						opts = [deep[run.rng.randi() % deep.size()]]
				run.upgrade(u, opts[run.rng.randi() % (2 if opts.size() > 1 and opts[0].kind != "stat" else opts.size())].id)
			if OS.has_environment("GEAR"): # 量平衡用：先把錢花在裝備上
				for k in run.offers.duplicate():
					run.buy_gear(run.party[0], k)
				for k in run.stash.duplicate():
					_dress(run, k)
			if OS.has_environment("FORGE"): # 量平衡用：先把錢花在改裝，挑最便宜的升級，沒得升就算了
				while true:
					var jobs := []
					for u in run.party:
						for g in u.gear.values():
							for k in g.mods:
								if k in ["dmg", "hit", "ac", "max_hp", "leech", "max_sp"] and run.work_block(g, k, true) == "":
									jobs.append([Run.work_price(g, true), g, k])
					jobs.sort_custom(func(a, b): return a[0] < b[0])
					if jobs.is_empty() or not run.work(jobs[0][1], jobs[0][2], true):
						break
			for k in (Data.ITEMS if OS.has_environment("ITEMS") else ["heal"]): # 量平衡用：ITEMS=1 先把每種道具補滿
				for i in Run.ITEM_MAX:
					run.buy_item(k)
			for i in 8:
				var u: Unit = run.party[run.rng.randi() % 4]
				if i % 2 == 0:
					run.buy_weapon(u)
				else:
					run.buy_armor(u)
	for k in met:
		_goals[k] = _goals.get(k, 0) + 1
	var n := run.round_no
	run.dispose()
	return n
