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
		trinkets()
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
	for x in Data.TRINKETS.values() + Data.BOONS.values():
		if x.has("need"):
			gated.append(x.need)
			ok(ResourceLoader.exists("res://icons/%s.svg" % x.icon), "獎勵圖示存在：" + x.name)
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
		ok((r._roll_trinkets(4) + r.boon_offers).all(func(k): return not k in ["venomsac", "ram", "ironskin", "bloodfeast"]), "沒解鎖就抽不到")
	Settings.unlock(["blood", "iron"])
	ok(r.goals(boss, []) == ["start"], "達成過的不再通知")
	var seen := {}
	for i in 200:
		r._roll_boons()
		for k in r._roll_trinkets(4) + r.boon_offers:
			seen[k] = true
	ok(seen.has("bloodfeast") and seen.has("ironskin") and not seen.has("ram"), "解鎖後才抽得到")
	Settings.unlocked = []
	Settings.fetch()
	ok(Settings.unlocked == ["blood", "iron"], "解鎖會保存")
	Settings.unlocked = []
	DirAccess.remove_absolute(Settings.file)
	r.dispose()


## 飾品上限與替換：數值要能完整還原，換下的回到戰利品
func trinkets() -> void:
	for id in Data.TRINKETS:
		var r := Run.new()
		r.recruit(["fighter"])
		var u := r.party[0]
		var had := Run.HERO_FIELDS.map(func(k): return var_to_str(u.get(k)))
		r._wear(u, id, "")
		r._take_off(u, id)
		ok(Run.HERO_FIELDS.map(func(k): return var_to_str(u.get(k))) == had and r.stash == [id], "脫下會完整還原：" + id)
		r.dispose()
	var r := Run.new()
	r.recruit(["fighter"])
	var u := r.party[0]
	r.stash = ["heart", "ring", "razor", "belt"]
	u.hp = 5
	for k in ["heart", "ring", "razor", "belt"]:
		r.take_stash(u, k)
	ok(u.trinkets == ["heart", "ring", "razor"] and r.stash == ["belt"], "最多戴三件")
	ok(u.hp == 5, "戴飾品不會補血")
	r.gold = 100
	r.offers = ["eye"]
	r.buy_trinket(u, "eye")
	ok(r.gold == 100 and r.offers == ["eye"], "戴滿又沒選換下哪件，不會扣錢")
	r.gold = 10
	r.buy_trinket(u, "eye", "ring")
	ok(u.trinkets.has("ring") and r.stash == ["belt"], "錢不夠不會先脫掉")
	r.gold = 100
	r.buy_trinket(u, "eye", "ring")
	ok(r.gold == 10 and u.trinkets == ["heart", "razor", "eye"] and r.stash == ["belt", "ring"], "買新的可以換下舊的")
	u.perks.append("keen") # 流派也給了同一個效果
	r.take_stash(u, "belt", "razor")
	ok(u.perk("keen") and u.trinkets == ["heart", "eye", "belt"], "換下飾品不會弄丟流派的效果")
	Run.save_path = "user://selfcheck.dat"
	u.trinkets = ["ring", "boots", "belt", "eye", "orb"] # 沒有上限時的舊存檔
	u.ac += 1
	r.stash = []
	var ac := u.ac
	r.store()
	var l := Run.restore()
	ok(l.party[0].trinkets == ["belt", "eye", "orb"] and l.stash == ["ring", "boots"] and l.party[0].ac == ac - 1, "舊存檔超過的退回戰利品")
	l.dispose()
	r.dispose()
	Run.erase()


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
	r.buy_trinket(r.party[1], r.offers[0])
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


## 戴滿就換掉最便宜的；新的沒有比較貴就不換
func _dress(run: Run, u: Unit, id: String, how: Callable) -> void:
	var out := ""
	if run.is_full(u):
		for k in u.trinkets:
			if out == "" or Data.TRINKETS[k].price < Data.TRINKETS[out].price:
				out = k
		if Data.TRINKETS[id].price <= Data.TRINKETS[out].price:
			return
	how.call(u, id, out)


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
			_dress(run, run.party[run.rng.randi() % 4], k, run.take_stash)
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
			if OS.has_environment("GEAR"): # 量平衡用：先把錢花在飾品上
				for k in run.offers.duplicate():
					_dress(run, run.party[run.rng.randi() % 4], k, run.buy_trinket)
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
