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
		matches()
		terrain()
		feats()
		wits()
		tactics()
		team_plans()
		leaders()
		autoplay()
		masteries()
		sweep()
		ranks()
		affixes()
		unlocks()
		events()
		gear()
		legends()
		saves()
		talents()
		gems()
		gem_effects()
		big_talents()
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
		for k in learnable(id) + Data.COMMON.keys() + Data.ITEMS.keys():
			bar.append((Data.SKILLS.get(k, Data.COMMON.get(k, Data.ITEMS.get(k)))).icon)
		for i in bar:
			ok(not seen.has(i), "%s 有兩個一樣的圖示：%s" % [id, i])
			seen[i] = true
		hero.free()
	for i in 40:
		var run := Run.new()
		run.recruit(["fighter", "rogue", "wizard", "cleric"])
		var b := make_battle(i, run.party, 1 + i % 12, {}, {"theme": Data.THEMES.keys()[i % Data.THEMES.size()]})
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
	for i in 12 * Data.THEMES.size():
		var id: String = Data.THEMES.keys()[i % Data.THEMES.size()]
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
		seen[id] = seen.get(id, 0) + b.surfaces.size() + (ar.platforms.size() if id in ["night", "storm"] else 0)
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
	ok(detours >= 38, "大多數路線能完全避開危險：%d / 48" % detours)
	print("地形 ", seen, " 避開 ", detours)


## 地面效果、火藥桶、召喚、首領狂暴等互動
func deep_rules() -> void:
	var bosses: Array = Data.BOSS_ORDER.reduce(func(all, x): return all + x, [])
	ok(Data.ENEMIES.keys().all(func(k): return Data.ENEMIES[k].has("boss") == bosses.has(k) and Data.PHASES.has(k) == bosses.has(k)), "每個首領都排得到、也都有第二階段")
	for i in bosses.size():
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
		boss.cls = bosses[i]
		boss.status["poison"] = 3
		run.party[1].hp = 5
		var life := boss.hp
		b._phases()
		ok(boss.used.has("battle_phase"), "第二階段會發動")
		if boss.cls in ["ogre", "lich"]:
			ok(b.units.size() == before[0] + 2, "第二階段叫來兩個手下")
		elif boss.cls in ["demon", "drake"]:
			ok(b.surfaces.size() > before[1], "第二階段改變地面")
		elif boss.cls == "matron":
			ok(b.units.size() == before[0] + 3, "蛛后孵出三隻幼蛛")
		elif boss.cls == "warlord":
			ok(b.mates(boss).all(func(x): return x == boss or x.has("rage")), "督軍讓手下狂怒")
		elif boss.cls == "archmage":
			ok(b.units.size() == before[0] + 2 and boss.temp > 0, "大法師造出鏡影")
		elif boss.cls == "reaper":
			ok(not run.party[1].alive(), "死神收割重傷的人")
			run.party[1].hp = 30
		elif boss.cls == "champion":
			ok(boss.hp > life and not boss.has("poison"), "冠軍甩掉負面狀態並回復")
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
		var b := make_battle(7, run.party, 4, Data.ITEMS.keys().reduce(func(d, k): return d.merged({k: 9}), {}))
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


## 新賽制、扒手、軟泥、落雷
func matches() -> void:
	for m in ["rigged", "waves", "feud", "ring", "sober", "sprint"]:
		var run := Run.new()
		run.recruit(["wizard", "fighter", "cleric", "ranger"])
		var c := {"mod": m, "theme": "night", "foes": ["orc", "orc"], "next": ["goblin", "goblin"] if m == "waves" else []}
		var b := make_battle(5, run.party, 4, {"heal": 2}, c)
		b.units.filter(func(x): return x.team == 2).map(func(x): x.hp = 0)
		b.active = run.party[1]
		var foes := b.foes_of_hero()
		match m:
			"rigged":
				foes[1].position = foes[0].position + Vector3(1.2, 0, 0)
				var hp: int = foes[1].hp
				b.hurt(foes[0], 999, run.party[1], "")
				ok(foes[1].hp < hp, "殉爆賽：敵人倒下會炸到同伴")
			"waves":
				b.turn_no = 1
				b.hurt(foes[0], 999, run.party[1], "")
				b._reinforce()
				ok(b.reserve.size() == 2, "場上還有敵人就先不進場")
				b.hurt(foes[1], 999, run.party[1], "")
				ok(b.winner() == -1, "第二批還沒來不算贏")
				b._reinforce()
				ok(b.reserve.is_empty() and b.foes_of_hero().size() == 2 and b.order.has(b.foes_of_hero()[0]), "清空後第二批馬上進場")
				for x in b.foes_of_hero():
					b.hurt(x, 999, run.party[1], "")
				ok(b.winner() == 0, "兩批都倒下才算贏")
			"feud":
				var dmg: int = foes[1].dmg
				b.hurt(foes[0], 999, run.party[1], "")
				ok(foes[1].dmg == dmg + 1, "血仇賽：同伴傷害 +1")
			"ring":
				var u := run.party[1]
				u.position = Vector3(0, 0, 15.2)
				var hp := u.hp
				ok(b.beyond(u.position) and b.hazards(u, PackedVector3Array([Vector3.ZERO, u.position])).size() == 1, "走出火圈會警告")
				b._upkeep(u)
				ok(u.hp < hp, "火圈外開始回合會受傷")
				u.position = Vector3(0, 0, 12)
				hp = u.hp
				b._upkeep(u)
				ok(u.hp == hp, "圈內沒事")
			"sober":
				ok(b.ability_list(run.party[0]).all(func(s): return not s.has("item")), "禁藥賽沒有道具可用")
			"sprint":
				for x in foes:
					x.hp = 1
					x.ac = 0
				b.run()
				ok(c.get("quick", false) == (b.turn_no <= Battle.SPRINT), "限時賽記下有沒有趕上")
				run.win(c)
				ok(run.loot.size() == (2 if c.get("quick", false) else 1), "趕上時限多一件裝備")
		for x in run.party:
			b.remove_child(x)
		b.free()
		run.dispose()
	var run := Run.new()
	run.recruit(["wizard", "fighter", "cleric", "ranger"])
	var b := make_battle(9, run.party, 4, {}, {"theme": "storm", "foes": ["cutpurse", "slime", "orc"]})
	var thief: Unit = b.foes_of_hero()[0]
	b.active = thief
	for i in 5:
		b._on_hit(thief, run.party[0])
	ok(b.purse == -12, "扒手一場最多偷 12")
	b.hurt(thief, 999, run.party[1], "")
	ok(b.purse == 4, "打倒扒手拿回來還多 4")
	b.hurt(b.foes_of_hero()[0], 999, run.party[1], "")
	ok(b.foes_of_hero().filter(func(x): return x.cls == "slimelet").size() == 2, "軟泥裂成兩團")
	b._thunder()
	ok(b.strikes.size() == 2 and b.strikes.all(func(k): return b.doomed(k.pos)), "崖頂標出兩處雷印")
	var u := run.party[1]
	u.position = b.strikes[0].pos
	var hp := u.hp
	b._thunder()
	ok(u.hp < hp, "雷印到期會落雷")
	run.gold = 5
	run.win({}, [], [], -500)
	ok(run.gold == 0, "金幣不會變成負的")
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
		for k in learnable(c):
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
## 敵人等級：每種敵人都有兩次可學，學到的東西真的存在
func ranks() -> void:
	for id in Data.ENEMIES:
		if Data.ENEMIES[id].cost < 99:
			ok(Data.RANKS.has(id), "會自然出場的敵人都會成長：" + id)
	for id in Data.RANKS:
		for lv in Data.RANKS[id]:
			var k: String = Data.RANKS[id][lv]
			ok(Data.SKILLS.has(k) != Data.PERKS.has(k), "學的是技能或被動，不能同名：" + k)
			var u := Unit.make(id, Data.ENEMIES[id], 1)
			ok(not u.skills.has(k) and not u.perk(k), "原本沒有這招：%s %s" % [id, k])
			u.scale_to(lv * 3 - 3, Data.DIFFICULTY.normal)
			ok(not u.skills.has(k) and not u.perk(k), "升級前還不會：%s %s" % [id, k])
			u.free()
			u = Unit.make(id, Data.ENEMIES[id], 1)
			u.scale_to(lv * 3 - 2, Data.DIFFICULTY.normal)
			ok(u.lvl == lv and (u.skills.has(k) or u.perk(k)), "升級後學會：%s %s" % [id, k])
			u.free()


## 詞綴：數量隨場次增加、不重複、適合該單位，各種效果真的發生
func affixes() -> void:
	ok([5, 7, 15, 40].map(func(n): return Data.affix_count(n)) == [1, 2, 6, 8] and Data.affix_count(9, true) == 0 and Data.affix_count(12, true) == 1, "詞綴數量")
	for id in Data.AFFIXES:
		ok(Data.affix_desc(id) != "", "詞綴有說明：" + id)
	var rng := RandomNumberGenerator.new()
	for i in 200:
		var id: String = Data.RANKS.keys()[i % Data.RANKS.size()]
		var x := Unit.make(id, Data.ENEMIES[id], 1)
		x.roll_affixes(8, rng)
		ok(x.affixes.size() == 8 and x.affixes.all(func(k): return x.affixes.count(k) == 1), "可以疊八個不重複的詞綴")
		ok(not (x.boss and x.affixes.any(func(k): return Data.AFFIXES[k].has("mob"))), "首領不會抽到不適合的詞綴")
		ok(not x.affixes.has("splitting" if x.atk[2] <= 3 else "charged"), "近戰與遠程的詞綴不混用")
		ok(x.max_hp <= Data.ENEMIES[id].hp * 3.2, "生命加成相加不相乘")
		x.free()
	ok(Data.ENEMIES.goblin.get("res", {}).is_empty(), "不會改到原始資料")
	var run := Run.new()
	run.recruit(["fighter", "ranger", "wizard", "cleric"])
	var b := make_battle(3, run.party, 1, {}, {"foes": ["goblin", "goblin"]})
	b.surfaces.clear()
	b.turn_no = 3
	var u := run.party[0]
	var mate := run.party[1]
	var e: Unit = b.units[4]
	var pal: Unit = b.units[5]
	u.position = Vector3.ZERO
	mate.position = Vector3(2, 0, 0)
	e.position = Vector3(0, 0, -1.4)
	pal.position = Vector3(0, 0, -3)
	var near := Vector3(0, 0, 0.5)
	var far := Vector3(0, 0, 6)
	var s := Data.resolve(u, Data.attack(u))
	var full := b.expected(u, s, e, far)
	e.perks = ["ethereal"]
	ok(is_equal_approx(b.expected(u, s, e, far), full / 2) and is_equal_approx(b.expected(u, s, e, near), full), "縹緲只擋遠處的傷害")
	e.perks = ["steadfast", "unbound"]
	for k in ["stun", "prone", "push", "hex", "mark", "fear", "taunt"]:
		ok(b.immune(e, k), "免疫：" + k)
	e.perks = ["frenzy", "shelter", "nova"]
	var hp := u.hp
	b._auras(e)
	ok(e.has("haste") and pal.temp > 0 and e.temp == 0 and u.hp < hp, "激怒、庇護、放電")
	e.perks = ["blight", "manaburn"]
	u.hp = 1
	b.mend(u, 10, null)
	ok(u.hp == 6, "凋零使治療減半")
	var sp := u.sp
	b._on_hit(e, u)
	ok(u.sp == sp - 1, "吸能")
	hp = mate.hp
	b._split(e, u, s, 3)
	ok(mate.hp < hp, "分裂箭波及旁邊的人")
	e.perks = ["warbanner"]
	ok(b._damage_parts(pal, s, u, pal.position).flat == pal.dmg + 2 and b._damage_parts(e, s, u, e.position).flat == e.dmg, "領軍只加給同伴")
	e.perks = ["firetrail"]
	e.res = {"fire": 0.0}
	e.move = 9.0
	b.walk(e, PackedVector3Array([e.position, Vector3(-3, 0, -3)]))
	ok(b.surfaces.any(func(sf): return sf.id == "fire" and Arena.flat(sf.pos, Vector3(0, 0, -1.4)) < 0.1), "火痕留在離開的地方")
	pal.hp = 0
	e.perks = ["brood"]
	b.hurt(e, 999, u, "")
	ok(not e.alive() and b.winner() == -1 and b.units[-1].cls == "skeleton", "凋落的倒下會爬出骷髏，戰鬥還沒結束")
	for x in run.party:
		b.remove_child(x)
	b.free()
	run.dispose()


func unlocks() -> void:
	Settings.file = "user://selfcheck.cfg"
	var gated := []
	for k in Data.UNLOCKS:
		ok(ResourceLoader.exists("res://icons/%s.svg" % Data.UNLOCKS[k].icon), "解鎖圖示存在：" + k)
	for x in Data.GATED.values() + Data.BOONS.values() + Data.ITEMS.values() + Data.DIFFICULTY.values():
		if x.has("need"):
			gated.append(x.need)
			ok(not x.has("icon") or ResourceLoader.exists("res://icons/%s.svg" % x.icon), "獎勵圖示存在：" + x.need)
	gated.sort()
	ok(gated + ["start"] == ["blood", "champion", "coin", "hexed", "iron", "ram", "ring", "set", "sober", "swift", "venom", "waves", "start"] and gated.size() + 1 == Data.UNLOCKS.size(), "每個目標都有對應的獎勵")
	for id in Data.CLASSES:
		var c: Dictionary = Data.CLASSES[id]
		ok(c.alt.size() == 2 and c.alt.all(func(k): return learnable(id).has(k)) and c.alt != c.skills, "另一套起手是該職業的技能：" + id)
	var r := Run.new()
	r.recruit(["fighter", "fighter", "rogue", "wizard"], [true, false])
	ok(r.party[0].skills == ["surge", "trip"] and r.party[1].skills == ["double", "wind"], "同職業可以各用一套起手")
	r.points[r.party[0]] = 2
	r.take_all(r.party[0], "veteran")
	ok(r.party[0].skills == ["surge", "trip", "double"] and Data.CLASSES.fighter.alt.size() == 2, "沒選的起手之後學得到，也不會改到原始資料")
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


## 奇遇、冠軍戰與新祝福
func events() -> void:
	for id in Events.TABLE:
		var e: Dictionary = Events.TABLE[id]
		ok(ResourceLoader.exists("res://icons/%s.svg" % e.icon), "奇遇圖示存在：" + id)
		ok(e.picks.any(func(o): return not o.has("price")), "沒錢也有得選：" + id)
		for i in e.picks.size():
			for luck in 4: # 成功與失敗都走過
				var r := Run.new()
				r.rng.seed = luck
				r.recruit(["fighter", "rogue", "wizard", "cleric"])
				r.gold = 100
				r.event = id
				var text := r.choose(i)
				ok(text != "" and r.event == "" and r.gold >= 0 and r.party.all(func(u): return u.alive()), "選項有結果：%s %d %s" % [id, i, text])
				r.dispose()
	var r := Run.new()
	r.recruit(["fighter", "rogue", "wizard", "cleric"])
	r.gold = 0
	r.event = "peddler"
	ok(r.choose(0) == "" and r.event == "peddler", "付不起就不能選")
	r.event = ""
	var seen := {}
	for i in Events.TABLE.size():
		r._roll_event()
		seen[r.event] = true
	ok(seen.size() == Events.TABLE.size(), "全部遇過才會重複")
	r.met = []
	r.event = ""
	r.win()
	ok(r.event != "", "營地後打贏第一場有奇遇")
	r.event = ""
	r.win()
	ok(r.event == "", "第二場沒有")
	# 冠軍戰
	r.round_no = Run.TITLE_ROUND - 1
	r.make_contracts()
	var c: Dictionary = r.contracts[0]
	ok(c.title and c.foes[0] == "champion" and Data.match_name(c) == "冠軍戰", "第 15 場是冠軍戰")
	ok(r.goals(c, []).has("champion"), "打贏冠軍解鎖煉獄")
	r.win(c)
	ok(r.crown and r.crowned and not r.contracts[0].get("title", false), "拿下冠軍，下一場不是冠軍戰")
	# 詛咒祝福：穿脫與重算要一致
	r.boon_offers = ["hexed"]
	r.take_boon("hexed")
	var u := r.party[0]
	var before := [u.dmg, u.ac]
	var g := r.roll_gear(2, true)
	ok(g.rare == 2 and g.get("curse", "") != "", "指定要詛咒裝就一定是")
	g.merge({"slot": "chest", "cls": "", "mods": {}, "perk": "", "curse": "dull"}, true)
	r.stash.append(g)
	r.wear(u, g)
	ok([u.dmg, u.ac] == [before[0] + 2, before[1] + 1], "以咒養力：每件傷害 +2、防禦 +1")
	r.rebuild(u)
	ok([u.dmg, u.ac] == [before[0] + 2, before[1] + 1], "重算結果一樣")
	r.take_off(u, "chest")
	ok([u.dmg, u.ac] == before, "脫下就沒了")
	r.gold = 100
	r.boons = ["interest", "supplies"]
	r.round_no = 17
	r.items = r.items.duplicate()
	var stock: int = r.items.values().reduce(func(a, b): return a + b, 0)
	r.win({"mod": "boss", "gold": 0})
	ok(r.gold == 120 and r.items.values().reduce(func(a, b): return a + b, 0) == stock + 2, "利滾利與軍需補給")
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
		ok(Data.SLOTS.has(l.slot) and int(l.has("perk")) + int(l.has("skill")) + int(l.has("set")) == 1 and Data.SETS.has(l.get("set", "wolf")) and Data.PERKS.has(l.get("perk", "keen")) and Data.SKILLS.has(l.get("skill", "double")), "傳奇資料完整：" + id)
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
			ok(g.mods.size() == Data.RARES[g.rare].stats + int(g.has("curse")) and (g.perk != "") == (g.rare == 2), "詞條數量符合稀有度")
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
	_kits(r)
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


## 套裝與詛咒裝
func _kits(r: Run) -> void:
	for id in Data.SETS:
		var x: Dictionary = Data.SETS[id]
		ok(Data.STATS.has_all(x.two.keys()) and Data.PERKS.has(x.three) and Data.LEGENDS.values().filter(func(l): return l.get("set") == id).size() == 3, "套裝資料完整：" + id)
	var kept := r.stash
	var u := r.party[1]
	var bare := [u.leech, u.max_hp]
	r.stash = ["blood_ring", "blood_hands", "blood_chest"].map(_legend)
	var bag := r.stash.duplicate()
	r.wear(u, bag[0])
	ok(u.leech == bare[0] + 1, "套裝一件沒有加成")
	r.wear(u, bag[1])
	ok(u.leech == bare[0] + 5 and not u.perk("reaper"), "套裝兩件加數值")
	r.wear(u, bag[2])
	ok(u.leech == bare[0] + 5 and u.perk("reaper"), "套裝三件有特效")
	r.rebuild(u)
	ok(u.leech == bare[0] + 5 and u.perks.count("reaper") == 1, "重算數值，套裝不會重複加")
	for k in ["ring1", "hands", "chest"]:
		r.take_off(u, k)
	ok([u.leech, u.max_hp] == bare and not u.perk("reaper"), "套裝脫下會還原")
	var g := _gear("ring", {"dmg": 1})
	g.curse = "frail"
	r.stash = [g]
	r.wear(u, g)
	ok(u.perk("frail") and r.work_block(g, "dmg", false) != "" and Data.gear_ok(g) and Data.gear_effect(g) != "", "詛咒裝有缺點也不能改")
	r.take_off(u, "ring1")
	ok(not u.perk("frail"), "詛咒裝脫得下來")
	r.stash = kept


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
	t = stage.call("fighter", "drilled")
	full = t.b.expected(t.u, t.hit, t.foes[0], t.u.position)
	t.b.use(t.u, Data.resolve(t.u, Data.SKILLS.wind, "wind"), t.u, t.u.position)
	ok(t.b.expected(t.u, t.hit, t.foes[0], t.u.position) == full + 5, "老兵勳章：回氣後傷害 +5")
	done.call(t)
	t = stage.call("fighter", "trample")
	t.b.afflict(t.foes[0], "prone", 1, t.u)
	ok(t.foes[0].hp < 400, "碾骨戰靴：倒地受傷")
	done.call(t)
	t = stage.call("barbarian", "maelstrom")
	t.u.sp = 0
	for i in 8: # 旋風斬要擲命中，多轉幾次
		for x in t.foes:
			x.position = t.u.position + Vector3(1.2, 0, 0).rotated(Vector3.UP, t.foes.find(x))
			t.b._apply(t.u, Data.resolve(t.u, Data.SKILLS.whirl, "whirl"), x, t.u.position)
	ok(t.u.sp == 1 and t.u.bonus == 2, "風暴腰帶：打中三人有獎勵，一回合一次")
	done.call(t)
	t = stage.call("barbarian", "dreadful")
	for x in t.foes:
		x.save = -60
	t.b.hurt(t.foes[0], 999, t.u, "")
	ok(t.foes[1].has("fear") and t.foes[2].has("fear"), "駭面戰盔：擊倒會嚇到旁邊的人")
	done.call(t)
	t = stage.call("rogue", "dusk")
	t.b.use(t.u, Data.resolve(t.u, Data.SKILLS.blink, "blink"), null, t.u.position + Vector3(-3, 0, 0))
	ok(t.u.has("hidden"), "暮色皮衣：暗影步後隱身")
	done.call(t)
	t = stage.call("rogue", "exploit")
	full = t.b.expected(t.u, t.hit, t.foes[0], t.u.position)
	t.foes[0].status["poison"] = 2
	t.foes[0].status["slow"] = 2
	ok(t.b.expected(t.u, t.hit, t.foes[0], t.u.position) == full + 4, "百刃護腕：負面狀態越多越痛")
	done.call(t)
	t = stage.call("ranger", "netmaster")
	t.b.afflict(t.foes[0], "rooted", 1, t.u)
	ok(t.foes[1].has("rooted") and not t.foes[2].has("rooted"), "獵網手套：多定住一個")
	done.call(t)
	t = stage.call("ranger", "quiver")
	t.foes[0].ac = -60
	t.foes[0].position = t.u.position + Vector3(0, 0, -4)
	t.foes[1].position = t.u.position + Vector3(0, 0, -9)
	t.foes[2].position = t.u.position + Vector3(1, 0, -9)
	for i in 5: # 擲出 1 會落空
		t.u.used.erase("quiver")
		t.b.use(t.u, Data.resolve(t.u, Data.SKILLS.volley, "volley"), null, t.foes[1].position)
	ok(t.foes[0].hp < 400, "雨燕箭袋：範圍招式後補一箭")
	done.call(t)
	t = stage.call("wizard", "loop")
	var bolts := Data.resolve(t.u, Data.SKILLS.missile, "missile")
	full = t.b.expected(t.u, bolts, t.foes[0], t.u.position)
	t.b.use(t.u, Data.resolve(t.u, Data.SKILLS.barrier, "barrier"), t.u, t.u.position)
	ok(is_equal_approx(t.b.expected(t.u, bolts, t.foes[0], t.u.position), full * 1.4), "奧術迴環：下一個法術多四成")
	t.b.use(t.u, bolts, t.foes[0], t.foes[0].position)
	ok(not t.u.used.has("loop"), "奧術迴環：用掉就沒了")
	done.call(t)
	t = stage.call("wizard", "conductor")
	full = t.b.expected(t.u, bolts, t.foes[0], t.u.position)
	t.foes[1].hp = 0
	t.foes[2].hp = 0
	ok(t.b.expected(t.u, bolts, t.foes[0], t.u.position) < full, "雷神之握：敵人擠在一起更痛")
	done.call(t)
	t = stage.call("cleric", "anthem")
	var swing := Data.resolve(t.ally, Data.attack(t.ally), "attack")
	full = t.b.expected(t.ally, swing, t.foes[0], t.ally.position)
	t.b.afflict(t.ally, "bless", 2, t.u)
	ok(t.b.expected(t.ally, swing, t.foes[0], t.ally.position) == full + 3, "戰歌聖徽：受祝福的隊友傷害 +3")
	done.call(t)
	t = stage.call("cleric", "oathplate")
	t.b.afflict(t.ally, "guard", 2, t.u)
	ok(t.b.resist(t.ally, 10, "phys") == 7.0, "守誓者胸甲：護盾對象傷害 -3")
	done.call(t)
	t = stage.call("warlock", "maw")
	t.foes[0].position = t.u.position + Vector3(-4.5, 0, 0)
	t.b._push(t.u.position, t.foes[0], -3.0, t.u)
	ok(t.foes[0].hp <= 394, "深淵之喉：拉近會受傷")
	done.call(t)
	t = stage.call("warlock", "veil")
	t.b.afflict(t.foes[0], "fear", 2, t.u)
	t.b._upkeep(t.foes[0])
	ok(t.foes[0].hp < 400, "夢魘面紗：恐懼會受傷")
	done.call(t)
	t = stage.call("monk", "dragonstep")
	ok(t.b._leaving(t.u, t.u.position, t.u.position + Vector3(0, 0, 5)).is_empty(), "龍鱗綁腿：離開不挨打")
	full = t.u.move
	t.foes[0].ac = -60
	for i in 5:
		t.b._apply(t.u, t.hit, t.foes[0], t.u.position)
	ok(t.u.move > full, "龍鱗綁腿：命中恢復移動")
	done.call(t)
	t = stage.call("monk", "shockfist")
	t.foes[0].status["stun"] = 1
	for i in 5:
		t.b._apply(t.u, t.hit, t.foes[0], t.u.position)
	ok(t.foes[1].hp < 400, "震天護手：震波傷到旁邊")
	done.call(t)
	t = stage.call("fighter", "")
	t.u.perks.append_array(["frail", "hunger", "clumsy", "barren", "dull"])
	t.u.hp = 20
	t.b._upkeep(t.u)
	t.u.begin_turn(true)
	ok(t.u.hp == 19 and t.u.bonus == 0 and t.b.crit_at(t.u, t.foes[0]) > 20 and t.b.resist(t.u, 10, "phys") == 12.0, "詛咒的四種缺點")
	t.b.mend(t.u, 10, null)
	ok(t.u.hp == 24, "枯竭：恢復減半")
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
	r.take_all(r.party[3], "stormcaller")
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
	r.points[r.party[2]] = 5
	r.take_all(r.party[2], "assassin")
	ok(r.party[2].perk("opener") and r.party[2].skills.has("throat") and r.party[2].path == "assassin", "點天賦會得到被動與技能")
	r.gold = 500
	r.drill(r.party[2], "ambush")
	r.gems = ["leech", "finisher", "echo"]
	r.socket(r.party[2], "ambush", "leech")
	r.socket(r.party[2], "ambush", "finisher")
	r.socket(r.party[2], "ambush", "echo")
	ok(r.party[2].sockets == {"ambush": ["leech", "finisher"]} and r.gems == ["echo"], "插槽滿了就裝不下")
	ok(r.store(), "天賦與寶石可以存檔")
	var l := Run.restore()
	ok(l != null, "可以讀檔")
	if l:
		for x in l.party + r.party: # 讀檔會重算，被動的先後順序無所謂
			x.perks.sort()
		ok([l.gold, l.items, l.round_no, l.offers, l.stash, l.contracts, l.difficulty, l.boons, l.boon_offers, l.gems, l.gem_offers, l.gem_picks] == [r.gold, r.items, r.round_no, r.offers, r.stash, r.contracts, r.difficulty, r.boons, r.boon_offers, r.gems, r.gem_offers, r.gem_picks], "進度一致")
		for i in 4:
			for k in Run.HERO_FIELDS + ["cls", "hp", "sp", "sneak", "atk"]:
				ok(l.party[i].get(k) == r.party[i].get(k), "英雄欄位一致：%s %s／%s" % [k, l.party[i].get(k), r.party[i].get(k)])
			ok(l.points[l.party[i]] == r.points[r.party[i]], "天賦點一致，不能重複領")
		l.dispose()
	# 天賦盤之前的存檔：沒有 talents 這些欄位，升級換成天賦點
	var raw := FileAccess.open(Run.save_path, FileAccess.READ)
	var old: Dictionary = raw.get_var()
	raw.close()
	for h in old[old.keys().filter(func(k): return old[k] is Array and old[k].size() == 4 and old[k][0] is Dictionary and old[k][0].has("cls"))[0]]:
		for k in ["start", "talents", "sockets", "holes", "souls"]:
			h.erase(k)
			if h.has("fields"):
				h.fields.erase(k)
	var w := FileAccess.open(Run.save_path, FileAccess.WRITE)
	w.store_var(old)
	w.close()
	l = Run.restore()
	ok(l != null and l.party[2].talents.is_empty() and l.points[l.party[2]] == Run.POINTS * (l.party[2].lvl - 1) and l.party[2].skills == ["hide", "venom"] and l.party[2].max_hp == 25 + 5 * (l.party[2].lvl - 1) + l.party[2].gear.values().reduce(func(sum, g): return sum + g.mods.get("max_hp", 0), 0), "舊存檔的升級換成天賦點")
	if l:
		l.dispose()
	r.dispose()
	var f := FileAccess.open(Run.save_path, FileAccess.WRITE)
	f.store_var({"version": 1, "gold": 5})
	f.close()
	ok(Run.restore() == null and FileAccess.file_exists(Run.save_path), "壞檔讀不出來，但不會被刪")
	Run.erase()
	ok(not FileAccess.file_exists(Run.save_path), "可以刪除存檔")


## 一個職業學得到的所有招式
func learnable(id: String) -> Array: # 起手加上四個流派
	var out: Array = Data.CLASSES[id].skills.duplicate()
	for p in Data.CLASSES[id].paths.values():
		for k in p.skills:
			if not out.has(k):
				out.append(k)
	return out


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
	run.rng.seed = id + hash(team) # 每組隊伍抽到不同的對手，樣本才不會重複
	var open := OS.get_environment("OPEN") # 量平衡用：1 = 全部解鎖，alt = 再加上全隊用另一套起手
	Settings.unlocked = Data.UNLOCKS.keys() if open else []
	run.recruit(team, [true, true, true, true] if open == "alt" else [])
	var met := {}
	var spent := {}
	var lean := {} # 每個人想走的流派
	var way := OS.get_environment("WAY") # 量平衡用：0-3 = 全隊都走第幾條支線
	while run.round_no < 40:
		if run.contracts.is_empty():
			run.make_contracts()
		var contract: Dictionary = run.contracts[run.rng.randi() % run.contracts.size()]
		var b := make_battle(id * 1000 + run.round_no, run.party, run.round_no + 1, run.items, contract)
		b.run()
		ok(b.over, "戰鬥會分出勝負（第 %d 場）" % (run.round_no + 1))
		var win := b.winner() == 0
		var feats := b.feats
		var found := b.found
		var purse := b.purse
		for u in run.party:
			var k: String = u.cls + ("/" + u.path if u.path else "")
			var sum: Array = _output.get_or_add(k, [0, 0]) # 傷害、場數：看哪個職業太弱或太強
			sum[0] += u.tally.dmg - spent.get(u, 0)
			sum[1] += 1
			if OS.has_environment("WHY") and u.tally.dmg - spent.get(u, 0) > 600: # 哪個搭配打得離譜
				print("  離譜 第 %d 場 %s 傷害 %d %s" % [run.round_no + 1, k, u.tally.dmg - spent.get(u, 0), u.sockets])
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
		var camp := run.win(contract, feats, found, purse)
		run.crown = false
		if run.event:
			var picks: Array = range(Events.TABLE[run.event].picks.size()).filter(func(i): return run.gold >= Events.TABLE[run.event].picks[i].get("price", 0))
			run.choose(picks[run.rng.randi() % picks.size()])
		while run.gem_picks:
			run.pick_gem(run.gem_picks[0])
		for k in run.stash.duplicate():
			_dress(run, k)
		if camp:
			run.take_boon(run.boon_offers[run.rng.randi() % run.boon_offers.size()])
			for u in run.party:
				if not lean.has(u):
					var ways: Array = Data.CLASSES[u.cls].paths.keys()
					lean[u] = ways[run.rng.randi() % ways.size()] if way == "" else ways[int(way)]
				run.take_all(u, lean[u])
				ok(Talents.suggest(u) == "" or run.points[u] == 0, "天賦點都花得掉")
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
		if not OS.has_environment("NOGEMS"):
			for u in run.party:
				run.fill_gems(u, OS.has_environment("ODD"))
	for k in met:
		_goals[k] = _goals.get(k, 0) + 1
	var n := run.round_no
	run.dispose()
	return n


# ---------- 天賦 ----------

func talents() -> void:
	var known := ["battle", "data", "unit", "brain", "run"].map(_code)
	for c in Data.CLASSES:
		var all := Talents.disc(c)
		ok(all.size() == 33, "每個圓盤 32 個天賦：" + c)
		for id in all:
			for to in all[id].links:
				ok(all[to].links.has(id), "連線是雙向的：%s %s" % [c, id])
			if all[id].has("perk"):
				var k: String = all[id].perk
				ok(known.any(func(s): return s.count('"%s"' % k) - int(s.contains('"%s": {"icon"' % k) or s.contains('"%s": {"name"' % k)) - s.count('"perk": "%s"' % k) - s.count('"big": "%s"' % k) > 0), "被動有接上：" + k)
		for alt in [false, true]:
			for lean in Data.CLASSES[c].paths:
				var r := Run.new()
				r.recruit([c], [alt])
				var u := r.party[0]
				var clean := Run.HERO_FIELDS.map(func(k): return var_to_str(u.get(k)))
				r.points[u] = 6
				r.take_all(u, lean)
				ok((u.talents.has(lean + ".big") or alt) and u.path == lean, "六點走得到大型天賦：%s %s" % [c, lean])
				r.points[u] = 40
				while r.points[u] > 0: # 每點一個都要有變化
					var id := Talents.suggest(u)
					if id == "":
						break
					var was := Run.HERO_FIELDS.filter(func(k): return k != "talents").map(func(k): return var_to_str(u.get(k)))
					r.take(u, id)
					ok(u.talents[-1] == id and Run.HERO_FIELDS.filter(func(k): return k != "talents").map(func(k): return var_to_str(u.get(k))) != was, "天賦有效果：%s %s" % [c, id])
				ok(u.talents.size() == 30, "除了兩個大型天賦都點得到：%s %d" % [c, u.talents.size()])
				ok(learnable(c).all(func(k): return u.skills.has(k) or Data.CLASSES[c].skills.has(k)), "四個流派的招式都學得到：" + c)
				r.gold = Run.RESPEC_PRICE
				r.respec(u)
				ok(r.gold == 0 and r.points[u] == 46, "重點退回全部點數：" + c)
				for i in clean.size():
					ok(var_to_str(u.get(Run.HERO_FIELDS[i])) == clean[i], "重點會完整還原：%s %s %s／%s" % [c, Run.HERO_FIELDS[i], u.get(Run.HERO_FIELDS[i]), clean[i]])
				r.dispose()


# ---------- 寶石 ----------

func gems() -> void:
	var code: String = _code("battle") + _code("gems").get_slice("# ---------- 標籤", 1) + _code("run") + _code("data")
	var used := {}
	Unit.bare = true # 幾千場小測試不用建模型
	for id in Gems.GEMS:
		var g: Dictionary = Gems.GEMS[id]
		ok(ResourceLoader.exists("res://icons/%s.svg" % g.icon) and Gems.KINDS.has(g.kind), "寶石圖示與種類：" + id)
		ok(g.has("auto") or code.contains('"%s"' % id) or (g.has("pow") and not g.has("bad")), "寶石有接上效果：" + id)
	var pairs := 0
	var tried := {}
	for c in Data.CLASSES:
		var r := Run.new()
		r.recruit([c, "fighter", "cleric", "ranger"])
		var u := r.party[0]
		u.lvl = 4
		u.skills = learnable(c)
		for k in ["attack"] + u.skills:
			var fit := Gems.GEMS.keys().filter(func(id): return Gems.fits(id, u, k))
			ok(k == "attack" or fit.size() >= 8, "每招至少有八顆寶石可以裝：%s %d" % [k, fit.size()])
			for id in fit:
				used[id] = true
				pairs += 1
				if not tried.has(id) or pairs % 5 == 0 or OS.has_environment("ALL"): # ALL=1 每種組合都跑，約多花兩分鐘
					tried[id] = true
					_try_gem(r, u, k, [id])
		r.dispose()
	ok(used.size() == Gems.GEMS.size(), "每顆寶石都有招式裝得下：%s" % [Gems.GEMS.keys().filter(func(id): return not used.has(id))])
	print("寶石 %d 顆，寶石與招式組合 %d 種" % [Gems.GEMS.size(), pairs])
	# 隨機兩三顆一起裝，不能互相打架
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	for i in 400:
		var c: String = Data.CLASSES.keys()[i % 8]
		var r := Run.new()
		r.recruit([c, "fighter", "cleric", "ranger"])
		var u := r.party[0]
		u.lvl = 4
		u.skills = learnable(c)
		u.perks = Data.CLASSES[c].paths.values().map(func(p): return p.big) + Data.CLASSES[c].paths.values().map(func(p): return p.perk)
		var k: String = u.skills[rng.randi() % u.skills.size()]
		u.holes[k] = true
		u.talents = Data.CLASSES[c].paths.keys().map(func(p): return p + ".big")
		var bag: Array = Gems.GEMS.keys()
		while bag:
			var id: String = bag.pop_at(rng.randi() % bag.size())
			if Gems.blocked(id, u, k) == "":
				u.sockets[k] = u.sockets.get(k, []) + [id]
		_try_gem(r, u, k, u.sockets[k])
		r.dispose()
	Unit.bare = false
	# 裝上、取下與掉落
	var r := Run.new()
	r.recruit(["wizard", "fighter", "cleric", "ranger"])
	var u := r.party[0]
	r.gems = ["echo", "chain", "aura", "triple", "chain"]
	r.socket(u, "fireball", "chain")
	ok(u.sockets.is_empty(), "連鎖裝不進範圍技")
	r.gold = 10
	r.drill(u, "missile")
	ok(u.holes.is_empty(), "錢不夠不能打孔")
	r.gold = 60
	r.drill(u, "missile")
	r.socket(u, "missile", "echo")
	ok(Gems.blocked("triple", u, "missile") == "每招最多 1 顆「施放」", "施放類一招一顆")
	r.socket(u, "missile", "chain")
	ok(Gems.blocked("chain", u, "missile") == "同一招不能裝兩顆一樣的" and r.gems.size() == 3, "同名不能重複")
	r.unsocket(u, "missile", "echo")
	ok(u.sockets == {"missile": ["chain"]} and r.gems.count("echo") == 1, "取下不會損壞")
	for i in 60:
		for id in r.roll_gems(4) + r.roll_gems(1, true):
			ok(r.party.any(func(x): return (["attack"] + x.skills).any(func(k): return Gems.fits(id, x, k))), "掉落的寶石一定有人用得上：" + id)
	r.gems = ["echo", "echo", "leech"]
	r.trade_gems(["echo", "echo", "echo"])
	ok(r.gems.size() == 3 and r.gem_picks.is_empty(), "不夠三顆不能換")
	r.trade_gems(["echo", "leech", "echo"])
	ok(r.gems.is_empty() and r.gem_picks.size() == 3, "三換一會給三個選項")
	r.pick_gem(r.gem_picks[1])
	ok(r.gems.size() == 1 and r.gem_picks.is_empty(), "三選一只能拿一顆")
	r.dispose()


## 用一次裝了寶石的招式，再過兩回合，檢查局面沒有壞掉
func _try_gem(r: Run, u: Unit, k: String, ids: Array) -> void:
	for x in r.party:
		x.refill()
		x.might = 1.0
	u.sockets = {k: ids}
	var b := make_battle(ids.hash() % 1000, r.party, 3, {}, {"mod": "none", "theme": "sand", "foes": ["orc", "orc", "goblin", "archer"]})
	b.units.filter(func(x): return x.team == 2).map(func(x): b.units.erase(x); x.free())
	b.surfaces.clear()
	var foes := b.units.filter(func(x): return x.team == 1)
	for i in foes.size():
		foes[i].position = b.arena.nearest_free(Vector3(-2.0 + 1.5 * i, 0, -1.4), b.others(foes[i]))
	u.position = b.arena.nearest_free(Vector3(0, 0, 0.3), b.others(u))
	r.party[1].position = b.arena.nearest_free(Vector3(1.6, 0, 0.8), b.others(r.party[1]))
	r.party[1].hp = 8
	b.active = u
	b.order = b.units.duplicate()
	b.turn_no = 2
	b._prelude()
	u.max_sp = 9
	for turn in 2:
		u.sp = 9
		u.begin_turn(false)
		b._due(u)
		if u.alive() and b.winner() < 0:
			var s := Data.resolve(u, Gems.raw(u, k), k)
			var spot := b.seek(u, s, u.position)
			if s.tgt == "ground" and (s.has("tp") or spot.is_empty()):
				spot = {"t": null, "p": b.arena.nearest_free(u.position + Vector3(0, 0, 4), b.others(u))}
			if b.afford(u, s) == "" and spot and b.check(u, s, spot.t, spot.p, u.position) == "":
				b.use(u, s, spot.t, spot.p)
				ok(s.cd == 0 or u.cool.get(k, 0) > 0 or not u.alive(), "用完會進冷卻：%s %s" % [k, ids])
				ok(u.sp >= 0, "能量不會變負的：%s %s" % [k, ids])
			elif s.has("auto") and foes.any(func(x): return x.alive()):
				var x: Unit = foes.filter(func(y): return y.alive())[0]
				b._answer(u, x, false)
				b._reactions()
		u.end_turn()
	for x in b.units:
		ok(x.hp >= 0 and x.hp <= x.max_hp and x.position.is_finite() and absf(x.position.x) < Arena.HALF + 1 and absf(x.position.z) < Arena.HALF + 1, "寶石不會弄壞局面：%s %s %s" % [k, ids, x.title])
	b._due(u)
	for x in r.party:
		b.remove_child(x)
	b.free()


## 一對多的乾淨場面，用來核對單一寶石的效果。回傳戰鬥，用完要 _shut
func _lab(r: Run, foes := 3, id := 1) -> Battle:
	var b := make_battle(id, r.party, 1, {}, {"mod": "none", "theme": "sand", "foes": ["orc"].slice(0, 1) + ["orc", "orc", "orc"].slice(0, foes - 1)})
	for x in b.units.duplicate():
		if x.team == 2:
			b.units.erase(x)
			x.free()
	b.surfaces.clear()
	for list in [b.arena.platforms, b.arena.ramps, b.arena.blocks]:
		list.clear()
	b.arena.top.fill(0.0)
	b.arena.grid.fill_solid_region(b.arena.grid.region, false)
	var n := 0
	for x in b.units:
		x.perks.clear()
		if x.team == 1:
			x.position = Vector3(-2.0 + 2.0 * n, 0, -2.0)
			x.max_hp = 1000
			x.hp = 1000
			x.ac = -50
			x.save = -50
			x.res = {}
			n += 1
	b.order = b.units.duplicate()
	b.turn_no = 2
	return b


func _shut(b: Battle, r: Run) -> void:
	for x in r.party:
		b.remove_child(x)
	b.free()
	r.dispose()


func _cast(b: Battle, u: Unit, k: String, t: Unit) -> void:
	b.active = u
	u.max_sp = 9
	u.sp = 9
	u.begin_turn(false)
	b.use(u, Data.resolve(u, Gems.raw(u, k), k), t, t.position)


## 每種寶石挑代表性的，核對說明寫的事真的發生
func gem_effects() -> void:
	var lab := func(cls: String, skill: String, ids: Array, body: Callable, foes := 3) -> void:
		for id in [1, 2, 3]: # 換幾個亂數種子，避免剛好
			var r := Run.new()
			r.recruit([cls, "fighter", "cleric", "ranger"])
			var u := r.party[0]
			if skill != "attack" and not u.skills.has(skill):
				u.skills.append(skill)
			var b := _lab(r, foes, id)
			for i in 3:
				r.party[i + 1].position = Vector3(-6 + i * 5, 0, 8)
			u.position = Vector3(-2, 0, 3)
			u.sockets = {skill: ids}
			var e := b.units.filter(func(x): return x.team == 1)
			body.call(b, u, e, r)
			_shut(b, r)
	lab.call("wizard", "icelance", ["comeback"], func(b, u, e, _r):
		_cast(b, u, "icelance", e[0])
		ok(e[0].hp < 1000 and u.cool.icelance == 2, "迴旋：打兩次並進冷卻")
		u.end_turn()
		ok(u.cool.icelance == 1 and b.afford(u, Data.resolve(u, Data.SKILLS.icelance, "icelance")).contains("冷卻"), "冷卻期間不能用")
		u.begin_turn(false)
		u.end_turn()
		ok(u.cool.is_empty(), "冷卻一回合後恢復"))
	lab.call("warlock", "drain", ["chain"], func(b, u, e, _r):
		_cast(b, u, "drain", e[0])
		ok(e.all(func(x): return x.hp < 1000), "連鎖會跳到另外兩名敵人"))
	lab.call("wizard", "missile", ["spray"], func(b, u, e, _r):
		_cast(b, u, "missile", e[0])
		ok(e.all(func(x): return x.hp < 1000), "齊射打到三名敵人"))
	lab.call("wizard", "missile", ["fork"], func(b, u, e, _r):
		_cast(b, u, "missile", e[0])
		ok(e[1].hp < 1000 and e[1].hp > e[0].hp, "分裂濺到旁邊而且較輕"))
	lab.call("wizard", "fireball", ["rain"], func(b, u, e, _r):
		e[2].position = Vector3(5, 0, -4)
		_cast(b, u, "fireball", e[0])
		ok(e[2].hp < 1000, "碎雨會落到遠處的敵人"))
	lab.call("wizard", "fireball", ["after"], func(b, u, e, _r):
		_cast(b, u, "fireball", e[0])
		var had: int = e[0].hp
		u.end_turn()
		b._due(u)
		ok(e[0].hp < had, "餘音下回合再放一次"))
	lab.call("wizard", "fireball", ["charge"], func(b, u, e, _r):
		_cast(b, u, "fireball", e[0])
		ok(e[0].hp == 1000, "蓄力當下不放")
		u.end_turn()
		b._due(u)
		ok(e[0].hp < 1000 and b.pending.is_empty(), "蓄力下回合才放"))
	lab.call("wizard", "fireball", ["totem"], func(b, u, e, _r):
		_cast(b, u, "fireball", e[0])
		var had: int = e[0].hp + e[1].hp + e[2].hp
		ok(b.totems.size() == 1 and b.minions(u) == 0 and not b.order.has(b.totems[0].unit), "圖騰不佔行動順序")
		for i in 3:
			u.end_turn()
			b._due(u)
		ok(e[0].hp + e[1].hp + e[2].hp < had and b.totems.is_empty(), "圖騰會自己放三次就消失"))
	lab.call("wizard", "fireball", ["orbit"], func(b, u, e, _r):
		u.position = Vector3(-1, 0, -0.5)
		var s := Data.resolve(u, Data.SKILLS.fireball, "fireball")
		ok(s.tgt == "self" and s.has("foes"), "隨身領域圍繞自己")
		_cast(b, u, "fireball", u)
		var had: int = e[0].hp
		u.end_turn()
		b._due(u)
		ok(had < 1000 and e[0].hp < had, "隨身領域每回合一次"))
	lab.call("fighter", "attack", ["topple"], func(b, u, e, _r):
		ok(Gems.fits("topple", u, "attack"), "普通攻擊也能裝")
		u.position = e[0].position + Vector3(0, 0, 1.5)
		u.hit = 60
		for i in 20:
			b._apply(u, Data.resolve(u, Data.attack(u), "attack"), e[0], u.position)
		ok(e[0].has("prone"), "絆足命中後倒地"))
	lab.call("wizard", "missile", ["tocold"], func(b, u, e, _r):
		e[0].res = {"cold": 0.0}
		var s := Data.resolve(u, Data.SKILLS.missile, "missile")
		ok(s.elem == "cold" and b.expected(u, s, e[0], u.position) == 0, "寒霜改屬性，會吃免疫")
		u.sockets = {"missile": ["pure"]}
		e[0].res = {"bolt": 0.0}
		ok(b.expected(u, Data.resolve(u, Data.SKILLS.missile, "missile"), e[0], u.position) > 0, "純粹無視抗性")
		u.sockets = {"missile": ["bane"]}
		e[0].res = {"holy": 1.5, "bolt": 0.5}
		ok(b.elem_on(Data.resolve(u, Data.SKILLS.missile, "missile"), e[0]) == "holy", "剋制挑弱點"))
	lab.call("fighter", "expose", ["finisher"], func(b, u, e, _r):
		var s := Data.resolve(u, Data.SKILLS.expose, "expose")
		ok(is_equal_approx(b.power(u, s, e[0], u.position), 0.8), "補刀：滿血減兩成")
		e[0].hp = 300
		ok(is_equal_approx(b.power(u, s, e[0], u.position), 1.5), "補刀：低血加五成"))
	lab.call("fighter", "expose", ["swan"], func(b, u, e, _r):
		u.position = e[0].position + Vector3(0, 0, 1.5)
		_cast(b, u, "expose", e[0])
		ok(b.afford(u, Data.resolve(u, Data.SKILLS.expose, "expose")) != "", "絕唱每場一次"))
	lab.call("wizard", "fireball", ["bloodprice"], func(b, u, e, _r):
		var s := Data.resolve(u, Data.SKILLS.fireball, "fireball")
		ok(s.sp == 0 and s.hp_cost > 0.1, "血祭改付生命"))
	lab.call("cleric", "cure", ["judge"], func(b, u, e, r):
		_cast(b, u, "cure", e[0])
		ok(e[0].hp < 1000, "聖罰能傷敵")
		r.party[1].hp = 5
		_cast(b, u, "cure", r.party[1])
		ok(r.party[1].hp > 5, "聖罰照樣能治療"))
	lab.call("cleric", "cure", ["overflow"], func(b, u, _e, r):
		_cast(b, u, "cure", r.party[1])
		ok(r.party[1].temp > 0, "滿溢變護盾"))
	lab.call("cleric", "cure", ["slowheal"], func(b, u, _e, r):
		r.party[1].hp = 5
		_cast(b, u, "cure", r.party[1])
		ok(r.party[1].hp == 5 and r.party[1].hot[1] == 3, "緩釋分三回合")
		b._upkeep(r.party[1])
		ok(r.party[1].hp > 5 and r.party[1].hot[1] == 2, "緩釋會跳治療"))
	lab.call("cleric", "cure", ["healchain"], func(b, u, _e, r):
		for x in r.party:
			x.hp = 5
			x.position = Vector3(x.position.x / 3, 0, 6)
		_cast(b, u, "cure", r.party[1])
		ok(r.party.filter(func(x): return x.hp > 5).size() == 3, "治療鏈救三個人"))
	lab.call("cleric", "bless", ["standard"], func(b, u, _e, r):
		r.party[1].position = u.position + Vector3(2, 0, 0)
		_cast(b, u, "bless", u)
		ok(r.party[1].has("bless"), "戰旗範圍內有祝福")
		r.party[1].position = Vector3(12, 0, 8)
		b._zones()
		ok(not r.party[1].has("bless"), "走出戰旗就失效"))
	lab.call("cleric", "bless", ["aura"], func(b, u, _e, r):
		r.party[1].position = u.position + Vector3(2, 0, 0)
		b._prelude()
		ok(r.party[1].has("bless") and b.afford(u, Data.resolve(u, Data.SKILLS.bless, "bless")) != "", "常駐光環自動生效"))
	lab.call("ranger", "wolfcall", ["swarm"], func(b, u, _e, _r):
		_cast(b, u, "wolfcall", u)
		ok(b.minions(u) == 2 and b.units[-1].might < 0.7, "成群召喚兩隻較弱的"))
	lab.call("ranger", "wolfcall", ["opening"], func(b, u, _e, _r):
		u.sp = 5
		b._prelude()
		ok(b.minions(u) == 1 and u.sp < 5, "開場詠唱自動召喚並付能量"))
	lab.call("fighter", "expose", ["riposte"], func(b, u, e, _r):
		u.position = e[0].position + Vector3(0, 0, 1.5)
		u.sp = 5
		b.active = e[0]
		b._apply(e[0], Data.resolve(e[0], Data.attack(e[0]), "attack"), u, e[0].position)
		ok(b._react.size() == 1 or not u.alive(), "以牙還牙會排入反擊")
		b._reactions()
		ok(u.sp < 5 and b._react.is_empty(), "反擊照付能量"))
	lab.call("wizard", "fireball", ["cataclysm"], func(b, u, e, r):
		for x in r.party:
			x.max_hp = 900
			x.hp = 900
		_cast(b, u, "fireball", e[0])
		ok(r.party[1].hp < 900 and e.all(func(x): return x.hp < 1000), "天災敵我不分"))
	lab.call("wizard", "fireball", ["havoc"], func(b, u, e, r):
		ok(not Gems.fits("havoc", u, "fireball"), "本來就會誤傷的不能裝無差別"))
	lab.call("fighter", "expose", ["duet"], func(b, u, e, _r):
		u.position = e[0].position + Vector3(0, 0, 1.5)
		u.skills = ["expose", "nail"]
		_cast(b, u, "expose", e[0])
		ok(u.sp == 7, "雙招付兩招的能量"))
	lab.call("fighter", "expose", ["reap"], func(b, u, e, _r):
		u.position = e[0].position + Vector3(0, 0, 1.5)
		u.hit = 90
		e[0].hp = 190
		for i in 5:
			if e[0].alive():
				b._apply(u, Data.resolve(u, Data.SKILLS.expose, "expose"), e[0], u.position)
		ok(not e[0].alive(), "收命處決低血目標"))
	lab.call("wizard", "fireball", ["scorch"], func(b, u, e, _r):
		_cast(b, u, "fireball", e[0])
		ok(b.surfaces.any(func(sf): return sf.id == "fire"), "焦土留下火焰")
		u.sockets = {"fireball": ["detonate"]}
		var s := Data.resolve(u, Data.SKILLS.fireball, "fireball")
		ok(b.aimed(u, s, e[0], e[0].position, u.position).n == s.n + 2, "引爆地面多兩顆骰")
		_cast(b, u, "fireball", e[0])
		ok(not b.surfaces.any(func(sf): return sf.id == "fire"), "引爆會用掉地面"))
	lab.call("fighter", "charge", ["runthrough"], func(b, u, e, _r):
		u.position = Vector3(-2, 0, 2)
		_cast(b, u, "charge", e[0])
		ok(u.position.z < e[0].position.z, "穿身斬停在目標身後"), 1)
	lab.call("wizard", "misty", ["twostep"], func(b, u, _e, r):
		r.party[1].position = u.position + Vector3(1.5, 0, 0)
		b.active = u
		u.sp = 9
		u.begin_turn(false)
		b.use(u, Data.resolve(u, Data.SKILLS.misty, "misty"), null, Vector3(-2, 0, 9))
		ok(Arena.flat(r.party[1].position, u.position) < 3.0, "雙人迷蹤帶著隊友"))
	lab.call("rogue", "blink", ["double"], func(b, u, _e, _r):
		b.active = u
		u.sp = 9
		u.begin_turn(false)
		b.use(u, Data.resolve(u, Data.SKILLS.blink, "blink"), null, Vector3(-2, 0, 8))
		ok(b.decoys.size() == 1 and b.minions(u) == 0, "分身留在原地")
		for i in 2:
			b._due(u)
		ok(b.decoys.is_empty() and b.winner() == -1, "分身兩回合後消失"))
	lab.call("wizard", "fireball", ["souldrink"], func(b, u, e, r):
		for x in e:
			x.hp = 1
		u.souls = {"fireball": 7}
		_cast(b, u, "fireball", e[1])
		ok(u.souls.fireball > 7, "飲魂累積擊倒數")
		r.gems = []
		r.unsocket(u, "fireball", "souldrink")
		ok(u.souls.is_empty(), "取下就歸零"))
	lab.call("wizard", "fireball", ["relay"], func(b, u, e, r):
		u.position = Vector3(0, 0, 14)
		var s := Data.resolve(u, Data.SKILLS.fireball, "fireball")
		s.rng = 8.0
		r.party[1].position = Vector3(0, 0, 4)
		ok(b._check(u, s, null, e[1].position, u.position) != "" and b.check(u, s, null, e[1].position, u.position) == "", "借位從隊友身上放"))
	lab.call("fighter", "expose", ["bounty"], func(b, u, e, _r):
		u.position = e[0].position + Vector3(0, 0, 1.5)
		u.hit = 90
		e[0].hp = 1
		for i in 5:
			if e[0].alive():
				b._apply(u, Data.resolve(u, Data.SKILLS.expose, "expose"), e[0], u.position)
		ok(b.purse == 3, "淘金進帳"))
	lab.call("fighter", "expose", ["height"], func(b, u, e, _r):
		var s := Data.resolve(u, Data.SKILLS.expose, "expose")
		ok(is_equal_approx(b.power(u, s, e[0], e[0].position + Vector3(0, 1.2, 1)), 1.35) and is_equal_approx(b.power(u, s, e[0], u.position), 1.0), "居高臨下看高低差"))
	lab.call("barbarian", "leap", ["skyfall"], func(b, u, e, _r):
		var s := Data.resolve(u, Data.SKILLS.leap, "leap")
		ok(b.aimed(u, s, e[0], e[0].position, Vector3(0, 1.2, 0)).scale == 2.0 and b.aimed(u, s, e[0], e[0].position, Vector3.ZERO).scale == 1.0, "天降從高處加倍"))
	lab.call("rogue", "throat", ["coldblood"], func(b, u, e, _r):
		var s := Data.resolve(u, Data.SKILLS.throat, "throat")
		u.status["hidden"] = 2
		ok(b.aimed(u, s, e[0], e[0].position, u.position).n == s.n * 2, "見血封喉隱身時骰子加倍"))
	lab.call("ranger", "packhunt", ["whistle"], func(b, u, e, _r):
		b._summon(u, "packwolf", 1)
		b.units[-1].hit = 90
		b.units[-1].position = e[0].position + Vector3(0, 0, 1.5)
		var had: int = e.reduce(func(sum, x): return sum + x.hp, 0)
		_cast(b, u, "packhunt", u)
		if e[0].hp == 1000: # 擲出 1 會落空
			b._whistle(u)
		ok(e.reduce(func(sum, x): return sum + x.hp, 0) < had, "指揮哨讓座狼立刻咬人"))
	lab.call("cleric", "cure", ["calm"], func(_b, u, _e, _r):
		u.sockets = {"cure": ["bond"]}
		var had: int = Data.resolve(u, Data.SKILLS.cure, "cure").cd
		u.sockets = {"cure": ["bond", "calm"]}
		ok(had == 1 and Data.resolve(u, Data.SKILLS.cure, "cure").cd == 0, "冷靜抵掉冷卻"))
	lab.call("fighter", "wall", ["fort"], func(b, u, e, r):
		r.party[1].position = u.position + Vector3(1.5, 0, 0)
		var s := Data.resolve(e[0], Data.SKILLS.fireball, "fireball")
		_cast(b, u, "wall", u)
		var safe: float = b.expected(e[0], s, r.party[1], e[0].position)
		r.party[1].forted = false
		ok(is_equal_approx(safe * 2, b.expected(e[0], s, r.party[1], e[0].position)), "移動堡壘讓範圍傷害減半"))
	lab.call("wizard", "missile", ["unison"], func(b, u, e, r):
		r.party[1].position = e[0].position + Vector3(0, 0, 1.5)
		r.party[1].hit = 90
		b.active = u
		var had: int = r.party[1].tally.dmg
		for i in 3:
			_cast(b, u, "missile", e[0])
		ok(r.party[1].tally.dmg > had, "齊心讓隊友跟著打"))
	# 場上的寶石
	var r := Run.new()
	r.recruit(["fighter", "rogue", "cleric", "ranger"])
	var b := make_battle(1, r.party, 2, {}, {"mod": "none", "theme": "sand", "foes": ["orc"], "gem": "echo"})
	ok(b.gem_at.id == "echo", "場上有寶石")
	r.party[1].position = b.gem_at.pos
	b.grab(r.party[1])
	ok(b.found == ["echo"] and b.gem_at.is_empty(), "踩到就撿起來")
	_shut(b, r)


## 大型天賦挑幾個核對
func big_talents() -> void:
	var lab := func(cls: String, perk: String, body: Callable) -> void:
		var r := Run.new()
		r.recruit([cls, "fighter", "cleric", "ranger"])
		var u := r.party[0]
		u.skills = learnable(cls)
		var b := _lab(r)
		for i in 3:
			r.party[i + 1].position = Vector3(-6 + i * 5, 0, 8)
		u.position = Vector3(0, 0, -0.5)
		u.perks = [perk]
		u.hit = 60
		body.call(b, u, b.units.filter(func(x): return x.team == 1), r)
		_shut(b, r)
	lab.call("fighter", "upheaval", func(b, u, e, _r):
		_cast(b, u, "trip", u)
		ok(e.filter(func(x): return x.has("prone")).size() >= 2, "天翻地覆絆倒一圈"))
	lab.call("fighter", "ironwall", func(b, u, e, _r):
		u.temp = 50
		var had: int = e[1].hp
		b._apply(e[1], Data.resolve(e[1], Data.attack(e[1]), "attack"), u, e[1].position)
		ok(b._react.size() == 1, "鐵壁反擊排入")
		b._reactions()
		ok(e[1].hp <= had and u.used.ironwall == 1, "鐵壁反擊有還手"))
	lab.call("fighter", "headsman", func(b, u, e, _r):
		e[1].hp = 1
		_cast(b, u, "execute", e[1])
		ok(e[1].alive() or (u.action == 1 and u.sp == 9), "連環處決返還動作與能量"))
	lab.call("wizard", "combust", func(b, u, e, _r):
		u.position = Vector3(0, 0, 5)
		e[0].status["burn"] = 2
		_cast(b, u, "fireball", e[0])
		ok(not e[0].has("burn"), "引爆用掉燃燒"))
	lab.call("ranger", "wolfpack", func(b, u, _e, _r):
		_cast(b, u, "wolfcall", u)
		ok(b.minions(u) == 2, "狼群一次兩頭"))
	lab.call("warlock", "contagion", func(b, u, e, _r):
		b.afflict(e[0], "hex", 3, u)
		b.hurt(e[0], 9999, u, "")
		ok(e[1].has("hex") and e[2].has("hex"), "詛咒蔓延給兩人"))
	lab.call("cleric", "intercede", func(b, u, _e, r):
		b.afflict(r.party[1], "bless", 3, u)
		b.hurt(r.party[1], 9999, null, "")
		ok(r.party[1].hp == 1 and not r.party[1].has("bless"), "代禱救一命")
		b.hurt(r.party[1], 9999, null, "")
		ok(not r.party[1].alive(), "代禱每場一次"))
	lab.call("monk", "redirect", func(b, u, e, _r):
		u.ac = 99
		for i in 4:
			b._apply(e[1], Data.resolve(e[1], Data.attack(e[1]), "attack"), u, e[1].position)
		ok(e[1].has("prone") and u.used.redirect == 2, "借力打力讓落空的人倒地"))
	lab.call("cleric", "holyland", func(b, u, e, _r):
		_cast(b, u, "sanctum", u)
		var sf: Dictionary = b.surfaces.filter(func(x): return x.id == "holy")[0]
		var had: int = e[1].hp
		b._enter(e[1], sf, true)
		ok(e[1].hp < had, "神聖領地燙敵人"))
	lab.call("monk", "traceless", func(b, u, _e, _r):
		_cast(b, u, "windstep", u)
		ok(u.bonus == 1 and b.afford(u, Data.resolve(u, Data.SKILLS.windstep, "windstep")) != "", "無影不花附贈動作，每回合一次"))


func _code(file: String) -> String:
	return FileAccess.get_file_as_string("res://scripts/%s.gd" % file)
