class_name Run
extends RefCounted
## 一輪挑戰的進度：隊伍、金幣、道具、場次、下一場的挑戰選項，以及營地裡的購買與升級規則。

const CAMP_EVERY := 3
const PATH_LEVEL := 2
const REROLL_PRICE := 20
const SHOP_SIZE := 6
const ITEM_MAX := 2 # 每種道具全隊最多帶幾份：少而強，不用囤
const SAVE_VERSION := 1
const HERO_FIELDS := ["title", "lvl", "max_hp", "max_sp", "ac", "hit", "dmg", "init", "save", "speed", "leech",
	"skills", "weapon_lv", "armor_lv", "gear", "perks", "path", "tally", "mastery",
	"crit", "start_temp", "shove_far", "cure", "area", "reach"]
const EXTRA_FIELDS := ["difficulty", "stash", "contracts", "boons", "boon_offers"] # 舊存檔沒有這些，讀不到就用預設

static var save_path := "user://save.dat" # 測試會改成別的檔，不碰玩家存檔

var rng := RandomNumberGenerator.new()
var difficulty := "normal"
var party: Array[Unit] = []
var gold := 60
var items := {"heal": 1, "ether": 0, "bomb": 1, "oil": 1, "haste": 0, "scroll": 0}
var round_no := 0 # 已打贏的場數
var offers: Array = [] # 本次營地販售的裝備
var stash: Array = [] # 背包：還沒穿上的裝備
var loot: Array = [] # 剛打贏的這場掉了什麼，只給畫面看
var boons: Array = [] # 已得到的祝福
var boon_offers: Array = [] # 等著三選一的祝福
var points := {} # 每位英雄尚未使用的升級點
var contracts: Array = [] # 下一場可選的挑戰


## alts 和 classes 一一對應：true 表示用另一套起手技能
func recruit(classes: Array, alts := []) -> void:
	for i in classes.size():
		var id: String = classes[i]
		var u := Unit.make(id, Data.CLASSES[id], 0)
		if i < alts.size() and alts[i]:
			u.skills = Data.CLASSES[id].alt.duplicate()
		if classes.count(id) > 1:
			u.title += " " + str(party.filter(func(x): return x.cls == id).size() + 1)
		party.append(u)


# ---------- 挑戰 ----------

func make_contracts() -> void:
	contracts = []
	var n := round_no + 1
	var mods := ["none"]
	if Data.is_boss_round(n):
		mods = ["boss"]
	elif n > 1:
		var pool := ["powder", "winter", "fog"] + (["swamp", "bloodmoon", "elite", "horde"] if n >= 4 else [])
		for i in 2:
			mods.append(pool.pop_at(rng.randi() % pool.size()))
	for m in mods:
		var c := make_contract(n, m)
		var plans := tactics_for(c.foes).filter(func(k): return not contracts.any(func(o): return o.tactic == k)) if n > 1 else []
		c.tactic = plans[rng.randi() % plans.size()] if plans else ""
		var team := Data.squad_in(c.foes)
		if team and plans.has(Data.SQUADS[team].plan) and rng.randf() < 0.5:
			c.tactic = Data.SQUADS[team].plan
		contracts.append(c)


## 這批敵人做得到哪些戰術：至少兩個聽得懂的，消耗還要有遠程
static func tactics_for(foes: Array) -> Array:
	var smart := foes.filter(func(k): return Data.ENEMIES[k].get("wits", 2) > 1)
	if smart.size() < 2:
		return []
	var far := smart.filter(func(k): return Data.ENEMIES[k].atk[2] > 3).size()
	return Data.TACTICS.keys().filter(func(k): return k != "kite" or (far > 0 and far < foes.size()))


func make_contract(n: int, m: String) -> Dictionary:
	var elites := 2 if m == "elite" else (rng.randi_range(0, 1 + n / 9) if n >= 5 else 0)
	var theme: String = {"winter": "snow", "swamp": "crypt", "bloodmoon": "ember"}.get(m, "")
	if theme == "":
		theme = Data.THEMES.keys()[rng.randi() % Data.THEMES.size()] if n > 1 else "sand"
	return {"mod": m, "theme": theme, "elites": elites, "foes": Data.wave(n, rng, m),
		"gold": roundi(Data.gold_for(n) * Data.MODS[m].gold) + elites * 12}


## 剛打贏的這場新達成哪些局外目標；要在 win 之前問
func goals(contract: Dictionary, feats: Array) -> Array:
	var boss: bool = contract.mod == "boss"
	var met := {
		"start": boss,
		"venom": feats.size() >= 4,
		"ram": boss and feats.has("trick"),
		"blood": boss and not party.any(func(u): return u.cls == "cleric"),
		"iron": boss and round_no + 1 >= 9,
	}
	return Data.UNLOCKS.keys().filter(func(k): return met[k] and not Settings.unlocked.has(k))


## 打贏一場後結算；回傳是否該進營地
func win(contract := {}, feats := []) -> bool:
	round_no += 1
	gold += prize(contract) + tips(contract, feats)
	var m: String = contract.get("mod", "none")
	loot = [roll_gear(2 if m == "boss" else 0)]
	stash.append(loot[0])
	if Data.MODS[m].has("prize") or m == "boss":
		loot.append(roll_gear(1))
		stash.append(loot[1])
	if round_no % CAMP_EVERY == 0:
		for u in party:
			u.level_up()
			points[u] = 1
		_stock()
		_roll_boons()
		make_contracts()
		return true
	for u in party: # 場間只有小休息
		u.status.clear()
		u.temp = 0
		u.hp = mini(u.max_hp, u.hp + roundi(u.max_hp * (0.5 if boons.has("vigor") else 0.3)))
		if boons.has("vigor"):
			u.sp = mini(u.max_sp, u.sp + 1)
	make_contracts()
	return false


## 這場實際拿到的金幣
func prize(contract: Dictionary) -> int:
	return roundi(contract.get("gold", Data.gold_for(round_no)) * (1.3 if boons.has("fame") else 1.0) * (1.25 if party.any(func(u): return u.perk("miser")) else 1.0))


## 觀眾為精彩打法多給的錢
func tips(contract: Dictionary, feats: Array) -> int:
	return feats.reduce(func(sum, k): return sum + roundi(prize(contract) * Data.FEATS[k].gold), 0)


func _roll_boons() -> void:
	var pool := Data.BOONS.keys().filter(func(k): return Settings.open(Data.BOONS[k]) and (Data.BOONS[k].has("stat") or not boons.has(k)))
	boon_offers = []
	for i in 3:
		boon_offers.append(pool.pop_at(rng.randi() % pool.size()))


func take_boon(id: String) -> void:
	if not boon_offers.has(id):
		return
	boon_offers = []
	boons.append(id)
	var b: Dictionary = Data.BOONS[id]
	for u in party:
		if b.has("perk"):
			u.perks.append(b.perk)
		elif b.has("stat"):
			u.set(b.stat, u.get(b.stat) + b.v)
		u.refill()


## 抽一件裝備。floor 是最低稀有度；武器只出隊伍用得到的，已經有的傳奇不會再出
func roll_gear(least := 0) -> Dictionary:
	var odds := [maxi(15, 60 - 5 * round_no), 30, 8 + 2 * round_no, 3 + round_no]
	for i in least:
		odds[i] = 0
	var rare := rng.rand_weighted(PackedFloat32Array(odds))
	var team := party.map(func(u): return u.cls)
	var g := {"slot": Data.SLOTS.keys()[rng.randi() % Data.SLOTS.size()], "rare": rare, "mods": {}, "perk": "", "legend": "", "cls": ""}
	if rare == 3:
		var have := []
		for x in stash + offers:
			have.append(x.legend)
		for u in party:
			for x in u.gear.values():
				have.append(x.legend)
		var pool := Data.LEGENDS.keys().filter(func(k): return not have.has(k) and (not Data.LEGENDS[k].has("cls") or team.has(Data.LEGENDS[k].cls)))
		if pool.is_empty():
			g.rare = 2
		else:
			g.legend = pool[rng.randi() % pool.size()]
			var l: Dictionary = Data.LEGENDS[g.legend]
			g.slot = l.slot
			g.cls = l.get("cls", "")
			g.perk = l.get("perk", "")
			g.mods = l.get("mods", {}).duplicate()
	if g.slot == "weapon" and g.cls == "":
		g.cls = team[rng.randi() % team.size()]
	var kind: Dictionary = Data.SLOTS[g.slot]
	if g.rare == 2:
		var perks := fresh(g, "perk")
		g.perk = perks[rng.randi() % perks.size()]
	for i in Data.RARES[g.rare].stats:
		var stats := fresh(g)
		var k: String = stats[rng.randi() % stats.size()]
		g.mods[k] = _roll_value(k, rng.rand_weighted(PackedFloat32Array(Data.tier_odds(k, round_no))))
	return g


## 這件裝備還抽得到哪些詞條，已經有的不算；k 是 "perk" 就列特效
func fresh(g: Dictionary, k := "") -> Array:
	var kind: Dictionary = Data.SLOTS[g.slot]
	if k == "perk":
		return kind.perks.filter(func(x): return x != g.perk and Settings.open(Data.GATED.get(x, {})))
	var far: bool = g.slot == "weapon" and Data.CLASSES[g.cls].atk[2] > 2.5
	return (kind.stats + (["reach"] if far else [])).filter(func(x): return not g.mods.has(x))


## at 是 STATS 裡 t 的第幾格，0 就是 T1
func _roll_value(k: String, at: int) -> Variant:
	var v: Array = Data.STATS[k].t[at]
	return snappedf(rng.randf_range(v[0], v[1]), 0.1) if v[0] is float else rng.randi_range(v[0], v[1])


func _stock() -> void:
	offers = []
	for i in SHOP_SIZE:
		offers.append(roll_gear())


# ---------- 升級 ----------

func can_choose_path(u: Unit) -> bool:
	return u.lvl >= PATH_LEVEL and u.path == ""


func upgrades(u: Unit) -> Array:
	var c: Dictionary = Data.CLASSES[u.cls]
	var out := []
	if can_choose_path(u): # 流派另外送一個技能，一定比單項加成划算
		for k in c.paths:
			var p: Dictionary = c.paths[k]
			out.append({"id": k, "kind": "path", "icon": Data.SKILLS[p.skills[0]].icon, "name": "流派：" + p.name,
				"desc": "%s\n立刻學會「%s」，之後可學「%s」。" % [Data.perk_text(p.perk), Data.SKILLS[p.skills[0]].name, Data.SKILLS[p.skills[1]].name]})
	var known: Array = c.skills + (c.paths[u.path].skills if u.path else [])
	for k in known:
		if not u.skills.has(k):
			out.append({"id": k, "kind": "skill", "icon": Data.SKILLS[k].icon, "name": "學會「%s」" % Data.SKILLS[k].name, "desc": Data.SKILLS[k].desc})
	out.append({"id": "dmg", "kind": "stat", "icon": "fist", "name": "力量", "desc": "傷害 +2、命中 +1"})
	out.append({"id": "hp", "kind": "stat", "icon": "heart", "name": "體魄", "desc": "最大生命 +10"})
	out.append({"id": "ac", "kind": "stat", "icon": "shield", "name": "敏捷", "desc": "防禦 +1、移動 +1 公尺"})
	out.append({"id": "sp", "kind": "stat", "icon": "star", "name": "專注", "desc": "最大能量 +1、豁免 +1"})
	for k in u.skills:
		if Data.SKILLS.has(k) and not u.mastery.has(k):
			var ways := Data.masteries(k)
			for w in ways:
				out.append({"id": "%s:%s" % [k, w], "kind": "mastery", "icon": Data.SKILLS[k].icon, "name": "精通「%s」" % Data.SKILLS[k].name, "desc": ways[w], "skill": k})
	return out


func upgrade(u: Unit, id: String) -> void:
	if points.get(u, 0) < 1:
		return
	points[u] -= 1
	var paths: Dictionary = Data.CLASSES[u.cls].paths
	if paths.has(id):
		u.path = id
		u.perks.append(paths[id].perk)
		u.skills.append(paths[id].skills[0])
	else:
		match id:
			"dmg":
				u.dmg += 2
				u.hit += 1
			"hp": u.max_hp += 10
			"ac":
				u.ac += 1
				u.speed += 1
			"sp":
				u.max_sp += 1
				u.save += 1
			_:
				if id.contains(":"):
					var part := id.split(":")
					u.mastery[part[0]] = part[1]
				else:
					u.skills.append(id)
	u.refill()


# ---------- 商店 ----------

func pay(price: int) -> bool:
	if gold < price:
		return false
	gold -= price
	return true


func weapon_price(u: Unit) -> int:
	return 50 + 35 * u.weapon_lv


func armor_price(u: Unit) -> int:
	return 60 + 45 * u.armor_lv


func buy_weapon(u: Unit) -> void:
	if pay(weapon_price(u)):
		u.weapon_lv += 1
		u.hit += 1
		u.dmg += 1


func buy_armor(u: Unit) -> void:
	if pay(armor_price(u)):
		u.armor_lv += 1
		u.ac += 1


func buy_item(id: String) -> void:
	if items[id] < ITEM_MAX and pay(Data.ITEMS[id].price):
		items[id] += 1


## 鐵匠改裝：k 是數值詞條或 "perk"，up 是升一級，否則重骰成別種。
## 第一次改哪條，這件以後就只能改那條（g.fix）；g.works 是改過幾次，越改越貴
static func work_price(g: Dictionary, up: bool) -> int:
	var n: int = g.get("works", 0)
	return 50 + 40 * n if up else 30 + 20 * n


## 不能改的原因，可以改就是空字串；不看錢夠不夠
func work_block(g: Dictionary, k: String, up: bool) -> String:
	if g.get("fix", k) != k:
		return "已選定別條"
	if k == "perk":
		return "特效沒有級別" if up else "獨特效果不能改" if g.legend else "" if g.perk else "沒有特效"
	var t := Data.tier(g, k) if g.mods.has(k) else 0
	if t == 0:
		return "固定數值不能改"
	if not up:
		return ""
	if t == 1:
		return "已是最高級"
	var need := Data.tier_round(k, t - 1)
	return "" if round_no >= need else "打贏 %d 場後開放" % need


func work(g: Dictionary, k: String, up: bool) -> bool:
	var who := party.filter(func(u): return _find(u.gear.values(), g) >= 0)
	if (who.is_empty() and _find(stash, g) < 0) or work_block(g, k, up) or not pay(work_price(g, up)):
		return false
	if who: # 先脫下舊數值，改完再穿回去
		_apply_gear(who[0], g, -1)
	var now := k
	if k == "perk":
		var perks := fresh(g, "perk")
		g.perk = perks[rng.randi() % perks.size()]
	elif up:
		g.mods[k] = _roll_value(k, Data.tier(g, k) - 2)
	else:
		var stats := fresh(g)
		now = stats[rng.randi() % stats.size()]
		var mods := {} # 重建一份，新詞條才會留在原本的位置，名字也跟著對
		for x in g.mods:
			if x == k:
				mods[now] = _roll_value(now, rng.rand_weighted(PackedFloat32Array(Data.tier_odds(now, round_no))))
			else:
				mods[x] = g.mods[x]
		g.mods = mods
	g.fix = now
	g.works = g.get("works", 0) + 1
	if who:
		_apply_gear(who[0], g, 1)
		who[0].refill() # 只有營地能改裝，本來就是滿的
	return true


## 找同一件，不是找內容一樣的：兩件相同的裝備若認錯，改一件會連另一件一起變
static func _find(list: Array, g: Dictionary) -> int:
	for i in list.size():
		if is_same(list[i], g):
			return i
	return -1


func can_wear(u: Unit, g: Dictionary) -> bool:
	return g.cls == "" or g.cls == u.cls


## 這件裝備能放的欄位；戒指有兩格
static func slots_for(g: Dictionary) -> Array:
	return ["ring1", "ring2"] if g.slot == "ring" else [g.slot]


## 還空著的欄位，沒有就是空字串
func free_slot(u: Unit, g: Dictionary) -> String:
	for k in slots_for(g):
		if not u.gear.has(k):
			return k
	return ""


## 從背包穿上；at 空著就挑空欄，都滿了換第一格。換下的回背包
func wear(u: Unit, g: Dictionary, at := "") -> void:
	if at == "":
		at = free_slot(u, g)
		if at == "":
			at = slots_for(g)[0]
	if _find(stash, g) < 0 or not can_wear(u, g) or not slots_for(g).has(at):
		return
	take_off(u, at)
	stash.remove_at(_find(stash, g))
	u.gear[at] = g
	_apply_gear(u, g, 1)


func take_off(u: Unit, at: String) -> void:
	if not u.gear.has(at):
		return
	var g: Dictionary = u.gear[at]
	u.gear.erase(at)
	stash.append(g)
	_apply_gear(u, g, -1)


## 只加生命與能量上限、不補滿，不然反覆穿脫就能免費恢復
static func _apply_gear(u: Unit, g: Dictionary, way: int) -> void:
	for k in g.mods:
		u.set(k, u.get(k) + g.mods[k] * way)
	if g.perk:
		if way > 0:
			u.perks.append(g.perk)
		else:
			u.perks.erase(g.perk) # 只拿掉一份，流派或祝福給的同名效果還在
	u.hp = mini(u.hp, u.max_hp)
	u.sp = mini(u.sp, u.max_sp)


## 買來先放背包；u 的那一欄還空著就直接穿上
func buy_gear(u: Unit, g: Dictionary) -> void:
	if _find(offers, g) >= 0 and pay(Data.gear_price(g)):
		offers.remove_at(_find(offers, g))
		stash.append(g)
		if can_wear(u, g) and free_slot(u, g):
			wear(u, g)
			u.refill()


func sell_price(g: Dictionary) -> int:
	return Data.gear_price(g) / 4


func sell(g: Dictionary) -> void:
	if _find(stash, g) >= 0:
		stash.remove_at(_find(stash, g))
		gold += sell_price(g)


static func _old_trinket(id: String) -> Dictionary:
	var t: Array = Data.OLD_TRINKETS[id]
	var stat := t.size() > 2
	return {"slot": t[0], "rare": 1 if stat else 2, "mods": {t[1]: t[2]} if stat else {}, "perk": "" if stat else t[1], "legend": "", "cls": ""}


func reroll() -> void:
	if pay(REROLL_PRICE):
		_stock()


# ---------- 存檔：在營地與選挑戰時存，戰鬥中不存 ----------

func store() -> bool:
	var heroes := []
	for u in party:
		var h := {"cls": u.cls, "points": points.get(u, 0), "hp": u.hp, "sp": u.sp}
		for k in HERO_FIELDS:
			h[k] = u.get(k)
		heroes.append(h)
	var data := {"version": SAVE_VERSION, "gold": gold, "items": items, "round_no": round_no, "offers": offers, "heroes": heroes}
	for k in EXTRA_FIELDS:
		data[k] = get(k)
	# 先寫暫存檔再換名，寫到一半當機也不會毀掉舊存檔
	var f := FileAccess.open(save_path + ".tmp", FileAccess.WRITE)
	if f == null:
		return false
	f.store_var(data)
	var good := f.get_error() == OK
	f.close()
	return good and DirAccess.rename_absolute(save_path + ".tmp", save_path) == OK


## 沒有存檔或讀不出來都回傳 null；壞檔留在原地不刪
static func restore() -> Run:
	if not FileAccess.file_exists(save_path):
		return null
	var f := FileAccess.open(save_path, FileAccess.READ)
	if f == null or f.get_length() < 8:
		return null
	var data = f.get_var()
	if not data is Dictionary or data.get("version") != SAVE_VERSION \
			or not data.has_all(["gold", "items", "round_no", "offers", "heroes"]) or data.heroes.is_empty():
		return null
	for h in data.heroes:
		if not Data.CLASSES.has(h.get("cls")) or not h.has_all(["title", "lvl", "max_hp", "skills", "points"]) \
				or not Data.SKILLS.has_all(h.skills) \
				or not h.get("gear", {}).values().all(Data.gear_ok) or not Data.OLD_TRINKETS.has_all(h.get("trinkets", [])):
			return null
	var r := Run.new()
	r.rng.randomize()
	r.gold = data.gold
	r.items.merge(data.items, true)
	r.round_no = data.round_no
	r.offers = data.offers
	for k in EXTRA_FIELDS:
		if data.has(k):
			r.set(k, data[k])
	r.stash = r.stash.map(func(k): return _old_trinket(k) if Data.OLD_TRINKETS.has(k) else k).filter(Data.gear_ok)
	r.offers = r.offers.filter(Data.gear_ok)
	r.boons = r.boons.filter(func(k): return Data.BOONS.has(k))
	r.boon_offers = r.boon_offers.filter(func(k): return Data.BOONS.has(k))
	for h in data.heroes:
		var u := Unit.make(h.cls, Data.CLASSES[h.cls], 0)
		for k in HERO_FIELDS:
			if h.has(k):
				u.set(k, h[k])
		for k in u.mastery.keys(): # 改版後不存在的路線就當沒選
			if not Data.SKILLS.has(k) or not Data.masteries(k).has(u.mastery[k]):
				u.mastery.erase(k)
		for k in h.get("trinkets", []): # 舊存檔的飾品換成同效果的裝備，欄位滿了就放背包
			var g := _old_trinket(k)
			_apply_gear(u, g, -1)
			r.stash.append(g)
			if r.free_slot(u, g):
				r.wear(u, g)
		u.refill()
		u.hp = clampi(h.get("hp", u.max_hp), 1, u.max_hp)
		u.sp = clampi(h.get("sp", u.max_sp), 0, u.max_sp)
		r.party.append(u)
		r.points[u] = h.points
	if r.contracts.is_empty():
		r.make_contracts()
	return r


static func erase() -> void:
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(save_path)


func dispose() -> void:
	for u in party:
		u.free()
	party.clear()
