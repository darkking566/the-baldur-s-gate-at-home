class_name Run
extends RefCounted
## 一輪挑戰的進度：隊伍、金幣、道具、場次、下一場的挑戰選項，以及營地裡的購買與升級規則。

const CAMP_EVERY := 3
const POINTS := 4 # 每次營地每人幾點天賦
const RESPEC_PRICE := 40
const REROLL_PRICE := 20
const SHOP_SIZE := 6
const ITEM_MAX := 2 # 每種道具全隊最多帶幾份：少而強，不用囤
const TITLE_ROUND := 15 # 第幾場是冠軍戰
const SAVE_VERSION := 1
const HERO_FIELDS := ["title", "lvl", "max_hp", "max_sp", "ac", "hit", "dmg", "init", "save", "speed", "leech",
	"skills", "weapon_lv", "armor_lv", "gear", "perks", "path", "tally", "mastery", "start", "talents", "sockets", "holes", "souls",
	"crit", "start_temp", "shove_far", "cure", "area", "reach"]
const EXTRA_FIELDS := ["difficulty", "stash", "contracts", "boons", "boon_offers", "gems", "gem_offers", "gem_picks", "new_gems", "event", "met", "crown", "crowned"] # 舊存檔沒有這些，讀不到就用預設

static var save_path := "user://save.dat" # 測試會改成別的檔，不碰玩家存檔

var rng := RandomNumberGenerator.new()
var difficulty := "normal"
var party: Array[Unit] = []
var gold := 60
var items := {"heal": 1, "ether": 0, "bomb": 1, "oil": 1, "haste": 0, "scroll": 0, "antidote": 0, "flash": 0, "smoke": 0}
var round_no := 0 # 已打贏的場數
var offers: Array = [] # 本次營地販售的裝備
var stash: Array = [] # 背包：還沒穿上的裝備
var loot: Array = [] # 剛打贏的這場掉了什麼，只給畫面看
var boons: Array = [] # 已得到的祝福
var boon_offers: Array = [] # 等著三選一的祝福
var points := {} # 每位英雄尚未使用的天賦點
var gems: Array = [] # 袋子裡還沒裝上的寶石
var gem_offers: Array = [] # 本次營地販售的寶石
var gem_picks: Array = [] # 等著三選一的寶石（首領或三換一）
var new_gems: Array = [] # 上一場剛拿到的，畫面提示用
var contracts: Array = [] # 下一場可選的挑戰
var event := "" # 等著選擇的奇遇，見 Events.TABLE
var met: Array = [] # 遇過的奇遇，全部遇過才會重複
var crown := false # 剛贏下冠軍戰，等著選要退場還是繼續
var crowned := false # 這支隊伍拿過冠軍


## alts 和 classes 一一對應：true 表示用另一套起手技能
func recruit(classes: Array, alts := []) -> void:
	for i in classes.size():
		var id: String = classes[i]
		var u := Unit.make(id, Data.CLASSES[id], 0)
		if i < alts.size() and alts[i]:
			u.skills = Data.CLASSES[id].alt.duplicate()
			u.start = u.skills.duplicate()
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
		var pool := ["powder", "winter", "fog", "sprint", "sober"] + (["swamp", "bloodmoon", "elite", "horde", "rigged", "waves", "feud", "ring"] if n >= 4 else [])
		for i in 2:
			mods.append(pool.pop_at(rng.randi() % pool.size()))
	for m in mods:
		var c := make_contract(n, m)
		var plans := tactics_for(c.foes).filter(func(k): return not contracts.any(func(o): return o.tactic == k)) if n > 1 else []
		c.tactic = plans[rng.randi() % plans.size()] if plans else ""
		var team := Data.squad_in(c.foes)
		if team and plans.has(Data.SQUADS[team].plan) and rng.randf() < 0.5:
			c.tactic = Data.SQUADS[team].plan
		c.title = n == TITLE_ROUND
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
	var shiny := roll_gems(1) if n > 1 and rng.randf() < 0.5 else []
	return {"mod": m, "theme": theme, "elites": elites, "foes": Data.wave(n, rng, m), "next": Data.wave(n, rng, m) if m == "waves" else [], "gem": shiny[0] if shiny else "",
		"gold": roundi(Data.gold_for(n) * Data.MODS[m].gold) + elites * (6 + 6 * (Data.affix_count(n) + int(m == "elite")))}


## 剛打贏的這場新達成哪些局外目標；要在 win 之前問
func goals(contract: Dictionary, feats: Array) -> Array:
	var boss: bool = contract.mod == "boss"
	var met := {
		"start": boss,
		"venom": feats.size() >= 4,
		"ram": boss and feats.has("trick"),
		"blood": boss and not party.any(func(u): return u.cls == "cleric"),
		"iron": boss and round_no + 1 >= 9,
		"champion": contract.get("title", false),
		"swift": contract.get("quick", false),
		"hexed": boss and party.reduce(func(sum, u): return sum + curses(u), 0) >= 2,
		"coin": gold >= 300,
		"ring": contract.mod == "ring",
		"set": party.any(func(u): return Data.SETS.keys().any(func(k): return set_count(u, k) >= 3)),
		"sober": contract.mod == "sober",
		"waves": contract.mod == "waves",
	}
	return Data.UNLOCKS.keys().filter(func(k): return met[k] and not Settings.unlocked.has(k))


## 打贏一場後結算；回傳是否該進營地
## found 是在場上撿到的寶石，purse 是寶石「淘金」多賺的錢
func win(contract := {}, feats := [], found := [], purse := 0) -> bool:
	round_no += 1
	gold += prize(contract) + tips(contract, feats) + purse
	gold = maxi(0, gold) # 被扒手偷光也不會欠錢
	var m: String = contract.get("mod", "none")
	loot = [roll_gear(2 if m == "boss" else 0)]
	stash.append(loot[0])
	if Data.MODS[m].has("prize") or m == "boss" or contract.get("quick", false):
		loot.append(roll_gear(1))
		stash.append(loot[1])
	new_gems = found + roll_gems(1 + contract.get("elites", 0) + int(boons.has("scavenger")))
	gems.append_array(new_gems)
	if m == "boss":
		gem_picks = roll_gems(1, true) + roll_gems(2)
	if round_no % CAMP_EVERY == 0:
		for u in party:
			u.level_up()
			points[u] = points.get(u, 0) + POINTS
		if boons.has("interest"):
			gold += mini(80, gold / 5)
		if boons.has("supplies"):
			grant({"items": 2})
		if contract.get("title", false):
			crown = true
			crowned = true
		_stock()
		gem_offers = roll_gems(3)
		_roll_boons()
		make_contracts()
		return true
	for u in party: # 場間只有小休息
		u.status.clear()
		u.temp = 0
		u.hp = mini(u.max_hp, u.hp + roundi(u.max_hp * (0.5 if boons.has("vigor") else 0.3)))
		if boons.has("vigor"):
			u.sp = mini(u.max_sp, u.sp + 1)
	if round_no % CAMP_EVERY == 1:
		_roll_event()
	make_contracts()
	return false


# ---------- 奇遇 ----------

func _roll_event() -> void:
	var pool := Events.TABLE.keys().filter(func(k): return not met.has(k))
	if pool.is_empty():
		met = []
		pool = Events.TABLE.keys()
	event = pool[rng.randi() % pool.size()]
	met.append(event)


## 選第 i 個選項；回傳發生了什麼事，付不起就是空字串
func choose(i: int) -> String:
	if event == "" or i >= Events.TABLE[event].picks.size():
		return ""
	var o: Dictionary = Events.TABLE[event].picks[i]
	if not pay(o.get("price", 0)):
		return ""
	event = ""
	var good: bool = rng.randf() < o.get("odds", 1.0)
	var out := grant(o.gain if good else o.lose)
	if out == "":
		return "你們繼續上路。" if good else "運氣不好，什麼都沒有。"
	return ("" if o.get("odds", 1.0) == 1.0 else "成功了！" if good else "失敗了。") + out


## 發獎或受罰。鍵：gold、heal 與 hurt（最大生命的幾成）、sp、gems、myth（傳奇或流派寶石）、gear（最低稀有度）、cursed、items、points、weapon、armor、boon
func grant(o: Dictionary) -> String:
	var out := []
	for k in o:
		var v = o[k]
		match k:
			"gold":
				gold += v
				out.append("得到 %d 金幣" % v)
			"heal", "hurt":
				for u in party:
					u.hp = clampi(u.hp + roundi(u.max_hp * v) * (1 if k == "heal" else -1), 1, u.max_hp)
				out.append("全隊生命全滿" if v >= 1.0 else "全隊%s %d%% 生命" % ["恢復" if k == "heal" else "失去", roundi(v * 100)])
			"sp":
				for u in party:
					u.sp = clampi(u.sp + v, 0, u.max_sp)
				out.append("全隊能量 %+d" % v)
			"gems", "myth":
				var got := roll_gems(v, k == "myth")
				gems.append_array(got)
				out.append("得到寶石：" + "、".join(got.map(func(id): return Gems.GEMS[id].name)))
			"gear", "cursed":
				var g := roll_gear(2, true) if k == "cursed" else roll_gear(v)
				stash.append(g)
				out.append("得到%s【%s】，放進背包" % [Data.gear_name(g), Data.RARES[g.rare].name])
			"items":
				var got := {}
				for i in v:
					var pool := Data.ITEMS.keys().filter(func(id): return items[id] < ITEM_MAX and Settings.open(Data.ITEMS[id]))
					if pool.is_empty():
						break
					var id: String = pool[rng.randi() % pool.size()]
					items[id] += 1
					got[Data.ITEMS[id].name] = got.get(Data.ITEMS[id].name, 0) + 1
				out.append("得到" + "、".join(got.keys().map(func(n): return n + (" ×%d" % got[n] if got[n] > 1 else ""))) if got else "背包裡的道具都滿了")
			"points":
				for u in party:
					points[u] = points.get(u, 0) + v
				out.append("每人得到 %d 點天賦" % v)
			"weapon", "armor":
				var crew := party.duplicate()
				crew.sort_custom(func(a, b): return a.get(k + "_lv") < b.get(k + "_lv")) # 補最弱的
				for u in crew.slice(0, v):
					u.set(k + "_lv", u.get(k + "_lv") + 1)
					rebuild(u)
				out.append("、".join(crew.slice(0, v).map(func(u): return u.title)) + ("的武器 +1" if k == "weapon" else "的護甲 +1"))
			"boon":
				var pool := _boon_pool()
				var id: String = pool[rng.randi() % pool.size()]
				boons.append(id)
				for u in party:
					rebuild(u)
				out.append("得到祝福「%s」：%s" % [Data.BOONS[id].name, Data.boon_desc(id).trim_suffix("。")])
	return "；".join(out) + ("。" if out else "")


## 這場實際拿到的金幣
func prize(contract: Dictionary) -> int:
	return roundi(contract.get("gold", Data.gold_for(round_no)) * (1.3 if boons.has("fame") else 1.0) * (1.25 if party.any(func(u): return u.perk("miser")) else 1.0))


## 觀眾為精彩打法多給的錢
func tips(contract: Dictionary, feats: Array) -> int:
	return feats.reduce(func(sum, k): return sum + roundi(prize(contract) * Data.FEATS[k].gold), 0)


func _roll_boons() -> void:
	var pool := _boon_pool()
	boon_offers = []
	for i in 3:
		boon_offers.append(pool.pop_at(rng.randi() % pool.size()))


func _boon_pool() -> Array:
	return Data.BOONS.keys().filter(func(k): return Settings.open(Data.BOONS[k]) and (Data.BOONS[k].has("stat") or not boons.has(k)))


func take_boon(id: String) -> void:
	if not boon_offers.has(id):
		return
	boon_offers = []
	boons.append(id)
	for u in party:
		rebuild(u)
		u.refill()


func _bless(u: Unit, id: String) -> void:
	var b: Dictionary = Data.BOONS[id]
	if b.has("perk"):
		u.perks.append(b.perk)
	elif b.has("stat"):
		u.set(b.stat, u.get(b.stat) + b.v)


## 抽一件裝備。floor 是最低稀有度；武器只出隊伍用得到的，已經有的傳奇不會再出；hex 一定是稀有的詛咒裝
func roll_gear(least := 0, hex := false) -> Dictionary:
	var odds := [maxi(15, 60 - 5 * round_no), 30, 8 + 2 * round_no, 3 + round_no]
	if boons.has("collector"):
		odds[3] *= 2
	for i in least:
		odds[i] = 0
	if hex:
		odds[3] = 0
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
			var kits := have.filter(func(k): return k != "" and Data.LEGENDS[k].has("set")).map(func(k): return Data.LEGENDS[k].set)
			g.legend = pool[rng.rand_weighted(PackedFloat32Array(pool.map(func(k): return 5 if kits.has(Data.LEGENDS[k].get("set")) else 1)))] # 已經有一件的套裝比較容易湊齊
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
	var cursed: bool = hex or g.rare in [1, 2] and round_no >= 3 and rng.randf() < Data.CURSE_ODDS
	if cursed:
		g.curse = Data.CURSES[rng.randi() % Data.CURSES.size()]
	for i in Data.RARES[g.rare].stats + int(cursed):
		var stats := fresh(g)
		var k: String = stats[rng.randi() % stats.size()]
		var tiers := Data.tier_odds(k, round_no)
		g.mods[k] = _roll_value(k, tiers.find_custom(func(x): return x > 0) if cursed else rng.rand_weighted(PackedFloat32Array(tiers)))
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


# ---------- 天賦 ----------

func can_take(u: Unit, id: String) -> bool:
	return points.get(u, 0) > 0 and Talents.blocked(u, id) == ""


func take(u: Unit, id: String) -> void:
	if can_take(u, id):
		points[u] -= 1
		u.talents.append(id)
		rebuild(u)
		u.refill()


## 照推薦把手上的點數花完
func take_all(u: Unit, lean := "") -> void:
	while points.get(u, 0) > 0:
		var id := Talents.suggest(u, lean)
		if id == "":
			return
		take(u, id)


func respec(u: Unit) -> void:
	if u.talents and pay(RESPEC_PRICE):
		points[u] = points.get(u, 0) + u.talents.size()
		u.talents = []
		rebuild(u)
		u.refill()


## 從職業基礎值重算英雄：等級、強化、祝福、裝備、天賦、寶石。數值只有這一個算法，重點天賦與讀舊存檔都靠它
func rebuild(u: Unit) -> void:
	var c: Dictionary = Data.CLASSES[u.cls]
	for k in ["ac", "hit", "dmg", "init", "save", "speed"]:
		u.set(k, c[k])
	for k in ["leech", "crit", "start_temp", "shove_far", "cure", "reach"]:
		u.set(k, 0)
	u.area = 0.0
	u.max_hp = c.hp + 5 * (u.lvl - 1)
	u.max_sp = c.sp
	u.hit += u.lvl - 1 + u.weapon_lv
	u.dmg += u.weapon_lv
	u.ac += u.armor_lv
	u.save += (u.lvl - 1) / 2
	u.perks = c.get("perks", []).duplicate()
	u.mastery = {}
	var order := u.skills
	u.skills = u.start.duplicate()
	for id in u.talents:
		Talents.give(u, id)
	var known := u.skills
	u.skills = order.filter(func(k): return known.has(k)) # 保留玩家排好的順序
	for k in known:
		if not u.skills.has(k):
			u.skills.append(k)
	for id in boons:
		_bless(u, id)
	var now := [u.hp, u.sp] # 穿到一半的上限還不完整，別讓它夾掉現有生命
	for g in u.gear.values():
		_apply_gear(u, g, 1)
	_set_bonus(u, 1)
	_hexed(u, 1)
	u.hp = now[0]
	u.sp = now[1]
	u.path = Talents.main_path(u)
	_settle(u)
	if _has_aura(u):
		u.max_sp = maxi(0, u.max_sp - 2)
	u.hp = mini(u.hp, u.max_hp)
	u.sp = mini(u.sp, u.max_sp)


## 裝不下的寶石退回袋子：忘掉的招式、少掉的插槽、條件不再符合
func _settle(u: Unit) -> void:
	var before := u.sockets
	u.sockets = {}
	for k in before:
		for id in before[k]:
			if not Gems.GEMS.has(id):
				continue
			if (k == "attack" or u.skills.has(k)) and Gems.blocked(id, u, k) == "":
				u.sockets.get_or_add(k, []).append(id)
			else:
				gems.append(id)
				u.souls.erase(k)


# ---------- 寶石 ----------

func _has_aura(u: Unit) -> bool:
	return u.sockets.values().any(func(list): return list.has("aura"))


## 抽寶石：只出隊上至少一招裝得下的。grand 只抽傳奇與流派專屬
func roll_gems(count: int, grand := false) -> Array:
	var bars := party.map(func(u): return [u, ["attack"] + u.skills])
	var pool := {} # 代號 -> 權重
	for id in Gems.GEMS:
		var kind: String = Gems.GEMS[id].kind
		var rare: bool = kind in ["myth", "path"]
		if (rare or not grand) and bars.any(func(o): return o[1].any(func(k): return Gems.fits(id, o[0], k))):
			pool[id] = 1.0 if grand or not rare else 0.35
	var out := []
	while out.size() < count and not pool.is_empty():
		var at: float = rng.randf() * pool.values().reduce(func(sum, w): return sum + w, 0.0)
		for id in pool:
			at -= pool[id]
			if at <= 0 or id == pool.keys()[-1]:
				out.append(id)
				pool.erase(id)
				break
	return out


func pick_gem(id: String) -> void:
	if gem_picks.has(id):
		gem_picks = []
		gems.append(id)


func buy_gem(id: String) -> void:
	if gem_offers.has(id) and pay(Gems.price(id)):
		gem_offers.erase(id)
		gems.append(id)


## 三顆換一次三選一
func trade_gems(ids: Array) -> void:
	var left := gems.duplicate()
	for id in ids:
		if not left.has(id):
			return
		left.erase(id)
	if ids.size() == 3 and gem_picks.is_empty():
		gems = left
		gem_picks = roll_gems(3)


func can_drill(u: Unit, skill: String) -> bool:
	return skill != "attack" and u.skills.has(skill) and not u.holes.has(skill)


func drill(u: Unit, skill: String) -> void:
	if can_drill(u, skill) and pay(Gems.HOLE_PRICE):
		u.holes[skill] = true


func socket(u: Unit, skill: String, id: String) -> void:
	if gems.has(id) and (skill == "attack" or u.skills.has(skill)) and Gems.blocked(id, u, skill) == "":
		gems.erase(id)
		u.sockets[skill] = u.sockets.get(skill, []) + [id]
		if id == "aura":
			rebuild(u)


func unsocket(u: Unit, skill: String, id: String) -> void:
	if not u.sockets.get(skill, []).has(id):
		return
	u.sockets[skill] = u.sockets[skill].filter(func(k): return k != id)
	if u.sockets[skill].is_empty():
		u.sockets.erase(skill)
	gems.append(id)
	if id == "souldrink":
		u.souls.erase(skill)
	if id == "aura":
		rebuild(u)


## 把空插槽自動填滿。wide 連看使用習慣的寶石也用（自動測試）
func fill_gems(u: Unit, wide := false) -> void:
	var bar: Array = u.skills + ["attack"]
	var order := gems.duplicate()
	order.sort_custom(func(a, b): return int(Gems.GEMS[a].kind in ["myth", "path"]) > int(Gems.GEMS[b].kind in ["myth", "path"]))
	for id in order:
		if not wide and Gems.ODD.has(id):
			continue
		for k in bar:
			if k == "attack" and Gems.GEMS[id].get("cd", 0) > 0: # 普通攻擊有冷卻就沒得打了
				continue
			if Gems.blocked(id, u, k) == "":
				socket(u, k, id)
				break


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
	if g.get("curse"):
		return "詛咒裝不能改"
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
	_set_bonus(u, -1)
	_hexed(u, -1)
	u.gear[at] = g
	_apply_gear(u, g, 1)
	_set_bonus(u, 1)
	_hexed(u, 1)


func take_off(u: Unit, at: String) -> void:
	if not u.gear.has(at):
		return
	var g: Dictionary = u.gear[at]
	var now := [u.hp, u.sp] # 套裝效果先拿掉再加回來，別讓中途的上限夾掉現有生命
	_set_bonus(u, -1)
	_hexed(u, -1)
	u.gear.erase(at)
	stash.append(g)
	_apply_gear(u, g, -1)
	_set_bonus(u, 1)
	_hexed(u, 1)
	u.hp = mini(now[0], u.max_hp)
	u.sp = mini(now[1], u.max_sp)


## 身上有幾件這個套裝
static func set_count(u: Unit, id: String) -> int:
	return u.gear.values().filter(func(g): return g.legend and Data.LEGENDS[g.legend].get("set") == id).size()


static func _set_bonus(u: Unit, way: int) -> void:
	for id in Data.SETS:
		var n := set_count(u, id)
		if n >= 2:
			_apply_gear(u, {"mods": Data.SETS[id].two, "perk": Data.SETS[id].three if n > 2 else ""}, way)


static func curses(u: Unit) -> int:
	return u.gear.values().filter(func(g): return g.get("curse", "") != "").size()


## 祝福「以咒養力」
func _hexed(u: Unit, way: int) -> void:
	if boons.has("hexed"):
		u.dmg += 2 * curses(u) * way
		u.ac += curses(u) * way


## 只加生命與能量上限、不補滿，不然反覆穿脫就能免費恢復
static func _apply_gear(u: Unit, g: Dictionary, way: int) -> void:
	for k in g.mods:
		u.set(k, u.get(k) + g.mods[k] * way)
	for k in [g.perk, g.get("curse", "")].filter(func(x): return x != ""):
		if way > 0:
			u.perks.append(k)
		else:
			u.perks.erase(k) # 只拿掉一份，流派或祝福給的同名效果還在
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
	r.met = r.met.filter(func(k): return Events.TABLE.has(k))
	r.event = r.event if Events.TABLE.has(r.event) else ""
	r.boon_offers = r.boon_offers.filter(func(k): return Data.BOONS.has(k))
	for k in ["gems", "gem_offers", "gem_picks", "new_gems"]:
		r.set(k, r.get(k).filter(func(id): return Gems.GEMS.has(id)))
	for h in data.heroes:
		var u := Unit.make(h.cls, Data.CLASSES[h.cls], 0)
		for k in HERO_FIELDS:
			if h.has(k):
				u.set(k, h[k])
		for k in h.get("trinkets", []): # 舊存檔的飾品換成同效果的裝備，欄位滿了就放背包
			var g := _old_trinket(k)
			r.stash.append(g)
			if r.free_slot(u, g):
				r.wear(u, g)
		var left: int = h.points
		if not h.has("talents"): # 天賦盤之前的存檔：保留等級與裝備，升級改發成天賦點
			var alt: Array = Data.CLASSES[u.cls].alt
			u.start = alt.duplicate() if u.skills.slice(0, 2) == alt else Data.CLASSES[u.cls].skills.duplicate()
			u.skills = u.start.duplicate()
			left = POINTS * (u.lvl - 1)
		else: # 改版後不存在的天賦退點
			var had: Array = u.talents
			u.talents = had.filter(func(id): return Talents.disc(u.cls).has(id))
			left += had.size() - u.talents.size()
		r.rebuild(u)
		u.refill()
		u.hp = clampi(h.get("hp", u.max_hp), 1, u.max_hp)
		u.sp = clampi(h.get("sp", u.max_sp), 0, u.max_sp)
		r.party.append(u)
		r.points[u] = left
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
