class_name Battle
extends Node3D
## 一場戰鬥：回合順序、規則判定、地面效果、玩家操作與鏡頭。AI 在 Brain，特效在 Fx。
## fast = true 時不等動畫也不建畫面，給自動測試用。

signal finished(win: bool)
signal player_done
signal logged(text: String)
signal banner(text: String, color: Color)

const LEDGE := 1.0 # 高度差超過這個值才算高地或摔落
const BOOM_R := 3.0
const LASTS := 999 # 整場都在的地面效果
const SWAMP := 5 # 毒沼賽維持幾片毒霧
const SPRINT := 4 # 限時賽要在幾回合內打贏
const RING := [14.5, 2.5, 6.0] # 火圈賽：一開始的半徑、每次縮多少、最小半徑
const STRIKE_R := 2.0 # 落雷的半徑

var arena: Arena
var rng := RandomNumberGenerator.new()
var units: Array[Unit] = []
var order: Array[Unit] = []
var surfaces: Array = [] # {id, pos, r, turns, team, node}
var items := {} # 與整輪共用的道具庫存
var round_no := 1
var blasts := 0 # 我方範圍技一次打中多人的次數；指揮官看到兩次就叫人散開
var command := {} # 敵方現在的命令 {id, by, target}，讀取一律走 told()
var feats := [] # 這場做到的精彩打法，見 Data.FEATS
var taught := {} # 玩家這場做過什麼：move、hit、skill、end，給新手提示打勾
var _spree := 0 # 這一招已經擊倒幾個
var _fallen := false # 有沒有隊友倒下過
# 寶石與天賦用的
var pending: Array = [] # 下回合開始才放的招 {u, s, t, p, from}
var zones: Array = [] # 戰旗、光環、隨身領域 {by, s, at, turns, held}
var totems: Array = [] # 圖騰 {unit, by, s, left}
var decoys: Array = [] # 分身 {unit, by, left}
var gem_at := {} # 場上發光的寶石 {id, pos, node}
var found: Array = [] # 這場撿到的寶石
var purse := 0 # 「淘金」多賺的錢，扣掉被扒手偷走的
var deal := {} # 這場的合約；限時賽達標會在上面記 quick
var reserve: Array = [] # 車輪賽還沒進場的第二批
var ring := 0.0 # 火圈賽現在的半徑，0 是沒有火圈
var strikes: Array = [] # 下次回合結束會落雷的地方 {pos, node}
var _react: Array = [] # 等著處理的反擊與自動施放
var _chase: Unit # 這一招剛擊倒的敵人，「乘勝追擊」用
var mod := "none"
var tactic := "" # 敵隊這場的打法，見 Data.TACTICS；死守與誘敵撐不住會清空
var hard: Dictionary = Data.DIFFICULTY.normal
var active: Unit
var turn_no := 0
var busy := true
var over := false
var fast := false
var auto := false # 全隊都交給 AI，自動測試用；玩家用的是 Unit.hosted
var selected := {} # 已選的技能；空的代表移動／普通攻擊
var aim := {} # 滑鼠目前指到的預覽結果

var hud: Hud
var fx: Fx
var marks: Marks
var cam: Camera3D
var cam_at := Vector3.ZERO
var cam_yaw := 0.0
var cam_dist := 23.5
var mouse := Vector2.ZERO
var _aim_key := []
var _aim_mouse := Vector2.ZERO # 算出目前預覽時的滑鼠位置


## contract：{foes, mod, theme, elites}，缺的欄位用預設
func setup(party: Array[Unit], at_round: int, stock: Dictionary, contract := {}, difficulty := "normal") -> void:
	items = stock
	round_no = at_round
	mod = contract.get("mod", "none")
	deal = contract
	reserve = contract.get("next", []).duplicate()
	tactic = contract.get("tactic", "")
	hard = Data.DIFFICULTY[difficulty]
	arena = Arena.new()
	arena.theme = Data.THEMES[contract.get("theme", "sand")]
	add_child(arena)
	arena.build(rng, not fast)
	if not fast:
		fx = Fx.new()
		fx.battle = self
		add_child(fx)
		marks = Marks.new()
		marks.battle = self
		add_child(marks)
		_make_camera()
	for i in party.size():
		_place(party[i], Vector3(-3.6 + i * 2.4, 0, Arena.HOME + (i % 2) * 0.8))
	var foes: Array = contract.get("foes", Data.wave(round_no, rng, mod))
	_muster(foes)
	_make_elites(contract.get("elites", 0))
	_number(units)
	_dress_field()
	if contract.get("gem", ""):
		_drop_gem(contract.gem)
	if mod == "ring":
		_tighten(RING[0])
	if not fast:
		hud = Hud.new()
		hud.battle = self
		add_child(hud)


## 一批敵人在北側列隊
func _muster(foes: Array) -> Array[Unit]:
	var out: Array[Unit] = []
	for i in foes.size():
		var e := Unit.make(foes[i], Data.ENEMIES[foes[i]], 1)
		e.scale_to(round_no, hard)
		if mod == "bloodmoon":
			e.dmg += 2
			e.max_hp = roundi(e.max_hp * 1.2)
		elif mod == "horde":
			e.max_hp = maxi(1, roundi(e.max_hp * 0.75))
		elif mod == "rigged" and not e.perk("volatile"):
			e.perks.append("volatile")
		e.refill()
		_place(e, arena.nearest_free(Vector3(-4.0 + (i % 5) * 2.0, 0, -Arena.HOME - (i / 5) * 1.6), others(e)))
		out.append(e)
	return out


## 同名敵人加編號
func _number(crew: Array) -> void:
	var seen := {}
	for u in crew:
		if u.team == 1:
			seen[u.title] = seen.get(u.title, 0) + 1
			if crew.filter(func(x): return x.team == 1 and x.cls == u.cls and x.title == u.title).size() > 1:
				u.set_meta("no", seen[u.title])
	for u in crew:
		if u.has_meta("no"):
			u.title += " " + str(u.get_meta("no"))


## 車輪賽的第二批：第 3 回合，或場上的敵人清空時進場。下一回合才開始行動
func _reinforce() -> void:
	if reserve.is_empty() or (turn_no < 3 and not foes_of_hero().is_empty()) or winner() == 1:
		return
	var crew := _muster(reserve)
	reserve = []
	for x in crew:
		x.title = "後援" + x.title
	_number(crew)
	order.append_array(crew)
	say("[color=#ff9a78]第二批敵人進場！[/color]")
	banner.emit("第二批進場", Color("ff8a5a"))
	if fx:
		for x in crew:
			fx.summon(x.position, x)
		Sound.play("roar")
	if hud:
		hud.rebuild()


func foes_of_hero() -> Array:
	return units.filter(func(x): return x.team == 1 and x.alive())


# ---------- 火圈與落雷 ----------

func beyond(p: Vector3) -> bool:
	return ring > 0 and Vector2(p.x, p.z).length() > ring


## 站在這裡等到回合結束會出事：火圈外、雷印上
func doomed(p: Vector3) -> bool:
	return beyond(p) or strikes.any(func(k): return Arena.flat(k.pos, p) <= STRIKE_R)


func _tighten(r: float) -> void:
	ring = r
	if fx:
		fx.fire_ring(r)


## 落下上回合標好的雷，再標新的
func _thunder() -> void:
	for k in strikes:
		if fx:
			fx.strike(k.pos)
			k.node.queue_free()
		for x in units.duplicate():
			if x.alive() and Arena.flat(x.position, k.pos) <= STRIKE_R:
				hurt(x, dice(2, 6) + round_no, null, "落雷", "bolt")
	strikes = []
	var prey := units.filter(func(x): return x.alive() and x.team != 2)
	for i in mini(arena.theme.get("bolts", 0), prey.size()):
		var x: Unit = prey.pop_at(rng.randi() % prey.size())
		var at := arena.nearest_free(x.position + Vector3(rng.randf_range(0, 1.5), 0, 0).rotated(Vector3.UP, rng.randf() * TAU), [])
		strikes.append({"pos": at, "node": fx.strike_mark(at) if fx else null})


func _make_elites(count: int) -> void:
	var pool := units.filter(func(u): return u.team == 1 and not u.boss)
	for i in mini(count, pool.size()):
		pool[i].roll_affixes(Data.affix_count(round_no) + int(mod == "elite"), rng)
	for u in units:
		if u.boss:
			u.roll_affixes(Data.affix_count(round_no, true), rng)


func _dress_field() -> void:
	_theme_ground()
	for i in (8 if mod == "powder" else rng.randi_range(2, 3)):
		var u := Unit.make("barrel", Data.ENEMIES.barrel, 2)
		var taken := others(u)
		for sf in surfaces:
			taken.append(sf.pos)
		_place(u, arena.random_spot(rng, taken))
	if tactic == "lure": # 多兩桶擺在敵方那一側
		for side in [-3.5, 3.5]:
			var keg := Unit.make("barrel", Data.ENEMIES.barrel, 2)
			_place(keg, arena.nearest_free(Vector3(side, 0, -4.5), others(keg)))
	for i in {"powder": 3, "winter": 4, "swamp": SWAMP}.get(mod, 0):
		_field_surface()


func _field_surface() -> void:
	var id: String = {"powder": "oil", "winter": "ice", "swamp": "poison"}[mod]
	var r := rng.randf_range(2.0, 3.0)
	var at := _bare_spot(r)
	if at.is_finite():
		add_surface(id, at, r, LASTS, 2)


## 場地自帶的地面效果：從一點往隨機方向連成一串
func _theme_ground() -> void:
	var g: Dictionary = arena.theme.get("ground", {})
	if g.is_empty():
		return
	for i in rng.randi_range(g.n[0], g.n[1]):
		var r := rng.randf_range(g.r[0], g.r[1])
		var at := _bare_spot(r)
		if not at.is_finite() or arena.height(at) > 0:
			continue
		var dir := Vector3.RIGHT.rotated(Vector3.UP, rng.randf() * TAU)
		add_surface(g.id, at, r, LASTS, 2)
		for k in g.len - 1:
			for turn in [rng.randf_range(-0.5, 0.5), 0.9, -0.9, 1.5, -1.5]: # 前面有東西就轉彎
				var way := dir.rotated(Vector3.UP, turn)
				var next := at + way * r * 1.95 # 幾乎不重疊，免得踩一步算兩次
				if absf(next.z) > 8.5 or absf(next.x) > 13.0 or arena.height(next) > 0 or _touches(next, r - 0.2) \
						or arena.grid.is_point_solid(arena.cell(next)):
					continue
				at = next
				dir = way
				add_surface(g.id, at, r, LASTS, 2)
				break


func _touches(at: Vector3, r: float) -> bool:
	return surfaces.any(func(sf): return Arena.flat(sf.pos, at) < sf.r + r)


## 還沒有地面效果的空地；找不到就回傳 INF
func _bare_spot(r: float) -> Vector3:
	for i in 20:
		var p := arena.random_spot(rng, [])
		if not _touches(p, r):
			return p
	return Vector3.INF


func _place(u: Unit, p: Vector3) -> void:
	if u.team == 0: # 託管時全隊與召喚物都用最高智力
		u.wits = 3
	add_child(u)
	units.append(u)
	u.position = arena.grounded(p)
	u.fresh()
	u.temp = u.start_temp + (6 + u.lvl * 2 if u.perk("ward") else 0)
	if u.perk("focus"):
		u.sp = mini(u.max_sp, u.sp + 1)
	u.rotation.y = 0.0 if u.team == 0 else PI
	u.refresh_pose()


func run() -> void:
	var rolls := {}
	for u in units:
		if u.team != 2:
			rolls[u] = d(20) + u.init
	order.assign(rolls.keys())
	order.sort_custom(func(a, b): return rolls[a] > rolls[b])
	say("擲先攻：" + "、".join(order.map(func(u): return "%s %d" % [u.title, rolls[u]])))
	if tactic:
		say("[color=#ffb347]敵隊戰術．%s：%s[/color]" % [Data.TACTICS[tactic].name, Data.TACTICS[tactic].desc])
	if fx:
		var bosses := units.filter(func(x): return x.boss)
		banner.emit((bosses[0].title if bosses else "第 %d 場" % round_no) + ("．" + Data.TACTICS[tactic].name if tactic else ""), Color("ff8a5a") if bosses else Color("ffd873"))
		await fx.intro()
	await _prelude()
	for turn in range(1, 200):
		turn_no = turn
		_reinforce()
		say("[color=#d8b25c]—— 第 %d 回合 ——[/color]" % turn)
		for u: Unit in order.duplicate():
			if u.alive():
				await _turn(u)
				await _phases()
				_reinforce()
			if winner() >= 0:
				over = true
				var won := winner() == 0
				if won:
					if mod == "sprint" and turn <= SPRINT:
						deal.quick = true
						say("[color=#ffd873]趕在時限內，多得一件裝備！[/color]")
					if turn <= 2:
						feat("swift")
					if not _fallen:
						feat("clean")
					elif units.filter(func(x): return x.team == 0 and x.owner_unit == null and x.alive()).size() == 1:
						feat("brink")
				banner.emit("勝利" if won else "敗北", Color("ffd873") if won else Color("e8604c"))
				arena.cheer(1.0 if won else 0.15)
				Figure.focus = null
				for x in units:
					if x.body and x.alive():
						x.body.cheer()
				await pause(1.2)
				finished.emit(winner() == 0)
				return
		_age_surfaces()
		if mod == "ring" and turn % 2 == 0 and ring > RING[2]:
			_tighten(maxf(RING[2], ring - RING[1]))
			say("[color=#ff9a4a]火圈縮小了！[/color]")
		_thunder()
	over = true
	finished.emit(false)


## 首領半血後的一次性爆發。放在回合交替時演，不會打斷正在結算的招式
func _phases() -> void:
	for x: Unit in units.filter(func(y): return y.boss and y.alive() and y.has("enrage") and not y.used.has("battle_phase")):
		if winner() >= 0:
			return
		x.used["battle_phase"] = true
		var ph: Dictionary = Data.PHASES[x.cls]
		say("[color=#ff6b57]%s：%s！[/color]" % [x.title, ph.name])
		banner.emit(ph.name, Color("ff8a5a"))
		if fx:
			cam_at = x.position
			await pause(0.35)
			await fx.phase(x)
		match x.cls:
			"ogre":
				for y in foes_of(x):
					if Arena.flat(y.position, x.position) < 5.0:
						_push(x.position, y, 4.0, x)
				_summon(x, "goblin", 2)
			"demon":
				for k in 4:
					add_surface("fire", arena.grounded(x.position + Vector3(3.4, 0, 0).rotated(Vector3.UP, k * PI / 2)), 1.7, 3, x.team)
			"lich":
				x.temp = x.max_hp / 6
				_summon(x, "skeleton", 2)
			"minotaur":
				for y in foes_of(x):
					if Arena.flat(y.position, x.position) < 6.0 and d(20) + y.save_bonus() < x.dc():
						afflict(y, "prone", 1, x)
			"drake":
				for y in foes_of(x):
					add_surface("ice", y.position + Vector3(1.0, 0, 0).rotated(Vector3.UP, rng.randf() * TAU), 2.0, 3, x.team)
			"matron":
				_summon(x, "spiderling", 3)
			"warlord":
				for y in mates(x).filter(func(z): return z != x):
					afflict(y, "haste", 1, x)
					afflict(y, "rage", 2, x)
			"archmage":
				x.temp = x.max_hp / 6
				_summon(x, "phantom", 2)
			"reaper":
				for y in foes_of(x):
					if y.hp * 2 < y.max_hp:
						hurt(y, dice(2, 6) + x.lvl * 2, x, "收割", "dark")
			"champion":
				_cure(x, 9)
				mend(x, x.max_hp / 5, null)
		await pause(0.6)


func _turn(u: Unit) -> void:
	active = u
	Figure.focus = u
	_spree = 0
	busy = true
	selected = {}
	aim = {}
	cam_at = u.position
	if not foes_of(u).is_empty(): # 對準自己與最近對手之間
		var near: Unit = foes_of(u).reduce(func(a, b): return a if a.position.distance_to(u.position) < b.position.distance_to(u.position) else b)
		cam_at = u.position + ((near.position - u.position) * 0.45).limit_length(6.0)
	cam_at = cam_at.limit_length(8.0) # 站在場邊時別拍到大片觀眾席
	var ahead := Vector3.FORWARD.rotated(Vector3.UP, cam_yaw)
	var deep := (u.position - cam_at).dot(ahead)
	cam_at += ahead * (deep - clampf(deep, -4.4, 3.0)) # 行動者別被上方血條或底部面板擋住
	if hud:
		hud.rebuild()
	await _upkeep(u)
	await _reactions()
	if not u.alive():
		u.end_turn()
		return
	u.begin_turn(turn_no == 1)
	if turn_no == 1 and u.perk("vanguard"):
		u.move += 4
	_zones()
	await _due(u)
	if winner() >= 0 or not u.alive():
		u.end_turn()
		return
	if u.team == 1:
		_waver()
		if tactic == "rush" and turn_no == 1:
			u.move += 2
	u.refresh_pose()
	if u.has("stun"):
		say("%s 暈眩，跳過這回合" % u.title)
		pop(u, "暈眩", Color("e9c46a"))
		await pause(0.6)
	elif not piloted(u):
		busy = false
		_aim_key = []
		if hud:
			hud.rebuild()
			Sound.play("turn")
		await player_done
		busy = true
		aim = {}
		if piloted(u) and u.alive() and winner() < 0: # 回合中途開了託管，剩下的交給 AI
			selected = {}
			if hud:
				hud.rebuild()
			await Brain.take_turn(self, u)
	else:
		if hud:
			hud.rebuild()
		await pause(0.35)
		await Brain.take_turn(self, u)
	u.end_turn()


## 精英詞綴在自己回合開始時的效果
func _auras(u: Unit) -> void:
	if u.perk("frenzy") and turn_no % 3 == 0:
		afflict(u, "haste", 1, null)
	if u.perk("shelter"):
		for x in units:
			if x != u and x.team == u.team and x.alive() and Arena.flat(x.position, u.position) <= 5.0:
				x.temp = maxi(x.temp, 4 + u.lvl)
				pop(x, "護盾 %d" % x.temp, Color("9fd0ff"))
	if u.perk("nova"):
		for x in foes_of(u):
			if Arena.flat(x.position, u.position) <= 3.0:
				if fx:
					fx.arc(u.position + Vector3.UP * u.size, x.position + Vector3.UP * x.size, Data.ELEMS.bolt.color)
				hurt(x, d(6) + u.lvl, u, "放電", "bolt")


## 回合開始時的持續效果
func _upkeep(u: Unit) -> void:
	_auras(u)
	var hurt_by_fire := beyond(u.position) and u.team != 2
	if hurt_by_fire:
		hurt(u, d(6) + 2 + u.max_hp / 12, null, "火圈", "fire")
	for sf in surfaces_at(u.position):
		if sf.id == "holy" and u.team == sf.team and u.team != 2:
			mend(u, d(8) + u.max_hp / 10, null)
		else:
			hurt_by_fire = hurt_by_fire or sf.id == "fire"
			_enter(u, sf, true)
	if u.has("burn") and u.alive() and not hurt_by_fire: # 站在火裡已經算過了
		hurt_by_fire = true
		hurt(u, d(4) + u.max_hp / 25, null, "燃燒", "fire")
	if u.has("poison") and u.alive():
		hurt(u, (d(4) + u.max_hp / 25) * (2 if u.virulent else 1), null, "中毒", "poison")
	if u.alive() and (u.has("regen") or (u.perk("regrow") and not hurt_by_fire)) and u.hp < u.max_hp:
		mend(u, u.max_hp / 10 + 2, null)
	if u.has("fear") and u.alive() and is_instance_valid(u.giver.get("fear")) and u.giver.fear.perk("veil"):
		hurt(u, d(8) + u.giver.fear.lvl, u.giver.fear, "惡夢纏身", "dark")
	if u.perk("hunger") and u.alive():
		u.hp = maxi(1, u.hp - maxi(1, u.max_hp / 20))
	if u.hot and u.alive():
		mend(u, u.hot[0], null)
		u.hot = [u.hot[0], u.hot[1] - 1] if u.hot[1] > 1 else []
	if u.gift.has("feral") and u.alive():
		hurt(u, maxi(1, u.max_hp * 15 / 100), null, "狂化")
	if hurt_by_fire:
		await pause(0.3)


func winner() -> int:
	if not units.any(func(u): return u.team == 0 and u.alive() and u.owner_unit == null):
		return 1
	if reserve.is_empty() and not units.any(func(u): return u.team == 1 and u.alive()):
		return 0
	return -1


# ---------- 查詢 ----------

func d(sides: int) -> int:
	return rng.randi_range(1, sides)


func dice(n: int, sides: int) -> int:
	var t := 0
	for i in n:
		t += d(sides)
	return t


## 還站著的隊友，包含自己；圖騰與分身不算
func mates(u: Unit) -> Array[Unit]:
	return units.filter(func(x): return x.team == u.team and x.alive() and not x.prop)


func foes_of(u: Unit) -> Array[Unit]:
	return units.filter(func(x): return x.team != u.team and x.team != 2 and x.alive())


## 死守與誘敵不會等到天荒地老：拖太久，或被人從遠處打痛，就放棄陣地衝出來
func _waver() -> void:
	if tactic not in ["hold", "lure"]:
		return
	var crew := units.filter(func(x): return x.team == 1 and x.owner_unit == null)
	var hp: float = crew.reduce(func(sum, x): return sum + float(x.hp) / x.max_hp, 0.0) / crew.size()
	var close := crew.any(func(x): return x.alive() and foes_of(x).any(func(y): return Arena.flat(x.position, y.position) < 8.0))
	if turn_no > 5 or (turn_no > 2 and hp < 0.55 and not close):
		tactic = ""
		say("[color=#ffb347]敵人按捺不住，衝出來了！[/color]")
		banner.emit("敵人衝出來了", Color("ffb347"))


## 還有效的敵方命令；指揮官倒下或暈眩就沒有
func told() -> Dictionary:
	return command if command and command.by.alive() and not command.by.has("stun") else {}


func others(u: Unit, also: Unit = null) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for x in units:
		if x != u and x != also and x.alive():
			out.append(x.position)
	return out


func surfaces_at(p: Vector3) -> Array:
	return surfaces.filter(func(sf): return Arena.flat(sf.pos, p) <= sf.r and absf(sf.pos.y - p.y) < LEDGE)


static func is_ranged(s: Dictionary) -> bool:
	return s.rng > 2.5 and not s.has("strike") and not s.has("near")


func immune(x: Unit, id: String) -> bool:
	if x.team == 2:
		return id != "push"
	if x.perk("titan") and id in ["push", "prone"]:
		return true
	if x.perk("undead") and id in ["poison", "fear"]:
		return true
	if x.perk("flying") and id == "prone":
		return true
	if x.perk("steadfast") and id in ["stun", "prone", "push"]:
		return true
	if x.perk("unbound") and id in ["hex", "mark", "fear", "taunt"]:
		return true
	if id == "burn" and x.res.get("fire", 1.0) <= 0:
		return true
	return id == "poison" and x.res.get("poison", 1.0) <= 0


func minions(u: Unit) -> int:
	return units.filter(func(x): return x.owner_unit == u and x.alive() and not x.prop).size()


## 召喚物上限
func _pack_size(u: Unit, s: Dictionary) -> int:
	return 4 if u.team == 1 else s.summon[1] + int(u.perk("alpha"))


## 目前付不付得起；空字串代表可以
func afford(u: Unit, s: Dictionary) -> String:
	if s.has("auto"):
		return s.auto
	if u.cool.has(s.id):
		return "冷卻中，還要 %d 回合" % maxi(1, u.wait(s.id))
	if s.has("daily") and u.used.has("daily_" + s.id):
		return "本回合已使用"
	if s.cost == "a" and u.action < 1:
		return "動作已用完"
	if s.cost == "b" and u.bonus < 1:
		return "附贈動作已用完"
	if s.sp > u.sp:
		return "能量不足"
	if s.hp_cost > 0 and u.hp <= u.max_hp * s.hp_cost:
		return "生命不足"
	if s.has("once") and u.used.has("battle_" + s.id):
		return "本場已使用"
	if s.has("summon") and minions(u) >= _pack_size(u, s):
		return "召喚物已達上限"
	if s.has("item") and items.get(s.item, 0) < 1:
		return "道具已用完"
	return ""


## 站在 from 能不能對目標使用；空字串代表可以
func check(u: Unit, s: Dictionary, t: Unit, p: Vector3, from: Vector3) -> String:
	var why := _check(u, s, t, p, from)
	if why in ["距離太遠", "視線被擋住"] and s.g.has("relay") and seat(u, s, t, p, from) != from:
		return ""
	return why


## 這一招實際從哪裡放出去：裝了「借位」而自己打不到時，用打得到的隊友位置
func seat(u: Unit, s: Dictionary, t: Unit, p: Vector3, from: Vector3) -> Vector3:
	if s.has("from"):
		return s.from
	if s.g.has("relay") and _check(u, s, t, p, from) != "":
		for x in mates(u):
			if x != u and _check(u, s, t, p, x.position) == "":
				return x.position
	return from


func _check(u: Unit, s: Dictionary, t: Unit, p: Vector3, from: Vector3) -> String:
	if s.tgt == "self":
		return ""
	if s.tgt != "ground":
		if t == null:
			return "請指定目標"
		var judged: bool = s.g.has("judge") and t.team == 1 - u.team
		if ((s.tgt == "foe") == (t.team == u.team) or (s.tgt == "ally" and t.team == 2)) and not judged:
			return "目標不符"
		if s.tgt == "ally" and t.prop:
			return "目標不符"
		if judged and (not t.alive() or t.has("hidden")):
			return "看不見目標"
		if s.g.has("slowheal") and not t.alive():
			return "緩釋救不起倒下的人"
		if s.tgt == "foe" and not t.alive():
			return "目標已倒下"
		if s.tgt == "foe" and t.has("hidden"):
			return "看不見目標"
		if s.has("downed") and t.alive():
			return "只能扶起倒下的隊友"
		if s.has("heal") and t.hp >= t.max_hp and not judged and not s.g.has("overflow") and (not u.perk("overflow") or s.has("item")):
			return "生命已滿"
		if not s.has("heal") and not t.alive():
			return "目標已倒下"
		if t.owner_unit and not t.alive():
			return "召喚物無法復活"
		p = t.position
	if Arena.flat(from, p) > s.rng:
		return "距離太遠"
	if not is_ranged(s) and not s.has("strike") and absf(from.y - p.y) > LEDGE:
		return "高度差太大"
	if t != u and not s.has("blind") and not arena.sight(from, p).los:
		return "視線被擋住"
	if s.has("tp") and (arena.grid.is_point_solid(arena.cell(p)) or others(u).any(func(o): return Arena.flat(o, p) < Arena.APART)):
		return "無法站在這裡"
	if s.has("strike") and Arena.flat(from, p) > Data.MELEE and not landing(u, t, from).is_finite():
		return "目標身邊沒有空位"
	return ""


## 突進類技能會停在目標身邊的哪裡
func landing(u: Unit, t: Unit, from: Vector3) -> Vector3:
	var blockers := others(u)
	var base := atan2(from.z - t.position.z, from.x - t.position.x)
	for i in 12:
		var a := base + (i + 1) / 2 * (PI / 6) * (1 if i % 2 else -1)
		var p := arena.grounded(t.position + Vector3(cos(a), 0, sin(a)) * 1.3)
		if not arena.grid.is_point_solid(arena.cell(p)) and absf(p.y - t.position.y) < LEDGE \
				and not blockers.any(func(o): return Arena.flat(o, p) < Arena.APART):
			return p
	return Vector3.INF


## 走過去的路。會繞開有害地面；玩家繞路就走不到時改走直線，畫面會警告
func route(u: Unit, to: Vector3, also: Unit = null) -> PackedVector3Array:
	var blockers := others(u, also)
	if arena.risky.is_empty() or u.perk("flying"):
		return arena.path(u.position, to, blockers)
	var safe := arena.path(u.position, to, blockers, true)
	if not piloted(u) and Arena.length(safe) > u.move:
		return arena.path(u.position, to, blockers)
	return safe


func _mark_risky() -> void:
	arena.risky.clear()
	for sf in surfaces:
		if sf.id in ["holy", "oil"]:
			continue
		var c := arena.cell(sf.pos)
		var n := ceili(sf.r / Arena.CELL)
		for y in range(maxi(0, c.y - n), mini(Arena.N, c.y + n + 1)):
			for x in range(maxi(0, c.x - n), mini(Arena.N, c.x + n + 1)):
				var p := arena.grounded(arena.center(Vector2i(x, y)))
				if Arena.flat(p, sf.pos) <= sf.r + 0.2 and absf(p.y - sf.pos.y) < LEDGE:
					arena.risky[Vector2i(x, y)] = true


## 沿路走到第一個能出手的位置。回傳路徑；走不到就回傳空的。
func approach(u: Unit, s: Dictionary, t: Unit, p: Vector3, known := {}) -> PackedVector3Array:
	if s.tgt == "self" or check(u, s, t, p, u.position) == "":
		return PackedVector3Array([u.position])
	if u.move <= 0 or (s.has("tp") and s.n == 0) or (t and s.tgt != "ground" and check(u, s, t, p, t.position) in ["目標不符", "目標已倒下", "看不見目標", "只能扶起倒下的隊友", "生命已滿", "召喚物無法復活"]):
		return PackedVector3Array()
	if not known.has(t): # AI 對同一目標比較多個技能時共用路徑
		known[t] = Arena.cut(route(u, t.position if t else p, t), u.move)
	var full: PackedVector3Array = known[t]
	for i in range(1, full.size()):
		if check(u, s, t, p, full[i]) == "":
			return full.slice(0, i + 1)
	return PackedVector3Array()


func affected(u: Unit, s: Dictionary, t: Unit, p: Vector3, from: Vector3) -> Array[Unit]:
	var out: Array[Unit] = []
	if s.r <= 0 and not s.has("line"):
		if s.tgt == "self":
			out.append(u)
		elif t:
			out.append(t)
		return out
	from = seat(u, s, t, p, from)
	var mid := from if s.tgt == "self" else p
	var end := line_end(s, from, p)
	for x in units:
		if (not x.alive() and not (s.has("heal") and x.owner_unit == null)) or (s.has("foes") and x.team == u.team) \
				or (s.has("allies") and (x.team != u.team or x.prop)) or (x == u and s.g.has("havoc") and s.tgt == "self"):
			continue
		var at := from if x == u else x.position
		if s.has("line"):
			if x == u:
				continue
			if s.has("cone"):
				var way := Vector3(at.x - from.x, 0, at.z - from.z)
				if way.length() <= s.rng and way.angle_to(end - from) <= s.cone and arena.sight(from, at).los:
					out.append(x)
				continue
			var a := Vector3(from.x, 0, from.z)
			var near := Geometry3D.get_closest_point_to_segment(Vector3(at.x, 0, at.z), a, Vector3(end.x, 0, end.z))
			if Arena.flat(near, at) <= s.line and arena.sight(from, at).los:
				out.append(x)
		elif Arena.flat(at, mid) <= s.r and (x == u or s.has("blind") or arena.sight(mid, at).los) and not (s.g.has("ring") and Arena.flat(at, mid) < s.r / 2):
			out.append(x)
	if s.g.has("sharper"): # 由近到遠穿過去
		out.sort_custom(func(x, y): return Arena.flat(x.position, from) < Arena.flat(y.position, from))
	return out


func line_end(s: Dictionary, from: Vector3, p: Vector3) -> Vector3:
	var dir := p - from
	dir.y = 0
	return from + dir.normalized() * s.rng


## 對這個位置出手時的招式：聖罰改成傷害、地面引爆、高處躍下、隱身割喉。畫面預估、AI 與實際結算共用
func aimed(u: Unit, s: Dictionary, t: Unit, p: Vector3, from: Vector3) -> Dictionary:
	if s.g.is_empty():
		return s
	var out := s
	if s.g.has("judge") and t and t.team != u.team:
		out = s.duplicate()
		out.erase("heal")
		out.merge({"tgt": "foe", "kind": "save", "elem": "holy", "again": s.get("again", []), "flat": 1.0}, true)
	if s.g.has("detonate"):
		out = out.duplicate()
		out.n += 2 * _fuel(s, from if s.tgt == "self" else p).size()
	if s.g.has("skyfall") and from.y - p.y > 0.4:
		out = out.duplicate()
		out.scale *= 2.0
	if s.g.has("coldblood") and u.has("hidden"):
		out = out.duplicate()
		out.n *= 2
	return out


## 「引爆地面」會用掉哪幾片
func _fuel(s: Dictionary, at: Vector3) -> Array:
	return surfaces.filter(func(sf): return sf.turns < LASTS and Arena.flat(sf.pos, at) < sf.r + maxf(s.r, 1.0)).slice(0, 3)


## 命中修正。擲骰與畫面上的命中率共用這一份。
func odds(u: Unit, s: Dictionary, t: Unit, from: Vector3) -> Dictionary:
	var to_hit: int = u.hit + s.get("aim", 0)
	var armor := t.armor()
	var good := []
	var bad := []
	var notes := []
	var ranged := is_ranged(s)
	if u.has("bless"):
		to_hit += 2
		notes.append("祝福 +2")
	if from.y - t.position.y > LEDGE:
		to_hit += 2
		notes.append("高地 +2")
	elif t.position.y - from.y > LEDGE:
		to_hit -= 2
		notes.append("低地 -2")
	if ranged and not u.perk("longshot") and not s.g.has("seeker") and arena.sight(from, t.position).cover:
		to_hit -= 2
		notes.append("掩體 -2")
	if units.any(func(x): return x != t and x.team == t.team and x.alive() and x.perk("aura") and Arena.flat(x.position, t.position) <= 2.4):
		armor += 2
		notes.append("盾衛保護 -2")
	if u.has("hidden"):
		good.append("隱身")
	if u.used.has("shadowblade") and s.has("weapon"):
		good.append("影中出刀")
	if s.g.has("fate"):
		good.append("逆命")
	if t.has("rooted"):
		good.append("目標定身")
	if t.has("stun"):
		good.append("目標暈眩")
	if t.has("prone"):
		(bad if ranged else good).append("目標倒地")
	if u.has("fear"):
		bad.append("恐懼")
	if u.has("poison"):
		bad.append("中毒")
	if u.has("taunt") and is_instance_valid(u.taunter) and u.taunter.alive() and t != u.taunter:
		bad.append("被挑釁")
	if ranged and not s.g.has("seeker") and not s.g.has("pointblank") and not s.has("from") and foes_of(u).any(func(x): return Arena.flat(x.position, from) <= Data.MELEE and not x.has("stun")):
		bad.append("被貼身")
	var adv := int(not good.is_empty()) - int(not bad.is_empty())
	if not good.is_empty():
		notes.append("優勢：" + "、".join(good))
	if not bad.is_empty():
		notes.append("劣勢：" + "、".join(bad))
	var p := clampf((21 - (armor - to_hit)) / 20.0, 0.05, 0.95)
	if adv > 0:
		p = 1 - (1 - p) * (1 - p)
	elif adv < 0:
		p = p * p
	return {"to_hit": to_hit, "armor": armor, "adv": adv, "p": p, "notes": notes}


## 目標對 u 的豁免加值
static func guts(u: Unit, x: Unit) -> int:
	return x.save_bonus() - (2 if u.perk("nightmare") and x.has("fear") else 0)


func save_odds(u: Unit, t: Unit, s := {}) -> float: # 目標豁免失敗的機率
	var p := clampf((u.dc() - guts(u, t) - 1) / 20.0, 0.05, 0.95)
	return 1 - (1 - p) * (1 - p) if s.get("g", {}).has("fate") else p


func can_sneak(u: Unit, s: Dictionary, t: Unit, adv: int) -> bool:
	return u.sneak > 0 and not u.used.has("sneak") and s.has("weapon") and adv >= 0 and (adv > 0 or _ally_beside(u, t))


## 擲出多少以上算重擊
func crit_at(u: Unit, x: Unit) -> int:
	if u.perk("dull"):
		return 99
	var alone := u.perk("duel") and not units.any(func(y): return y != x and y.team == x.team and y.alive() and Arena.flat(y.position, x.position) <= 3.0)
	return 20 - int(u.perk("keen")) - (2 if alone else 0)


func _ally_beside(u: Unit, t: Unit) -> bool:
	return units.any(func(x): return x != u and x.team == u.team and x.alive() and not x.prop and Arena.flat(x.position, t.position) <= Data.MELEE + 0.3)


## 固定加成與額外骰：[骰數清單 [n,d], 固定值, 倍率]。實際傷害與畫面預估共用。
func _damage_parts(u: Unit, s: Dictionary, x: Unit, from: Vector3) -> Dictionary:
	var extra := []
	var flat: float = u.dmg * s.get("flat", 0.4 if s.hits > 2 and not s.has("weapon") else 1.0) # 武器連打精通後多一下，不能反而變弱
	var mult := 1.0
	var armed: bool = s.has("weapon")
	if s.kind == "hit" and x.has("mark"):
		extra.append([1, 6])
	if s.g:
		flat = flat * (0.5 if s.g.has("explode") else 1.0) + mini(10, u.souls.get(s.id, 0) / 4)
		if s.g.has("react"):
			extra.append([2 * ["burn", "slow", "poison"].filter(func(k): return x.has(k)).size(), maxi(4, s.d)])
		if s.g.has("verdict") and (x.has("stun") or x.has("slow")):
			extra.append([3, s.d])
	mult *= power(u, s, x, from) * u.might * (1.25 if u.has("zest") else 1.0)
	if x.forted and x.has("guard") and (s.r > 0 or s.has("line")):
		mult *= 0.5
	if armed:
		flat += (4 if u.perk("stomp") and x.has("prone") else 0) + (4 if u.used.has("tailwind") else 0) + (u.fury if u.has("fervor") else 0)
	flat += (3 if u.perk("scent") and x.has("fear") else 0) + (3 if u.perk("snared") and (x.has("rooted") or x.has("slow")) else 0)
	if u.perk("pressure") and (x.has("stun") or x.has("prone")):
		extra.append([1, 8])
	if u.perk("exploit"):
		flat += mini(6, 2 * x.ills().size())
	if u.perk("conductor") and elem_on(s, x) == "bolt":
		flat += mini(9, 3 * foes_of(u).filter(func(y): return y != x and Arena.flat(y.position, x.position) <= 3.0).size())
	if u.used.has("loop") and not armed:
		mult *= 1.4
	if s.id == "fan" and u.perk("thousand") and x.ills():
		extra.append([2, s.d])
	if s.id == "grasp" and u.perk("gravity"):
		extra.append([mini(3, foes_of(u).filter(func(y): return y != x and Arena.flat(y.position, x.position) <= 2.4).size()), s.d])
	if armed:
		flat += (3 if u.has("rage") else 0) + (5 if u.perk("bloodied") and u.hp * 2 < u.max_hp else 0)
		if u.used.has("drilled"):
			flat += 5
		if u.has("bless") and is_instance_valid(u.giver.get("bless")) and u.giver.bless.perk("anthem"):
			flat += 3
		if u.perk("zeal"):
			extra.append([1, 8])
		if u.perk("debt"):
			flat += (u.max_hp - u.hp) * 10 / u.max_hp
		if u.perk("skywalk") and u.used.get("walked", 0.0) >= 4.0:
			extra.append([mini(3, int(u.used.walked / 4.0)), 8])
		if u.perk("longshot") and Arena.flat(from, x.position) > 8.0:
			flat += 4
	if u.perk("farshot") and is_ranged(s) and not s.has("item"):
		var far := Arena.flat(from, x.position)
		flat += 2 * int(far / 4.0)
		if far < 6.0:
			mult *= 0.5
	flat += (6 if u.perk("laststand") and u.hp * 3 < u.max_hp else 0) + (4 if u.perk("vanguard") and turn_no == 1 else 0)
	if u.perk("glass"):
		mult *= 1.5
	if u.has("enrage"):
		flat += 2
	if u.perk("avenger") and units.any(func(y): return y.team == u.team and not y.alive() and y.owner_unit == null):
		flat += 5
	if u.perk("hunter") and x.hp * 5 < x.max_hp * 2:
		flat += 4
	if units.any(func(y): return y != u and y.team == u.team and y.alive() and y.perk("warbanner") and Arena.flat(y.position, u.position) <= 5.0):
		flat += 2
	if x.perk("ethereal") and Arena.flat(from, x.position) > 4.0:
		mult *= 0.5
	if u.perk("pack") and _ally_beside(u, x):
		flat += 4
	if u.perk("opener") and x.hp == x.max_hp:
		extra.append([2, 6])
	if u.perk("chill") and x.has("slow"):
		extra.append([1, 8])
	if u.perk("doom") and x.has("hex"):
		extra.append([1, 10])
	if s.has("combo") and x.has(s.combo[0]):
		extra.append([s.combo[1], s.d])
	if s.has("execute") and x.hp * 2 < x.max_hp:
		mult *= 2.0
	if u.perk("giantbane") and (x.boss or x.affixes):
		mult *= 1.3
	if s.has("item") and u.perk("alchemist"):
		mult *= 2.0
	return {"extra": extra, "flat": flat, "mult": mult}


## 威力倍率：寶石的加減先相加，最低剩三成，再乘上這次釋放的倍率
func power(u: Unit, s: Dictionary, x: Unit, from: Vector3) -> float:
	return maxf(Gems.FLOOR, 1.0 + s.pow + (Gems.more(self, u, s, x, from) if s.g else 0.0)) * s.scale


## 對這個目標算哪種屬性。「剋制」挑它最怕的
func elem_on(s: Dictionary, x: Unit) -> String:
	if not s.g.has("bane"):
		return s.elem
	return Data.ELEMS.keys().reduce(func(a, b): return a if x.res.get(a, 1.0) >= x.res.get(b, 1.0) else b, s.elem)


## pure 不看屬性抗性與弱點
func resist(x: Unit, amount: float, elem: String, pure := false) -> float:
	if not pure:
		amount *= x.res.get(elem, 1.0)
	if x.brand == elem:
		amount *= 1.5
	if x.has("endure"):
		amount *= 0.8
	if x.has("rage") and elem == "phys":
		amount *= 0.5
	if x.has("hex"):
		amount *= 1.2
	if x.perk("glass"):
		amount *= 1.5
	if x.perk("coat_" + elem):
		amount *= 0.5
	if x.perk("ironbody"):
		amount -= 2
	if x.perk("frail"):
		amount += 2
	if x.has("guard") and is_instance_valid(x.giver.get("guard")) and x.giver.guard.perk("oathplate"):
		amount -= 3
	return amount


func expected(u: Unit, s: Dictionary, x: Unit, from: Vector3) -> float:
	from = seat(u, s, x, x.position, from)
	var parts := _damage_parts(u, s, x, from)
	var sum: float = s.n * (s.d + 1) / 2.0 + parts.flat
	if s.g.has("explode"): # 擲出最大值再擲一顆，平均多出 1/(面數-1)
		sum += s.n * (s.d + 1) / 2.0 / (s.d - 1)
	for e in parts.extra:
		sum += e[0] * (e[1] + 1) / 2.0
	if can_sneak(u, s, x, 0):
		sum += (u.sneak + u.lvl / 2) * 3.5
	return maxf(0, resist(x, sum * parts.mult, elem_on(s, x), s.g.has("pure"))) * s.hits


## 走這條路會被誰藉機攻擊
func provokers(u: Unit, path: PackedVector3Array) -> Array[Unit]:
	var out: Array[Unit] = []
	for i in range(1, path.size()):
		for x in _leaving(u, path[i - 1], path[i]):
			if not out.has(x):
				out.append(x)
	return out


func _leaving(u: Unit, a: Vector3, b: Vector3) -> Array[Unit]:
	if u.has("disengage") or u.has("hidden") or u.perk("dragonstep"):
		return []
	return foes_of(u).filter(func(x): return x.reaction and x.atk[2] <= 2.6 and not x.has("prone") and not x.has("stun") and not x.has("rout") \
		and Arena.flat(x.position, a) <= x.atk[2] and Arena.flat(x.position, b) > x.atk[2])


## 走這條路會踏進哪些有害地面
func hazards(u: Unit, path: PackedVector3Array) -> Array:
	var out := []
	if path.size() > 0 and doomed(path[-1]) and (path.size() == 1 or not doomed(path[0])):
		out.append({"id": "fire", "pos": path[-1], "r": 1.0, "name": "火圈外" if beyond(path[-1]) else "雷印"})
	if u.perk("flying") or surfaces.is_empty():
		return out
	for i in range(1, path.size()):
		for sf in surfaces_at(path[i]):
			if sf.id != "holy" and sf.id != "oil" and not out.has(sf) and Arena.flat(sf.pos, path[0]) > sf.r:
				out.append(sf)
	return out


# ---------- 地面效果 ----------

## more：by 誰放的、drift 會飄、grow 會擴大、walker 跟著施放者、flint 踩到就點燃
func add_surface(id: String, at: Vector3, r: float, turns: int, team: int, more := {}) -> void:
	at = arena.grounded(at)
	var touching := surfaces.filter(func(sf): return Arena.flat(sf.pos, at) < sf.r + r - 0.3 and absf(sf.pos.y - at.y) < LEDGE)
	if id == "oil" and touching.any(func(sf): return sf.id == "fire"):
		id = "fire"
		turns = 2
	if id == "ice":
		for sf in touching:
			if sf.id == "fire":
				_drop_surface(sf)
	for sf in touching: # 同種疊在同一處就只延長
		if sf.id == id and Arena.flat(sf.pos, at) < 1.0 and surfaces.has(sf):
			sf.turns = maxi(sf.turns, turns)
			sf.merge(more, true)
			return
	var new := {"id": id, "pos": at, "r": r, "turns": turns, "team": team, "node": null}
	new.merge(more)
	surfaces.append(new)
	_mark_risky()
	if fx:
		new.node = fx.surface(new)
	if id == "fire":
		ignite(at, r)


## 火碰到油會延燒，碰到毒霧會爆燃，碰到冰會融化
func ignite(at: Vector3, r: float) -> void:
	for sf in surfaces.duplicate():
		if not surfaces.has(sf) or Arena.flat(sf.pos, at) > sf.r + r - 0.3 or absf(sf.pos.y - at.y) > LEDGE + 1.0:
			continue
		match sf.id:
			"ice":
				_drop_surface(sf)
			"oil":
				_drop_surface(sf)
				say("　[color=#ff9a4a]油漬燒起來了！[/color]")
				for x in units:
					if x.alive() and Arena.flat(x.position, sf.pos) <= sf.r and not x.perk("flying"):
						_enter(x, {"id": "fire", "team": sf.team}, false)
				add_surface("fire", sf.pos, sf.r, 3, sf.team)
			"poison":
				_drop_surface(sf)
				say("　[color=#ff9a4a]毒霧爆燃！[/color]")
				_boom(sf.pos, sf.r, 2, null)


func _drop_surface(sf: Dictionary) -> void:
	surfaces.erase(sf)
	_mark_risky()
	if sf.node:
		fx.fade_surface(sf.node)


func _age_surfaces() -> void:
	for sf in surfaces.duplicate():
		sf.turns -= 1
		if sf.turns <= 0:
			_drop_surface(sf)
		elif sf.has("drift"):
			var foes := foes_of(sf.by)
			if foes:
				var near: Unit = foes.reduce(func(a, b): return a if Arena.flat(a.position, sf.pos) <= Arena.flat(b.position, sf.pos) else b)
				_shift(sf, sf.pos + (near.position - sf.pos).limit_length(3.0), sf.r)
		elif sf.has("grow"):
			_shift(sf, sf.pos, sf.r + 0.8)
	if mod == "swamp" and turn_no % 2 == 0 and surfaces.filter(func(sf): return sf.id == "poison").size() < SWAMP:
		_field_surface()


## 地面效果換位置或大小，圈到的人算踏入
func _shift(sf: Dictionary, at: Vector3, r: float) -> void:
	var was := surfaces_at(at).has(sf)
	var before := units.filter(func(x): return x.alive() and Arena.flat(x.position, sf.pos) <= sf.r)
	at = arena.grounded(at)
	if sf.node:
		if r != sf.r:
			fx.fade_surface(sf.node)
			sf.node = null
		else:
			sf.node.position = at
	sf.pos = at
	sf.r = r
	if fx and sf.node == null:
		sf.node = fx.surface(sf)
	_mark_risky()
	for x in units.duplicate():
		if x.alive() and not before.has(x) and Arena.flat(x.position, at) <= r and absf(x.position.y - at.y) < LEDGE and not (sf.id == "holy" and x.team == sf.team):
			_enter(x, sf, false)
	if sf.id == "fire" and not was:
		ignite(at, r)


func _enter(u: Unit, sf: Dictionary, staying: bool) -> void:
	if u.team == 2:
		if sf.id == "fire":
			hurt(u, 99, null, "", "fire")
		return
	if u.perk("flying") or not u.alive():
		return
	match sf.id:
		"fire":
			hurt(u, d(4) + 1 + u.max_hp / 25, null, "火焰", "fire")
			afflict(u, "burn", 1, null)
		"poison":
			afflict(u, "poison", 2, null)
		"holy":
			var by: Unit = sf.get("by")
			if by and by.perk("holyland") and u.team != sf.team:
				hurt(u, d(6) + by.lvl, by, "聖域", "holy")
		"oil" when sf.has("flint") and u.team != sf.team:
			ignite(sf.pos, 0.5)
		"oil", "mire":
			afflict(u, "slow", 1, null)
			if not staying:
				u.move *= 0.5
		"ice":
			if not staying and d(20) + u.save_bonus() < 12 + round_no / 3:
				say("　%s 在冰面上滑倒" % u.title)
				afflict(u, "prone", 1, null)
				u.move = 0
			elif not staying:
				u.move *= 0.6


func _boom(at: Vector3, r: float, n: int, by: Unit) -> void:
	if fx:
		fx.explosion(at, r)
	for x in units.duplicate():
		if x.alive() and Arena.flat(x.position, at) <= r and absf(x.position.y - at.y) < 3.0:
			hurt(x, dice(n, 6) + round_no, by, "爆炸", "fire")
	ignite(at, r)


# ---------- 執行 ----------

func say(text: String) -> void:
	logged.emit(text)


func pause(t: float) -> void:
	if not fast:
		await get_tree().create_timer(t, false).timeout


func pop(u: Unit, text: String, color: Color, big := false) -> void:
	if hud:
		hud.pop(u.position + Vector3.UP * 2.2 * u.size, text, color, big)


func walk(u: Unit, path: PackedVector3Array) -> void:
	var start := u.position
	await _walk(u, path)
	await _reactions()
	if u.used.has("trail"):
		_wake(u, start, u.position, u.used.trail)
	for sf in surfaces.duplicate():
		if sf.get("walker") == u and Arena.flat(sf.pos, u.position) > 0.1:
			_shift(sf, u.position, sf.r)
	if Arena.flat(start, u.position) > 2.0: # 走遠了才留痕跡，自己不會踩在上面
		if u.perk("firetrail"):
			add_surface("fire", start, 1.3, 2, u.team)
		if u.perk("icetrail"):
			add_surface("ice", start, 1.3, 2, u.team)


func _walk(u: Unit, path: PackedVector3Array) -> void:
	if u.body and path.size() > 1:
		u.body.walking = true
	for i in range(1, path.size()):
		for x in _leaving(u, path[i - 1], path[i]):
			x.reaction = x.perk("unmoved")
			say("%s 對離開的 %s 發動藉機攻擊！" % [x.title, u.title])
			pop(x, "藉機攻擊", Color("ffb86b"))
			var s := Data.resolve(x, Data.attack(x), "attack")
			x.face(u.position)
			if fx:
				u.body.walking = false
				await fx.swing(x, u.position, s)
			var before := u.hp
			_apply(x, s, u, x.position)
			await pause(0.25)
			await _reactions()
			if not u.alive() or u.has("prone") or u.has("stun") or (x.perk("sentinel") and u.hp < before):
				u.move = 0
				u.refresh_pose()
				if u.body:
					u.body.walking = false
				return
			if u.body:
				u.body.walking = true
		var step := Arena.flat(path[i - 1], path[i])
		u.move = maxf(0, u.move - step)
		u.used["walked"] = u.used.get("walked", 0.0) + step
		u.moved += step
		u.face(path[i])
		var k := 0.0
		while not fast and k < 1.0:
			await get_tree().process_frame
			k = minf(1, k + get_process_delta_time() * 7.5 / maxf(step, 0.01))
			u.position = path[i - 1].lerp(path[i], k)
		u.position = path[i]
		grab(u)
		if u.has("fear") and u.giver.get("fear") and u.giver.fear.used.has("battle_noescape"):
			if int(u.moved / 3.0) > int((u.moved - step) / 3.0):
				hurt(u, d(6), u.giver.fear, "無處可逃", "dark")
		for sf in surfaces_at(path[i]):
			if Arena.flat(sf.pos, path[i - 1]) > sf.r:
				_enter(u, sf, false)
		if not u.alive() or u.has("prone") or (u.move <= 0 and i + 1 < path.size()):
			break
	if u.body:
		u.body.walking = false
	u.refresh_pose()


## 花掉這招的動作、能量與次數，開始冷卻
func _pay(u: Unit, s: Dictionary) -> void:
	match s.cost:
		"a": u.action -= 1
		"b": u.bonus -= 1
	u.sp -= s.sp
	if s.hp_cost > 0:
		u.hp = maxi(1, u.hp - roundi(u.max_hp * s.hp_cost))
	if s.has("daily"):
		u.used["daily_" + s.id] = true
	if s.has("item"):
		items[s.item] -= 1
		u.used["bandolier"] = true
	_count(u, s)


## 記下用過一次。u 的回合裡用掉的，這回合結束時會先扣 1
func _count(u: Unit, s: Dictionary) -> void:
	if s.has("once"):
		u.used["battle_" + s.id] = true
	if s.id == "surge" and u.perk("allout"):
		u.used["battle_allout"] = true
	if s.g.is_empty():
		return
	u.used["battle_n_" + s.id] = u.used.get("battle_n_" + s.id, 0) + 1
	if s.cd > 0:
		u.cool[s.id] = s.cd
		if u == active: # 自己回合用的，這回合結束那次不算
			u.cool[s.id] += 1
			u.used["fired_" + s.id] = true


func use(u: Unit, s: Dictionary, t: Unit, p: Vector3) -> void:
	_spree = 0
	_chase = null
	var veiled := u.has("hidden")
	_pay(u, s)
	if t and s.tgt != "ground":
		p = t.position
	if s.tgt != "self":
		u.face(p)
	say("[b]%s[/b] 使用 [color=#%s]%s[/color]%s" % [u.title, Data.ELEMS[s.elem].color.to_html(false), s.name, "（%s）" % t.title if t and t != u and s.tgt != "ground" else ""])
	if hud and s.id != "attack":
		hud.announce(u, s)
	var g: Dictionary = s.g
	if g.has("chaos"):
		s = s.duplicate()
		var to: Array = Gems.RANDOM[rng.randi() % Gems.RANDOM.size()]
		s.elem = to[0]
		s.add = s.add + [[to[1], 2]]
	if g.has("gambler"):
		var r := d(20)
		s = s.duplicate()
		s.scale *= 2.0 if r >= 15 else 0.5 if r <= 7 else 1.0
		pop(u, "賭徒 %d：%s" % [r, "加倍" if r >= 15 else "減半" if r <= 7 else "正常"], Color("ffd24a"), r >= 15)
	if g.has("standard"):
		zones.append({"by": u, "s": s, "at": u.position if s.tgt == "self" else p, "turns": 3, "held": []})
		_zones()
		if fx:
			fx.ring(u.position, s.r, Data.ELEMS[s.elem].color)
	var doubled := u.mirror # 上一招留下的鏡影
	u.mirror = false
	if g.has("charge"):
		pending.append({"u": u, "s": s, "t": t, "p": p})
		pop(u, "蓄力中", Color("ffb347"))
		if fx:
			fx.sigil(u, s.icon, Data.ELEMS[s.elem].color)
	else:
		await _release(u, s, t, p)
		for k in s.get("again", []) + ([0.5] if doubled and s.n + s.get("temp", 0) > 0 else []):
			await _repeat(u, s, t, p, k)
		if g.has("endless"):
			for i in 5:
				if rng.randf() >= 0.35:
					break
				await _repeat(u, s, t, p, 1.0)
		if g.has("tornado"):
			await _spin_on(u, s)
		if g.has("chase") and _chase and not u.used.has("chase"):
			u.used["chase"] = true
			await _repeat(u, s, null, _chase.position, 1.0)
	if g.has("after"):
		pending.append({"u": u, "s": s, "t": t, "p": p, "from": u.position, "k": 0.6})
	if g.has("rod") and t:
		pending.append({"u": u, "s": s, "t": t, "p": p, "from": u.position, "k": 0.5, "only": true})
	if g.has("orbit"):
		zones.append({"by": u, "s": s, "at": Vector3.INF, "turns": 3, "held": [], "pulse": true})
	if g.has("totem"):
		_totem(u, s)
	await _aftermath(u, s)
	if veiled and _spree > 0 and u.alive() and u.perk("silent"):
		afflict(u, "hidden", 2, u)
	if g.has("duet"):
		await _duet(u, s, t, p)
	await _reactions()
	if u.body:
		u.body.refresh(u)


## 出手之後的代價與收尾：每次「使用」只算一次，額外釋放不重複
func _aftermath(u: Unit, s: Dictionary) -> void:
	var g: Dictionary = s.g
	if s.tgt == "foe" or (s.n > 0 and not s.has("heal")):
		u.status.erase("hidden")
		u.status.erase("zest")
		u.used["battle_elem"] = s.elem
	if s.has("weapon"):
		u.used.erase("shadowblade")
		u.used.erase("tailwind")
	elif s.n > 0 and not s.has("heal"):
		u.used.erase("phase")
		u.used.erase("loop")
	if s.id in ["misty", "barrier"] and u.perk("loop"):
		u.used["loop"] = true
	if s.id in ["wind", "surge"] and u.perk("drilled"):
		u.used["drilled"] = true
	if s.id == "blink" and u.perk("dusk") and not u.used.has("dusk"):
		u.used["dusk"] = true
		afflict(u, "hidden", 2, u)
	if u.perk("quiver") and not u.used.has("quiver") and s.n > 0 and (s.r > 0 or s.has("line")) and foes_of(u):
		u.used["quiver"] = true
		_react.append({"kind": "basic", "who": u, "at": foes_of(u).reduce(func(a, b): return a if Arena.flat(a.position, u.position) <= Arena.flat(b.position, u.position) else b)})
	u.casts += 1
	if s.id == "blink":
		u.used.erase("hitrun")
		if u.perk("shadowblade"):
			u.used["shadowblade"] = true
	if s.id == "windstep" and u.perk("tailwind"):
		u.used["tailwind"] = true
	if s.id == "misty" and u.perk("phase"):
		u.used["phase"] = true
	if s.id in ["wind", "surge"] and u.perk("veteran"):
		_shield(u, 6 + u.lvl)
	if u.used.has("vanish_now"):
		u.used.erase("vanish_now")
		afflict(u, "hidden", 2, u)
	if g.is_empty():
		return
	if g.has("cycle"):
		for k in u.cool.keys():
			if k != s.id:
				u.cool[k] -= 1
				if u.cool[k] <= 0:
					u.cool.erase(k)
	if g.has("endure"):
		afflict(u, "endure", 1, null)
	if g.has("openguard"):
		afflict(u, "open", 1, null)
	if g.has("cleanse"):
		_cure(u, 1)
	if g.has("renew"):
		afflict(u, "regen", 2, null)
	if g.has("heavy"):
		u.move = 0
		u.debt["move"] = true
	if g.has("weary"):
		u.debt["bonus"] = true
	if g.has("brace"):
		u.move = 0
	if g.has("mirror"):
		u.mirror = true
		pop(u, "留下鏡影", Color("d8d8ff"))


## 額外釋放：不花動作能量，也不再觸發其他「施放」寶石。原本的目標打不到就換最近的
func _repeat(u: Unit, s: Dictionary, t: Unit, p: Vector3, k: float, from := Vector3.INF) -> void:
	if not u.alive() or winner() >= 0:
		return
	var x := s.duplicate()
	x.scale *= k
	x.extra = true
	x.erase("tp")
	for key in ["summon", "surge", "gain", "dash"]:
		x.erase(key)
	if from.is_finite():
		x.from = from
	var at := from if from.is_finite() else u.position
	if x.tgt in ["foe", "ally"] and (t == null or check(u, x, t, p, at) != ""):
		var next := seek(u, x, at, p)
		if next.is_empty():
			return
		t = next.t
		p = next.p
	await _release(u, x, t, p)


## 自動施放時挑目標：敵人挑離 near 最近的，隊友挑生命比例最低的，地面挑打到最多的。找不到回傳空的
func seek(u: Unit, s: Dictionary, from: Vector3, near := Vector3.INF) -> Dictionary:
	if s.tgt == "self":
		return {"t": u, "p": from}
	var goal := near if near.is_finite() else from
	var best := {}
	var top := -INF
	var kind: bool = s.tgt == "ally" or s.has("allies") or s.has("heal")
	for x in units:
		if x.team == 2 or x.prop and x.team == u.team or (x.team == u.team) != kind or x.has("hidden") and not kind or not x.alive():
			continue
		if check(u, s, x, x.position, from) != "":
			continue
		var v := -float(x.hp) / x.max_hp if kind else -Arena.flat(x.position, goal) * 0.1
		if s.tgt == "ground":
			for y in affected(u, s, null, x.position, from):
				v += 1.0 if (y.team == u.team) == kind else -2.0
			if v < 0.0 and not kind:
				continue
		if v > top:
			top = v
			best = {"t": x if s.tgt != "ground" else null, "p": x.position}
	return best


## 自動施放一招（反擊、重擊引動、開場、絕境）。free 不付能量
func _auto(u: Unit, id: String, t: Unit, free: bool) -> void:
	if not u.alive() or u.has("stun") or winner() >= 0 or not (id == "attack" or u.skills.has(id)):
		return
	var s := Data.resolve(u, Gems.raw(u, id), id)
	if u.cool.has(id) or (s.has("once") and u.used.has("battle_" + id)) or (not free and u.sp < s.sp):
		return
	var spot := {"t": t, "p": t.position} if t and check(u, s, t, t.position, u.position) == "" else {} if t and t.team != u.team else seek(u, s, u.position)
	if s.has("summon") and minions(u) >= s.summon[1] or spot.is_empty():
		return
	if not free:
		u.sp -= s.sp
	_count(u, s)
	say("[b]%s[/b] 自動放出 %s" % [u.title, s.name])
	pop(u, s.name, Data.ELEMS[s.elem].color, true)
	s.scale /= maxf(Gems.FLOOR, 1.0 + s.pow) / maxf(Gems.FLOOR, 1.15 + s.pow) if s.g.has("brink") and free else 1.0
	if s.tgt != "self":
		u.face(spot.p)
	if s.g.has("standard"):
		zones.append({"by": u, "s": s, "at": u.position, "turns": 3, "held": []})
		_zones()
	await _release(u, s, spot.t, spot.p)


## 免費的普通攻擊；打不到就算了
func _basic(u: Unit, t: Unit, k := 1.0) -> void:
	if not u.alive() or not t.alive() or u.has("stun") or u.prop:
		return
	var s := Data.resolve(u, Data.attack(u), "attack")
	s.scale *= k
	if check(u, s, t, t.position, u.position) != "":
		return
	u.face(t.position)
	if fx:
		if is_ranged(s):
			await fx.cast(u, s, t, t.position, [t])
		else:
			await fx.swing(u, t.position, s)
	_apply(u, s, t, u.position)
	await pause(0.2)


## 反擊與自動施放排在當下這一招結束後才演，不會打斷它
func _reactions() -> void:
	var guard := 0
	while _react and guard < 20:
		guard += 1
		var o: Dictionary = _react.pop_front()
		if o.kind == "cast":
			await _auto(o.who, o.id, o.at, o.get("free", true))
		else:
			if o.kind == "counter":
				pop(o.who, "反擊", Color("ffd873"))
			await _basic(o.who, o.at, o.get("k", 1.0))
	_react.clear()


## 開打時：常駐光環與開場詠唱
func _prelude() -> void:
	for u: Unit in units.duplicate():
		for k in u.sockets:
			if k != "attack" and not u.skills.has(k):
				continue
			if u.sockets[k].has("aura"):
				zones.append({"by": u, "s": Data.resolve(u, Data.SKILLS[k], k), "at": Vector3.INF, "turns": LASTS, "held": []})
			elif u.sockets[k].has("opening"):
				await _auto(u, k, u if Data.SKILLS[k].get("tgt", "foe") == "ally" else null, false)
	_zones()


## 自己回合開始時：蓄力與餘音、圖騰、隨身領域、分身到期
func _due(u: Unit) -> void:
	for o in pending.duplicate():
		if o.u != u:
			continue
		pending.erase(o)
		if not o.has("from"): # 蓄力
			if u.has("stun"):
				pop(u, "蓄力被打斷", Color("c4c0b8"))
				continue
			pop(u, o.s.name, Data.ELEMS[o.s.elem].color, true)
			var t: Unit = o.t
			if o.s.tgt == "foe" and not t.alive():
				var next := seek(u, o.s, u.position, o.p)
				if next.is_empty():
					continue
				t = next.t
			await _release(u, o.s, t, t.position if t and o.s.tgt != "ground" else o.p)
			await _aftermath(u, o.s)
			u.casts = 0
		elif o.s.tgt in ["foe", "ally"]:
			if o.t.alive() and winner() < 0:
				var s: Dictionary = o.s.duplicate()
				s.merge({"scale": s.scale * o.k, "from": o.from, "extra": true}, true)
				await _release(u, s, o.t, o.t.position)
			elif not o.has("only"):
				await _repeat(u, o.s, null, o.p, o.k, o.from)
		else:
			await _repeat(u, o.s, o.t, o.p, o.k, o.from)
	for z in zones.duplicate():
		if z.by != u:
			continue
		if z.has("pulse"):
			await _repeat(u, z.s, u, u.position, 1.0)
		z.turns -= 1
		if z.turns <= 0:
			zones.erase(z)
			_zones(z)
	for o in totems.duplicate():
		if o.by != u or not o.unit.alive():
			continue
		var spot := seek(u, o.s, o.unit.position)
		if spot:
			await _repeat(u, o.s, spot.t, spot.p, 0.4, o.unit.position)
		o.left -= 1
		if o.left <= 0:
			_vanish(o.unit)
			totems.erase(o)
	for o in decoys.duplicate():
		if o.by == u:
			o.left -= 1
			if o.left <= 0:
				_vanish(o.unit)
				decoys.erase(o)
	await _reactions()


func _vanish(x: Unit) -> void:
	if x.alive():
		x.hp = 0
		if fx:
			fx.death(x)


## 戰旗與光環：走進去就有效果，走出去就失效。gone 是剛結束的那一個
func _zones(gone := {}) -> void:
	for z in ([gone] if gone else zones):
		if z.has("pulse"):
			continue
		var fxs: Array = z.s.fx
		var at: Vector3 = z.at if z.at.is_finite() else z.by.position
		for x in units:
			var inside: bool = not gone and z.by.alive() and x.team == z.by.team and x.alive() and not x.prop and Arena.flat(x.position, at) <= z.s.r
			if inside:
				if not x.has(fxs[0]):
					pop(x, Data.STATUS[fxs[0]].name, Color("9fe6a8"))
				x.status[fxs[0]] = maxi(2, x.status.get(fxs[0], 0))
				x.giver[fxs[0]] = z.by
				if z.s.g.has("spoils"):
					x.patron = z.by
				if z.s.g.has("thornveil"):
					x.barb = 4 + z.by.lvl
					x.status["barbs"] = 2
				if not z.held.has(x):
					z.held.append(x)
			elif z.held.has(x):
				z.held.erase(x)
				if x.status.get(fxs[0], 0) <= 2:
					x.status.erase(fxs[0])


func _prop(u: Unit, id: String, at: Vector3) -> Unit:
	var from: Dictionary = Data.PROPS[id]
	if id == "decoy": # 長得跟本人一樣
		from = from.merged({"name": u.title + "的分身", "model": u.cls, "look": u.look, "weapon": u.weapon, "color": u.color, "ac": u.ac}, true)
	var x := Unit.make(id, from, u.team)
	x.owner_unit = u
	x.prop = true
	x.lvl = u.lvl
	x.max_hp += 4 * u.lvl
	x.refill()
	_place(x, arena.nearest_free(at, others(x)))
	if fx:
		fx.summon(x.position, x)
	return x


func _totem(u: Unit, s: Dictionary) -> void:
	if units.size() > 24:
		return
	for o in totems.duplicate(): # 同一招只留最新的一根
		if o.by == u and o.s.id == s.id:
			_vanish(o.unit)
			totems.erase(o)
	totems.append({"unit": _prop(u, "totem", arena.grounded(u.position + Vector3(1.4, 0, 0.6))), "by": u, "s": s, "left": 3})


## 「龍捲」：往打得到最多人的地方移動，再踢一次
func _spin_on(u: Unit, s: Dictionary) -> void:
	var best := u.position
	var top := affected(u, s, u, u.position, u.position).size()
	for i in 16:
		var p := arena.grounded(u.position + Vector3(cos(TAU * i / 8), 0, sin(TAU * i / 8)) * (2.0 if i < 8 else 4.0))
		if arena.grid.is_point_solid(arena.cell(p)) or absf(p.y - u.position.y) > LEDGE or others(u).any(func(o): return Arena.flat(o, p) < Arena.APART):
			continue
		var n := affected(u, s, u, p, p).size()
		if n > top:
			top = n
			best = p
	if best != u.position:
		var from := u.position
		if fx:
			await fx.dash(u, best, s)
		u.position = best
		_land(u, from)
	await _repeat(u, s, u, u.position, 0.5)


## 「雙招」：同時放出技能列右邊那一招
func _duet(u: Unit, s: Dictionary, t: Unit, p: Vector3) -> void:
	var i := u.skills.find(s.id) + 1
	if not u.alive() or i <= 0 or i >= u.skills.size():
		return
	var id: String = u.skills[i]
	var next := Data.resolve(u, Data.SKILLS[id], id)
	if next.has("auto") or next.sp > u.sp or u.cool.has(id) or (next.has("once") and u.used.has("battle_" + id)) or next.has("tp") \
			or (next.has("summon") and minions(u) >= next.summon[1]):
		return
	var spot := {"t": t, "p": p} if next.tgt == s.tgt and check(u, next, t, p, u.position) == "" else seek(u, next, u.position, p)
	if spot.is_empty():
		return
	u.sp -= next.sp
	if next.hp_cost > 0:
		u.hp = maxi(1, u.hp - roundi(u.max_hp * next.hp_cost))
	_count(u, next)
	pop(u, "雙招：" + next.name, Color("ffd24a"))
	await _release(u, next, spot.t, spot.p)


## 真正把一招放出去：位移 → 算出打到誰 → 逐下結算 → 形態寶石 → 地面。每次額外釋放都走這裡
func _release(u: Unit, s: Dictionary, t: Unit, p: Vector3) -> void:
	var g: Dictionary = s.g
	u.used.erase("jumped")
	if g.has("wild") and s.tgt == "foe":
		var pool := foes_of(u).filter(func(x): return check(u, s, x, x.position, u.position) == "")
		if pool:
			t = pool[rng.randi() % pool.size()]
	if t and s.tgt != "ground":
		p = t.position
	var before := u.position
	s = aimed(u, s, t, p, seat(u, s, t, p, u.position))
	if g.has("detonate"):
		for sf in _fuel(s, before if s.tgt == "self" else p):
			_drop_surface(sf)
	if s.has("strike") and not s.has("from") and Arena.flat(u.position, p) > Data.MELEE:
		await _dash_to(u, s, t)
		if g.has("runthrough"):
			await _run_through(u, s, t, before)
	if s.has("tp"):
		if fx:
			await fx.teleport(u, arena.grounded(p), s)
		u.position = arena.grounded(p)
		if before.distance_to(u.position) > 0.1:
			if g.has("twostep"):
				_bring(u, before)
			_land(u, before)
			grab(u)
	if g and (s.has("tp") or s.has("strike") or s.has("dash")):
		if g.has("firepath") or g.has("icepath"):
			var id := "fire" if g.has("firepath") else "ice"
			if s.has("dash"):
				u.used["trail"] = id
			else:
				_wake(u, before, u.position, id)
		if g.has("blastoff"):
			_burst(before, 2.5, 2, u, "殘影爆破", Data.ELEMS[s.elem].color)
		if g.has("double") and units.size() <= 24:
			decoys.append({"unit": _prop(u, "decoy", before), "by": u, "left": 2})
	var origin := seat(u, s, t, p, u.position)
	if origin != u.position and not s.has("from"):
		s = s.duplicate()
		s.from = origin
	var mid := origin if s.tgt == "self" else p
	if g.has("singularity") or g.has("stormeye") or (s.id == "grasp" and u.perk("gravity")):
		s = _gather(u, s, mid)
	var hits := affected(u, s, t, p, origin)
	if u.team == 0 and s.n > 0 and hits.filter(func(x): return x.team == 1).size() > 1:
		blasts += 1
	_self_effects(u, s, t)
	var landed := 0
	for i in s.hits:
		if s.tgt == "foe" and not t.alive():
			if not (g.has("reaim") or (s.id == "missile" and u.perk("homing"))):
				break
			var next := seek(u, s, origin, p)
			if next.is_empty():
				break
			t = next.t
			p = next.p
			hits = [t]
		if i == 1 and g.has("skim"):
			t = await _skim(u, s, t)
			p = t.position
			hits = [t]
		if hud and s.kind == "hit" and hits.size() == 1:
			hud.spin(hits[0], Marks.TEAM[u.team])
		if fx:
			fx.chain = i
			await fx.cast(u, _shown(s), t, p, hits)
		var passed := 0
		for x in hits:
			if x.alive() or s.has("heal"):
				var one := s
				if g.has("sharper") and passed > 0:
					one = s.duplicate()
					one.pow += 0.25 * passed
				passed += 1
				landed += int(_apply(u, one, x, origin if s.tgt == "self" or s.has("line") or s.tgt != "ground" else p))
		if not u.alive():
			break
		await pause(0.3 if i == s.hits - 1 else 0.16 if s.has("weapon") else 0.05)
	if g:
		await _shapes(u, s, t, p, origin, hits)
		if g.has("recover") and landed >= s.hits and not s.has("extra"):
			_refuel(u, s.sp)
	_leave(u, s, mid, origin, p)
	if s.id == "guard" and u.perk("bulwark"):
		for y in mates(u):
			if y != t and Arena.flat(y.position, p) <= 3.0:
				_apply(u, s, y, origin)
	if g.has("whistle"):
		await _whistle(u)
	if g.has("hop") and u.alive() and not s.has("from"):
		await _hop(u, p)


## 特效用的招式：全場的範圍不用真的畫那麼大
func _shown(s: Dictionary) -> Dictionary:
	if s.r <= 9.0:
		return s
	var out := s.duplicate()
	out.r = 9.0
	return out


## 衝到目標身邊
func _dash_to(u: Unit, s: Dictionary, t: Unit) -> void:
	var spot := landing(u, t, u.position)
	if not spot.is_finite():
		return
	if fx:
		await fx.dash(u, spot, s)
	u.moved += Arena.flat(u.position, spot)
	u.position = spot
	u.face(t.position)
	grab(u)


## 「穿身斬」：停在目標身後，沿路其他敵人受一半傷害
func _run_through(u: Unit, s: Dictionary, t: Unit, from: Vector3) -> void:
	var way := (t.position - from) * Vector3(1, 0, 1)
	var spot := arena.grounded(t.position + way.normalized() * 1.4)
	if arena.grid.is_point_solid(arena.cell(spot)) or absf(spot.y - t.position.y) > LEDGE or others(u).any(func(o): return Arena.flat(o, spot) < Arena.APART):
		spot = u.position
	var half := s.duplicate()
	half.scale *= 0.5
	half.push = 0.0
	for y in foes_of(u):
		var near := Geometry3D.get_closest_point_to_segment(y.position * Vector3(1, 0, 1), from * Vector3(1, 0, 1), spot * Vector3(1, 0, 1))
		if y != t and Arena.flat(near, y.position) <= 1.3:
			_apply(u, half, y, u.position)
	if spot != u.position:
		if fx:
			await fx.dash(u, spot, s)
		u.position = spot
		u.face(t.position)


## 「雙人迷蹤」：身旁一名隊友一起過去
func _bring(u: Unit, from: Vector3) -> void:
	var near := mates(u).filter(func(x): return x != u and Arena.flat(x.position, from) <= 2.6)
	if near.is_empty():
		return
	var x: Unit = near.reduce(func(a, b): return a if a.hp * b.max_hp <= b.hp * a.max_hp else b)
	x.position = arena.nearest_free(u.position + Vector3(1.2, 0, 0), others(x))
	if fx:
		fx.ring(x.position, 1.2, Data.ELEMS.bolt.color)
	grab(x)


## 先把敵人拉到中心，再算傷害
func _gather(u: Unit, s: Dictionary, mid: Vector3) -> Dictionary:
	var wide: float = maxf(5.0, s.r) if s.g.has("stormeye") else s.r + 2.0 if s.g.has("singularity") else s.r
	var far := 5.0 if s.g.has("stormeye") else 3.0
	var out := s.duplicate()
	for x in foes_of(u):
		if Arena.flat(x.position, mid) <= wide and not immune(x, "push"):
			_push(mid, x, -far, u)
	if s.id == "grasp": # 已經拉過了
		out.push = 0.0
		out.pulled = true
	return out


## 對自己的效果：疾走、激增、能量、召喚、淨化
func _self_effects(u: Unit, s: Dictionary, t: Unit) -> void:
	if s.has("dash"):
		u.move += u.speed
	if s.has("surge"):
		if t and t != u:
			t.debt["action"] = t.debt.get("action", 0) + 1
			pop(t, "下回合動作 +1", Color("ffd24a"))
		else:
			u.action += 1
		if u.perk("allout"):
			u.bonus += 1
	if s.has("gain"):
		_refuel(u, s.gain * (2 if s.has("item") and u.perk("alchemist") else 1))
	if s.has("summon"):
		_summon(u, s.summon[0], s.summon[1], s.g)
	if s.has("cleanse"):
		_cure(u, 99)


func _refuel(u: Unit, amount: int) -> void:
	if amount > 0 and u.sp < u.max_sp:
		u.sp = mini(u.max_sp, u.sp + amount)
		pop(u, "能量 +%d" % amount, Color("8fc7ff"))


func _cure(x: Unit, count: int) -> void:
	for k in x.ills().slice(0, count):
		x.status.erase(k)
		pop(x, "解除" + Data.STATUS[k].name, Color("bff0ff"))
	x.refresh_pose()


func _shield(x: Unit, amount: int) -> void:
	if amount > x.temp:
		x.temp = amount
		pop(x, "護盾 %d" % x.temp, Color("9fd0ff"))


## 累加的護盾（每打中一人加一點那種），最多到三成生命
func _pad(x: Unit, amount: int) -> void:
	_shield(x, mini(x.temp + amount, maxi(x.temp, x.max_hp * 3 / 10)))


## 以 by 為主的小爆炸，只傷敵人
func _burst(at: Vector3, r: float, n: int, by: Unit, why: String, color: Color) -> void:
	if fx:
		fx.ring(at, r, color)
		fx.burst(at + Vector3.UP * 0.6, color, {"n": 50, "speed": 6.0, "size": 0.3})
	for y in foes_of(by):
		if Arena.flat(y.position, at) <= r and absf(y.position.y - at.y) < 3.0:
			hurt(y, dice(n, 6) + by.lvl, by, why)


## 沿著走過的路留下地面效果，終點附近不留
func _wake(u: Unit, from: Vector3, to: Vector3, id: String) -> void:
	var far := Arena.flat(from, to)
	var at := 0.0
	while at < far - 1.6:
		add_surface(id, from.lerp(to, at / far), 1.0, 2, u.team, {"by": u})
		at += 1.8


## 打完主目標之後，形態與戰場寶石對其他人的效果
func _shapes(u: Unit, s: Dictionary, t: Unit, p: Vector3, origin: Vector3, hits: Array) -> void:
	var g: Dictionary = s.g
	var side := s.duplicate() # 打到別人的那幾下，不再觸發主目標才有的效果
	side.g = {}
	for k in g:
		if not k in ["chain", "spray", "swap", "unison", "tug", "whistle", "hop"]:
			side.g[k] = true
	if g.has("spray") and s.tgt == "foe":
		var pool := foes_of(u).filter(func(x): return x != t and check(u, side, x, x.position, origin) == "")
		pool.sort_custom(func(a, b): return Arena.flat(a.position, p) < Arena.flat(b.position, p))
		for x in pool.slice(0, 2):
			await _extra_hit(u, side, x, origin, 1.0, u.position)
	if g.has("chain") and t:
		var last := t
		var hit := [t]
		var k := 1.0
		for i in 2:
			var pool := foes_of(u).filter(func(x): return not hit.has(x) and Arena.flat(x.position, last.position) <= 5.0)
			if pool.is_empty():
				break
			var x: Unit = pool.reduce(func(a, b): return a if Arena.flat(a.position, last.position) <= Arena.flat(b.position, last.position) else b)
			k *= 0.7
			await _extra_hit(u, side, x, origin, k, last.position)
			hit.append(x)
			last = x
	if g.has("rain"):
		var pool := foes_of(u).filter(func(x): return not hits.has(x) and not x.has("hidden") and check(u, side, x, x.position, origin) == "")
		pool.sort_custom(func(a, b): return Arena.flat(a.position, p) < Arena.flat(b.position, p))
		for x in pool.slice(0, 2):
			var at: Vector3 = x.position
			if fx:
				await fx.cast(u, s, null, at, [x])
			for y in affected(u, s, null, at, origin):
				if y.alive():
					_apply(u, side, y, at)
			await pause(0.15)
	if g.has("healchain") and t:
		var hurt_ones := mates(u).filter(func(x): return x != t and x.hp < x.max_hp and Arena.flat(x.position, t.position) <= 8.0)
		hurt_ones.sort_custom(func(a, b): return a.hp * b.max_hp < b.hp * a.max_hp)
		var k := 1.0
		for x in hurt_ones.slice(0, 2):
			k *= 0.7
			_apply(u, _weaker(side, k), x, origin)
	if (g.has("share") or g.has("bond")) and t and s.tgt == "ally":
		for x in mates(u):
			if x != t and ((g.has("share") and Arena.flat(x.position, t.position) <= 3.0) or (g.has("bond") and x == u)):
				var half := _weaker(side, 0.5)
				if s.has("fx"):
					half.fx = [s.fx[0], maxi(1, s.fx[1] - 1)]
				_apply(u, half, x, origin)
	if g.has("unison") and t and t.alive():
		for x in mates(u):
			if x != u and t.alive() and Arena.flat(x.position, t.position) <= Data.MELEE + 0.6:
				await _basic(x, t, 0.5)
	if g.has("qiguard"):
		var lane := s.duplicate()
		lane.erase("foes")
		for x in affected(u, lane, t, p, origin):
			if x.team == u.team and not x.prop:
				_shield(x, 6 + u.lvl)
	if g.has("maw"):
		for x in hits:
			if x.alive() and Arena.flat(x.position, p) <= 1.8:
				afflict(x, "rooted", 1, u)


func _weaker(s: Dictionary, k: float) -> Dictionary:
	var out := s.duplicate()
	out.scale *= k
	return out


func _extra_hit(u: Unit, s: Dictionary, x: Unit, origin: Vector3, k: float, from: Vector3) -> void:
	if fx:
		fx.arc(from + Vector3.UP, x.position + Vector3.UP * x.size, Data.ELEMS[s.elem].color)
	var one := _weaker(s, k)
	for i in s.hits:
		if x.alive() and u.alive():
			_apply(u, one, x, origin)
	await pause(0.15)


## 「蜻蜓點水」：第二擊衝向附近另一名敵人；沒有就打原本的
func _skim(u: Unit, s: Dictionary, t: Unit) -> Unit:
	var pool := foes_of(u).filter(func(x): return x != t and not x.has("hidden") and check(u, s, x, x.position, u.position) == "")
	if pool.is_empty():
		return t
	var x: Unit = pool.reduce(func(a, b): return a if Arena.flat(a.position, u.position) <= Arena.flat(b.position, u.position) else b)
	if Arena.flat(x.position, u.position) > Data.MELEE:
		await _dash_to(u, s, x)
	return x


## 「指揮哨」：同伴撲向最近的敵人各咬一口
func _whistle(u: Unit) -> void:
	for x: Unit in units.filter(func(y): return y.owner_unit == u and y.alive() and not y.prop):
		var foes := foes_of(x).filter(func(y): return not y.has("hidden"))
		if foes.is_empty():
			return
		var y: Unit = foes.reduce(func(a, b): return a if Arena.flat(a.position, x.position) <= Arena.flat(b.position, x.position) else b)
		var gap := Arena.flat(x.position, y.position)
		if gap > x.atk[2] and gap <= x.speed + x.atk[2]:
			await _dash_to(x, Data.resolve(x, Data.attack(x), "attack"), y)
		await _basic(x, y)


func _hop(u: Unit, p: Vector3) -> void:
	var from := u.position
	var way := (from - p) * Vector3(1, 0, 1)
	if way.length() < 0.1:
		return
	var to := arena.shove(from, way.normalized(), 4.0, others(u))
	if fx:
		await fx.dash(u, to, Data.resolve(u, Data.attack(u), "attack"))
	u.position = to
	u.face(p)
	_land(u, from)
	grab(u)


## 招式留下的地面效果
func _leave(u: Unit, s: Dictionary, mid: Vector3, origin: Vector3, p: Vector3) -> void:
	var list: Array = ([s.surf] if s.has("surf") else []) + s.get("surfs", [])
	for one in list:
		var more := {"by": u}
		if s.g and s.has("surf") and one == s.surf:
			for o in [["livefog", "drift"], ["wildfire", "grow"], ["flint", "flint"]]:
				if s.g.has(o[0]):
					more[o[1]] = true
			if s.g.has("walker"):
				more.walker = u
		if s.has("line"):
			for k in 3:
				add_surface(one[0], origin + (line_end(s, origin, p) - origin) * (0.3 + 0.3 * k), maxf(1.0, s.line), one[1], u.team, more)
		else:
			add_surface(one[0], mid, clampf(s.r, 1.0, 6.0), one[1], u.team, more)
	if s.elem == "fire" and s.tgt == "ground" and list.is_empty():
		ignite(p, s.r)


# ---------- 場上的寶石 ----------

func _drop_gem(id: String) -> void:
	var at := arena.nearest_free(Vector3(rng.randf_range(-3.0, 3.0), 0, rng.randf_range(-2.0, 1.0)), others(null))
	gem_at = {"id": id, "pos": at, "node": fx.gem(at, Gems.KINDS[Gems.GEMS[id].kind].color) if fx else null}


## 我方踩到就撿起來，不花動作
func grab(u: Unit) -> void:
	if gem_at.is_empty() or u.team != 0 or Arena.flat(u.position, gem_at.pos) > 1.0:
		return
	found.append(gem_at.id)
	say("[color=#ffd873]%s 撿到寶石「%s」！[/color]" % [u.title, Gems.GEMS[gem_at.id].name])
	pop(u, "寶石．" + Gems.GEMS[gem_at.id].name, Color("ffd873"), true)
	if gem_at.node:
		gem_at.node.queue_free()
		Sound.play("level")
	gem_at = {}


## 召喚寶石的加成
func _gift(u: Unit, x: Unit, gift: Dictionary) -> void:
	var hp := 1.0
	for o in [["swarm", -0.35, -0.35], ["giant", 0.6, 0.4], ["feral", 0.0, 0.4], ["corpse", -0.15, 0.0], ["recall", -0.15, 0.0], ["undyingsoul", 0.0, -0.15]]:
		if gift.has(o[0]):
			hp += o[1]
			x.might += o[2]
	if x.cls == "packwolf" and u.perk("wolfpack"):
		hp -= 0.3
	if gift.has("giant"):
		x.size *= 1.35
		x.scale = Vector3.ONE * x.size
	if gift.has("feral"):
		x.speed += 3.0
	if gift.has("undyingsoul"):
		x.perks.append("phoenix")
	x.gift = gift
	x.max_hp = maxi(1, roundi(x.max_hp * maxf(0.3, hp)))
	x.refill()


func _summon(u: Unit, id: String, count: int, gift := {}) -> void:
	if u.perk("alpha"):
		count = maxi(0, count + 1 - minions(u))
	for i in count:
		if units.size() > 24:
			return
		var x := Unit.make(id, Data.ENEMIES[id], u.team)
		x.owner_unit = u
		if u.team == 1:
			x.scale_to(round_no, hard)
		else:
			x.scale_with(u)
			_gift(u, x, gift)
		var side := Vector3(1.4 if i % 2 == 0 else -1.4, 0, -0.6).rotated(Vector3.UP, u.rotation.y)
		var at := arena.nearest_free(arena.grounded(u.position + side), others(x))
		_place(x, at)
		x.rotation.y = u.rotation.y
		order.insert(order.find(u) + 1, x)
		if fx:
			fx.summon(at, x)
		say("　%s 出現在場上" % x.title)
		if gift.has("callout"):
			for y in foes_of(x):
				if Arena.flat(y.position, at) <= 5.0:
					afflict(y, "taunt", 2, x)
	if hud:
		hud.rebuild()


## 對一個目標結算一次。回傳有沒有生效（命中、豁免失敗或必定生效）
func _apply(u: Unit, s: Dictionary, x: Unit, origin: Vector3) -> bool:
	var g: Dictionary = s.g
	var stand: Vector3 = s.get("from", u.position)
	var crit := false
	var saved := false
	var adv := 0
	var melee := not is_ranged(s) and s.has("weapon")
	var braced := x.temp > 0 or x.has("guard")
	if s.kind == "hit":
		var o := odds(u, s, x, stand)
		adv = o.adv
		var r := d(20)
		if adv != 0:
			var r2 := d(20)
			r = maxi(r, r2) if adv > 0 else mini(r, r2)
		crit = r >= crit_at(u, x) - (2 if g.has("deadly") else 0)
		var miss: bool = r == 1 or (not crit and r + o.to_hit < o.armor)
		if hud:
			hud.settle(x, r, "%d%+d 對 %d" % [r, o.to_hit, o.armor], -1 if miss else int(crit), Marks.TEAM[u.team])
		if miss:
			say("　擲出 %d%+d，對上防禦 %d：未命中" % [r, o.to_hit, o.armor])
			pop(x, "未命中", Color("c4c0b8"))
			if fx:
				fx.miss(x)
			if g.has("graze"):
				hurt(x, maxi(1, int(expected(u, s, x, stand) / s.hits * 0.4)), u, "擦傷", elem_on(s, x))
			if melee and u.team != x.team:
				_answer(x, u, braced)
				if x.perk("redirect") and x.used.get("redirect", 0) < 2 and u.alive():
					x.used["redirect"] = x.used.get("redirect", 0) + 1
					afflict(u, "prone", 1, x)
				if x.perk("riposte") and x.reaction and x.alive() and not x.has("stun") and Arena.flat(u.position, x.position) <= 2.6:
					x.reaction = false
					pop(x, "還擊", Color("ffb86b"))
					x.face(u.position)
					_apply(x, Data.resolve(x, Data.attack(x), "attack"), u, x.position)
			return false
		say("　擲出 %d%+d，對上防禦 %d：%s" % [r, o.to_hit, o.armor, "[color=#ffd24a]重擊！[/color]" if crit else "命中"])
	elif s.kind == "save":
		var r := d(20)
		if g.has("fate"):
			r = mini(r, d(20))
		var plus := guts(u, x)
		saved = r + plus >= u.dc()
		if hud:
			hud.settle(x, r, "豁免 %d%+d 對 %d" % [r, plus, u.dc()], 0 if saved else -1, Marks.TEAM[x.team])
		say("　%s 豁免 %d%+d，難度 %d：%s" % [x.title, r, plus, u.dc(), "成功" if saved else "失敗"])
		if saved and s.n == 0:
			pop(x, "抵抗", Color("c4c0b8"))
	var had := x.status.duplicate() # 出手當下的狀態
	if s.has("heal"):
		_heal(u, s, x)
	elif s.n > 0:
		_strike(u, s, x, stand, crit, saved, adv, had)
	if melee and u.team != x.team:
		_answer(x, u, braced)
		_sting(x, u)
	if saved or not x.alive():
		return not saved
	if s.has("temp") and (x == u or x.team == u.team):
		var more: int = 2 * hits_of(u, s) if g.has("choir") else 0
		_shield(x, int((s.temp + more + u.lvl * 2) * power(u, s, x, stand)))
	elif s.has("temp"):
		_shield(u, int((s.temp + u.lvl * 2) * (power(u, s, x, stand) if s.n == 0 else s.scale)))
	if s.has("fx") and not g.has("standard"): # 戰旗的效果由 _zones 給，走出去就沒了
		_state(u, s, x, s.fx, had)
	for one in s.get("add", []):
		_state(u, s, x, one, had)
	if x.team == u.team and x.alive():
		_support(u, s, x)
	_talents(u, s, x, had)
	if s.push != 0.0 and not immune(x, "push"):
		_push(origin, x, s.push, u, g.has("ram"))
	if g and x.alive():
		if g.has("tug") and not immune(x, "push"):
			_push(stand, x, -4.0, u)
		if g.has("swap") and not x.boss and not s.has("from") and x.team != 2 and not immune(x, "push"):
			var mine := u.position
			u.position = x.position
			x.position = mine
			_land(x, u.position)
			grab(u)
		if g.has("reap") and s.tgt == "foe" and not x.boss and x.hp * 5 < x.max_hp and x.team != 2:
			x.status.erase("endure")
			hurt(x, x.hp + x.temp, u, "收命", s.elem, true)
			_felled(u, s, x)
	return true


## 範圍內有幾名隊友，「合唱」用
func hits_of(u: Unit, s: Dictionary) -> int:
	return mates(u).filter(func(x): return Arena.flat(x.position, s.get("from", u.position)) <= s.r).size()


func _heal(u: Unit, s: Dictionary, x: Unit) -> void:
	var g: Dictionary = s.g
	var k: float = s.pow
	if g.has("triage"):
		k += 0.5 if not x.alive() or x.hp * 10 < x.max_hp * 3 else -0.2
	var amount := int((dice(s.n, s.d) + (0 if s.has("raw") else u.lvl + x.max_hp / 10)) * maxf(Gems.FLOOR, 1.0 + k) * s.scale)
	if s.has("item") and u.perk("alchemist"):
		amount *= 2
	if not s.has("item"):
		amount += u.cure
	if x.perk("debt"):
		amount /= 2
	if g.has("slowheal"):
		if x.alive():
			x.hot = [maxi(1, amount / 3), 3]
			pop(x, "緩釋治療", Color("8df0a0"))
	else:
		var room := x.max_hp - x.hp
		mend(x, amount, u)
		if g.has("overflow") and amount > room and x.alive():
			_shield(x, amount - room)
		elif u.perk("overflow") and not s.has("item") and amount > room and x.alive():
			_shield(x, mini(20, amount - room))
	if u.perk("grace") and not s.has("item"):
		_shield(x, 6 + u.lvl)
	if u.perk("clarity") and x != u and x.alive():
		_cure(x, 1)


func _strike(u: Unit, s: Dictionary, x: Unit, stand: Vector3, crit: bool, saved: bool, adv: int, had: Dictionary) -> void:
	var g: Dictionary = s.g
	var parts := _damage_parts(u, s, x, stand)
	var twice := 2 if crit else 1
	var sum: float = _roll(s.n * twice, s.d, g.has("explode")) + parts.flat + (u.crit if crit else 0)
	for e in parts.extra:
		sum += dice(e[0] * twice, e[1])
	if can_sneak(u, s, x, adv):
		u.used["sneak"] = true
		sum += dice((u.sneak + u.lvl / 2) * twice, 6)
		say("　[color=#c9a4ff]偷襲！[/color]")
		if u.perk("hitrun"):
			u.used["hitrun"] = true
	sum *= parts.mult
	if saved:
		sum *= 0.5
	var elem := elem_on(s, x)
	if fx:
		fx.impact(x, elem, crit)
		if crit:
			arena.uproar()
	var acts := u.action
	var dealt := hurt(x, int(sum), u, "重擊" if crit else "", elem, g.has("pure"))
	if crit and u.perk("storm"):
		_arc(u, x)
	if s.has("weapon"):
		u.used.erase("walked")
	if s.has("drain"):
		mend(u, dealt / 2, u)
	if s.has("sweep"):
		_sweep(u, x, s, int(dealt * s.get("share", 0.5)))
	if u.perk("split") and s.has("weapon") and is_ranged(s):
		_split(u, x, s, dealt / 2)
	if s.has("weapon") and dealt > 0 and u.alive():
		var back := u.leech + (2 if u.perk("flow") else 0)
		if back > 0:
			u.hp = mini(u.max_hp, u.hp + back)
		if x.perk("thorns") and not is_ranged(s):
			hurt(u, 5 + x.lvl, null, "荊棘")
		if u.perk("judgement"):
			_tithe(u, dealt / 3, 5.0)
		if u.perk("dragonstep") and u == active:
			u.move += 3
		if u.perk("shockfist") and (had.has("stun") or had.has("prone")) and dealt > 1:
			for y in foes_of(u):
				if y != x and Arena.flat(y.position, x.position) <= 3.0:
					hurt(y, dealt / 2, u, "震波", elem)
		if x.alive():
			_on_hit(u, x)
		if u.perk("holywar"):
			_tithe(u, dealt * 3 / 10)
		if u.gift.has("jinx") and u.owner_unit and x.alive():
			afflict(x, "hex", 1, u.owner_unit)
		if u.perk("cloudstep"):
			var first = u.used.get_or_add("struck", x)
			if first != x and not u.used.has("cloudstep"):
				u.used["cloudstep"] = true
				u.action += 1
				pop(u, "踏雲連舞：動作 +1", Color("ffd24a"))
	elif u.gift.has("jinx") and dealt > 0 and u.owner_unit and x.alive():
		afflict(x, "hex", 1, u.owner_unit)
	# 屬性與天賦
	var burst: bool = elem == "fire" and s.r > 0 and had.has("burn") and u.perk("combust")
	if burst:
		x.status.erase("burn")
		say("　[color=#ff9a4a]%s 身上的火炸開了！[/color]" % x.title)
		_burst(x.position, 2.0, 2, u, "引爆", Data.ELEMS.fire.color)
	if x.alive() and elem == "fire" and u.perk("pyro") and not burst:
		afflict(x, "burn", 2, u)
	if x.alive() and elem == "cold" and had.has("slow") and u.perk("absolute") and not x.boss and x.used.get("battle_absolute", 0) < 2:
		x.used["battle_absolute"] = x.used.get("battle_absolute", 0) + 1
		afflict(x, "rooted", 1, u)
	if x.alive() and u.perk("chill"):
		afflict(x, "slow", 1, u)
	if x.alive() and had.has("slow") and not x.boss and u.perk("shatter"):
		afflict(x, "rooted", 1, u)
	if elem == "bolt":
		if u.perk("numb"):
			x.reaction = false
		if u.perk("chainbolt") and not u.used.has("jumped") and s.id != "attack":
			u.used["jumped"] = true
			_leap_to(u, x, 7.0, dealt / 2, "bolt", "連鎖閃電")
	if u.perk("maelstrom") and (s.r > 0 or s.has("line")) and x.team != u.team:
		u.used["maelstrom"] = u.used.get("maelstrom", 0) + 1
		if u.used.maelstrom == 3:
			_refuel(u, 1)
			u.bonus += 1
			pop(u, "風暴眼：附贈動作 +1", Color("ffd24a"))
	if u.perk("shieldspin") and (s.r > 0 or s.has("line")) and x.team != u.team:
		_pad(u, 3)
	if s.id == "bloodcut" and u.perk("drinkblood") and u.hp * 2 < u.max_hp:
		mend(u, dealt * 3 / 10, u)
	if s.id == "palm" and u.perk("through"):
		_beyond(u, x, stand, 4.0, dealt / 2, elem, "隔山打牛")
	if crit:
		for k in u.sockets:
			if u.sockets[k].has("critcast") and k != s.id and not u.used.has("crit_" + k) and x.team != u.team:
				u.used["crit_" + k] = true
				_react.append({"kind": "cast", "who": u, "id": k, "at": x})
	if g:
		_gem_hit(u, s, x, stand, dealt, crit, elem)
	if not x.alive():
		if s.has("weapon") and u.perk("vanish") and not u.used.has("vanish") and x.team == 1 - u.team:
			u.used["vanish"] = true
			u.used["vanish_now"] = true
		if s.id == "execute" and u.perk("headsman") and u.used.get("headsman", 0) < 2 and x.team == 1 - u.team:
			u.used["headsman"] = u.used.get("headsman", 0) + 1
			u.action += int(u.action == acts and s.cost == "a") # 「收割」已經給過就不再給
			_refuel(u, s.sp)
			pop(u, "連環處決", Color("ffd24a"))
		_felled(u, s, x)


## 擲傷害骰。explode：擲出最大值再擲一顆
func _roll(n: int, sides: int, explode: bool) -> int:
	if not explode:
		return dice(n, sides)
	var sum := 0
	var left := n
	var cap := n * 6 # 運氣再好也有盡頭
	while left > 0 and cap > 0:
		left -= 1
		cap -= 1
		var r := d(sides)
		sum += r
		if r == sides:
			left += 1
	return sum


## 命中造成傷害後的寶石效果
func _gem_hit(u: Unit, s: Dictionary, x: Unit, stand: Vector3, dealt: int, crit: bool, elem: String) -> void:
	var g: Dictionary = s.g
	if dealt <= 0:
		return
	if g.has("fork"):
		var near := foes_of(u).filter(func(y): return y != x and Arena.flat(y.position, x.position) <= 5.0)
		near.sort_custom(func(a, b): return Arena.flat(a.position, x.position) < Arena.flat(b.position, x.position))
		for y in near.slice(0, 2):
			if fx:
				fx.arc(x.position + Vector3.UP, y.position + Vector3.UP, Data.ELEMS[elem].color)
			hurt(y, dealt / 2, u, "分裂", elem)
	if g.has("thru"):
		_beyond(u, x, stand, 6.0, dealt * 6 / 10, elem, "貫穿")
	if g.has("tobolt"):
		_leap_to(u, x, 5.0, dealt * 3 / 10, "bolt", "雷引")
	if g.has("toholy"):
		_tithe(u, dealt * 15 / 100)
	if g.has("leech") and u.alive():
		mend(u, dealt / 5, u)
	if g.has("plate"):
		_pad(u, maxi(1, dealt / 5))
	if g.has("allin"):
		u.hp = maxi(1, u.hp - dealt / 5)
		pop(u, "孤注 -%d" % (dealt / 5), Color("ff7a66"))
	if g.has("react"):
		for k in ["burn", "slow", "poison"]:
			x.status.erase(k)
	if not x.alive():
		return
	if g.has("brand"):
		x.brand = elem
	if g.has("daze") and crit:
		afflict(x, "stun", 1, u)
	if g.has("sap") and x.sp > 0:
		x.sp -= 1
		pop(x, "能量 -1", Color("8fc7ff"))
	if g.has("strip"):
		x.temp = 0
		for k in x.status.keys():
			if not Data.STATUS[k].has("bad") and k != "enrage":
				x.status.erase(k)
				pop(x, "剝除" + Data.STATUS[k].name, Color("c4c0b8"))
				break


## 用這招擊倒敵人
func _felled(u: Unit, s: Dictionary, x: Unit) -> void:
	var g: Dictionary = s.g
	if x.alive() or x.team != 1 - u.team or g.is_empty():
		return
	_chase = x
	if g.has("refund") and not u.used.has("refund_" + s.id):
		u.used["refund_" + s.id] = true
		_refuel(u, 1)
	if g.has("bounty") and u.team == 0 and purse < 15:
		purse = mini(15, purse + 3)
		pop(u, "金幣 +3", Color("ffd873"))
	if g.has("souldrink"):
		u.souls[s.id] = u.souls.get(s.id, 0) + 1


## 跳到附近另一名敵人
func _leap_to(u: Unit, x: Unit, r: float, amount: int, elem: String, why: String) -> void:
	var near := foes_of(u).filter(func(y): return y != x and Arena.flat(y.position, x.position) <= r)
	if near.is_empty() or amount < 1:
		return
	var y: Unit = near.reduce(func(a, b): return a if Arena.flat(a.position, x.position) <= Arena.flat(b.position, x.position) else b)
	if fx:
		fx.arc(x.position + Vector3.UP * x.size, y.position + Vector3.UP * y.size, Data.ELEMS[elem].color)
	hurt(y, amount, u, why, elem)


## 目標身後直線上的敵人
func _beyond(u: Unit, x: Unit, from: Vector3, far: float, amount: int, elem: String, why: String) -> void:
	var way := ((x.position - from) * Vector3(1, 0, 1)).normalized()
	var a := x.position * Vector3(1, 0, 1)
	for y in foes_of(u):
		var at := y.position * Vector3(1, 0, 1)
		if y != x and way.dot(at - a) > 0 and Arena.flat(Geometry3D.get_closest_point_to_segment(at, a, a + way * far), at) <= 1.1:
			if fx:
				fx.impact(y, elem, false)
			hurt(y, maxi(1, amount), u, why, elem)


## 治療附近生命比例最低的隊友
func _tithe(u: Unit, amount: int, far := 8.0) -> void:
	var near := mates(u).filter(func(y): return y.hp < y.max_hp and Arena.flat(y.position, u.position) <= far)
	if near and amount > 0:
		mend(near.reduce(func(a, b): return a if a.hp * b.max_hp <= b.hp * a.max_hp else b), amount, u)


## 被近戰攻擊的人還手
func _answer(x: Unit, u: Unit, braced: bool) -> void:
	if not x.alive() or x.has("stun"):
		return
	if x.perk("ironwall") and braced and x.used.get("ironwall", 0) < 2:
		x.used["ironwall"] = x.used.get("ironwall", 0) + 1
		_react.append({"kind": "counter", "who": x, "at": u})
	for k in x.sockets:
		if x.sockets[k].has("riposte") and not x.used.has("riposte_" + k):
			x.used["riposte_" + k] = true
			_react.append({"kind": "cast", "who": x, "id": k, "at": u, "free": false})


## 近戰命中受保護的人會反傷
func _sting(x: Unit, u: Unit) -> void:
	if x.has("barbs") and u.alive():
		hurt(u, x.barb, x, "荊棘護罩")
	var by: Unit = x.giver.get("guard")
	if x.has("guard") and by and by.perk("backlash") and u.alive():
		hurt(u, 4 + by.lvl, by, "聖光反噬", "holy")


const DEEPER := {"slow": "rooted", "fear": "rout"}

## 附加狀態，加上「深化」「傳染」
func _state(u: Unit, s: Dictionary, x: Unit, one: Array, had: Dictionary) -> void:
	var id: String = one[0]
	var turns: int = one[1]
	if s.g.has("deepen") and had.has(id):
		if DEEPER.has(id) and not x.boss:
			id = DEEPER[id]
			turns = 1
		elif id == "poison":
			x.virulent = true
		else:
			turns = mini(6, turns + had[id])
	afflict(x, id, turns, u)
	if s.g.has("noescape"):
		u.used["battle_noescape"] = true
	if s.g.has("spread") and x.team != u.team:
		var near := foes_of(u).filter(func(y): return y != x and not y.has(id) and Arena.flat(y.position, x.position) <= 3.0)
		if near:
			afflict(near[0], id, turns, u)


## 對隊友的招式附帶的好處
func _support(u: Unit, s: Dictionary, x: Unit) -> void:
	if s.has("purge"):
		_cure(x, 9)
	if s.id == "bless" and u.perk("clarity"):
		_cure(x, 1)
	var g: Dictionary = s.g
	if g.is_empty():
		return
	if g.has("purify"):
		_cure(x, 1)
	if g.has("inspire") and not s.has("foes"):
		afflict(x, "zest", 2, u)
	if g.has("hasten"):
		afflict(x, "quick", 1, u)
	if g.has("spoils"):
		x.patron = u
	if g.has("shieldburst"):
		x.fuse = u
	if g.has("thornveil"):
		x.barb = 4 + u.lvl
		afflict(x, "barbs", maxi(2, s.fx[1] if s.has("fx") else 2), u)
	if g.has("fort"):
		x.forted = true
	if g.has("oath") and x != u:
		x.used["battle_oath"] = true


## 天賦附在特定招式上的效果
func _talents(u: Unit, s: Dictionary, x: Unit, had: Dictionary) -> void:
	var foe := x.team != u.team
	if s.g.has("morale") and foe:
		u.fury = mini(5, u.fury + 1) if u.has("fervor") else 1
		afflict(u, "fervor", 3, null)
	if s.g.has("followup") and foe and not s.has("extra"):
		_react.append({"kind": "basic", "who": u, "at": x})
	if foe and u.perk("suppress") and s.n > 0 and (s.r > 0 or s.has("line")):
		afflict(x, "slow", 1, u)
	match s.id:
		"roar":
			if u.perk("panicroar") and not x.boss:
				afflict(x, "rout", 1, u)
		"fan":
			if u.perk("forged"):
				_on_hit(u, x)
		"rupture":
			if u.perk("plague") and had.has("poison"):
				for y in foes_of(u):
					if y != x and Arena.flat(y.position, x.position) <= 4.0:
						afflict(y, "poison", 2, u)
		"snare":
			if u.perk("quicksand"):
				add_surface("mire", x.position, 2.5, 2, u.team, {"by": u})
		"grasp":
			if u.perk("sticky"):
				afflict(x, "slow", 1, u)
		"dread":
			if u.perk("panicspread"):
				for y in foes_of(u):
					if y != x and Arena.flat(y.position, x.position) <= 4.0 and d(20) + guts(u, y) < u.dc():
						afflict(y, "fear", s.fx[1], u)


## 連擊的橫掃：自己身邊、除了目標以外的敵人
func _sweep(u: Unit, x: Unit, s: Dictionary, amount: int) -> void:
	for y in foes_of(u).filter(func(z): return z != x and Arena.flat(z.position, u.position) <= s.sweep):
		if fx:
			fx.impact(y, s.elem, false)
		hurt(y, amount, u, "橫掃", s.elem)


## 詞綴「分裂」：波及目標旁邊最近的另一人
func _split(u: Unit, x: Unit, s: Dictionary, amount: int) -> void:
	var near := foes_of(u).filter(func(y): return y != x and Arena.flat(y.position, x.position) <= 5.0)
	if near.is_empty():
		return
	var y: Unit = near.reduce(func(a, b): return a if Arena.flat(a.position, x.position) <= Arena.flat(b.position, x.position) else b)
	if fx:
		fx.impact(y, s.elem, false)
	hurt(y, amount, u, "分裂箭", s.elem)


## 祝福「雷神之怒」：重擊的閃電跳向最近的另一個敵人
func _arc(u: Unit, x: Unit) -> void:
	var near := foes_of(u).filter(func(y): return y != x and Arena.flat(y.position, x.position) < 7.0)
	if near.is_empty():
		return
	var y: Unit = near.reduce(func(a, b): return a if Arena.flat(a.position, x.position) < Arena.flat(b.position, x.position) else b)
	if fx:
		fx.arc(x.position + Vector3.UP * x.size, y.position + Vector3.UP * y.size, Data.ELEMS.bolt.color)
		fx.impact(y, "bolt", false)
	hurt(y, dice(2, 6) + u.lvl, u, "雷神之怒", "bolt")


func _on_hit(u: Unit, x: Unit) -> void:
	if u.perk("toxic"):
		afflict(x, "poison", 2, u)
	if u.perk("ember"):
		afflict(x, "burn", 2, u)
	if u.perk("frost"):
		afflict(x, "slow", 1, u)
	if u.perk("firebrand"):
		add_surface("fire", x.position, 1.0, 2, u.team)
	if u.perk("thief") and x.team == 0 and x.owner_unit == null and u.get_meta("loot", 0) < 12:
		u.set_meta("loot", u.get_meta("loot", 0) + 4)
		purse -= 4
		pop(x, "金幣 -4", Color("ffd24a"))
	if u.perk("manaburn") and x.sp > 0:
		x.sp -= 1
		pop(x, "能量 -1", Color("8fc7ff"))


func afflict(x: Unit, id: String, turns: int, by: Unit) -> void:
	if immune(x, id):
		if by:
			pop(x, "免疫", Color("c4c0b8"))
		return
	if id == "stun" and x.boss: # 首領只會被拖慢
		id = "slow"
	if by:
		x.giver[id] = by
	else:
		x.giver.erase(id)
	var fresh := not x.has(id)
	x.status[id] = maxi(turns, x.status.get(id, 0))
	if id == "taunt":
		x.taunter = by
	if id in ["prone", "stun"]:
		x.refresh_pose()
	if fresh:
		pop(x, Data.STATUS[id].name, Color("ff9f7a") if Data.STATUS[id].has("bad") else Color("9fe6a8"))
		if fx:
			fx.status(x, id)
		if by and by.team != x.team:
			if id == "prone" and by.perk("trample"):
				hurt(x, dice(2, 6) + by.lvl, by, "碾骨")
			if id == "rooted" and by.perk("netmaster") and not x.boss:
				var near := foes_of(by).filter(func(y): return y != x and not y.boss and not y.has("rooted") and Arena.flat(y.position, x.position) <= 3.0)
				if near:
					afflict(near[0], "rooted", 1, null)


func mend(x: Unit, amount: int, by: Unit) -> void:
	var up := not x.alive()
	if foes_of(x).any(func(y): return y.perk("blight") and Arena.flat(y.position, x.position) <= 5.0):
		amount = maxi(1, amount / 2)
	if x.perk("barren"):
		amount = maxi(1, amount / 2)
	amount = mini(maxi(0, amount), x.max_hp - x.hp)
	if amount <= 0:
		return
	if up: # 倒下期間位置可能被別人站住
		x.position = arena.nearest_free(x.position, others(x))
	x.hp += amount
	x.refresh_pose()
	if by:
		by.tally.heal += amount
	say("　%s 恢復 %d 生命%s" % [x.title, amount, "，重新站起！" if up else ""])
	pop(x, "+%d" % amount, Color("8df0a0"))
	if fx:
		fx.heal(x)


## ram 是寶石「重撞」：撞到東西會受傷倒地
func _push(origin: Vector3, x: Unit, dist: float, by: Unit, ram := false) -> void:
	var dir := x.position - origin
	dir.y = 0
	if dir.length() < 0.05:
		return
	if dist < 0: # 拉近，不越過中心
		dist = minf(-dist, dir.length() - 0.3)
		dir = -dir
	if x.boss:
		dist *= 0.5
	if dist < 0.25:
		return
	var from := x.position
	var to := arena.shove(from, dir.normalized(), dist, others(x))
	x.position = to
	if fx:
		fx.slide(x, from)
	if by.perk("maw") and by.team != x.team and x.alive() and Arena.flat(x.position, origin) < Arena.flat(from, origin):
		hurt(x, int(3 * Arena.flat(from, to)), by, "深喉", "dark")
	if Arena.flat(from, to) < dist - 0.7 and x.alive():
		var other: Array = units.filter(func(y): return y != x and y.team == x.team and x.team != by.team and y.alive() and Arena.flat(y.position, to) < 1.7) if by.perk("pinball") else []
		if by.perk("crusher") or ram or other:
			say("　%s 撞上%s！" % [x.title, "同伴" if other else "障礙"])
			hurt(x, dice(2, 6) * (1 + int(by.perk("crusher") and ram)) + by.lvl, by, "撞擊")
			if ram or other:
				afflict(x, "prone", 1, by)
		if other:
			hurt(other[0], dice(2, 6) + by.lvl, by, "撞擊")
			if other[0].alive():
				afflict(other[0], "prone", 1, by)
	if by.perk("landslide"):
		for y in foes_of(by):
			if y != x and Arena.flat(y.position, to) <= 2.2:
				hurt(y, dice(2, 6) + by.lvl, by, "撞擊")
	_land(x, from)


## 位移結束後：摔落與踏入地面效果
func _land(x: Unit, from: Vector3) -> void:
	if x.alive() and from.y - x.position.y > LEDGE and not x.perk("flying") and x != active:
		say("　%s 從高處摔落！" % x.title)
		hurt(x, dice(2, 6) + x.max_hp / 10, null, "摔落")
		if x.alive():
			afflict(x, "prone", 1, null)
	for sf in surfaces_at(x.position):
		if Arena.flat(sf.pos, from) > sf.r:
			_enter(x, sf, false)


## 回傳實際造成的傷害
func hurt(x: Unit, amount: int, by: Unit, why: String, elem := "phys", pure := false) -> int:
	if not x.alive():
		return 0
	var factor: float = 1.0 if pure else x.res.get(elem, 1.0)
	amount = int(resist(x, amount, elem, pure))
	if x.brand == elem:
		x.brand = ""
	if factor <= 0:
		pop(x, "免疫", Color("c4c0b8"))
		say("　%s 免疫%s傷害" % [x.title, Data.ELEMS[elem].name])
		return 0
	amount = maxi(1, amount)
	if amount > 1 and x.perk("soulchain"):
		var pets := units.filter(func(y): return y.owner_unit == x and y.alive())
		if pets:
			hurt(pets[0], amount / 2, by, "分擔", elem)
			amount -= amount / 2
	if why != "替身": # 有人替他承受一部分
		var friend: Unit = x.giver.get("guard") if x.has("guard") and x.used.has("battle_oath") else null
		var part := 0.5
		if friend == null or friend == x or not friend.alive():
			part = 0.3
			friend = null
			for y in units:
				if y.owner_unit == x and y.gift.has("bodyguard") and y.alive() and Arena.flat(y.position, x.position) <= 4.0:
					friend = y
		if friend and int(amount * part) > 0:
			var taken := int(amount * part)
			amount -= taken
			hurt(friend, taken, by, "替身", elem, true)
	var absorbed := mini(x.temp, amount)
	x.temp -= absorbed
	if absorbed > 0 and x.temp == 0 and x.fuse:
		var lit := x.fuse
		x.fuse = null
		_burst(x.position, 2.5, 2, lit, "爆盾", Data.ELEMS.phys.color)
	var before := x.hp
	x.hp = maxi(1 if x.has("undying") else 0, x.hp - (amount - absorbed))
	if x.hp <= 0 and x.has("bless") and not x.used.has("battle_intercede") and x.giver.get("bless") and x.giver.bless.perk("intercede"):
		x.used["battle_intercede"] = true
		x.status.erase("bless")
		x.hp = 1
		say("　[color=#ffe889]代禱救了 %s 一命！[/color]" % x.title)
		pop(x, "代禱", Color("ffe889"), true)
	if x.team != 2 and not x.prop:
		for y in units:
			if y != x and y.team == x.team:
				y.grudge = maxi(y.grudge, 1 if x.alive() else 2)
	var note := " 弱點！" if factor > 1 else (" 抗性" if factor < 1 else "")
	say("　%s 受到 %d %s傷害%s%s" % [x.title, amount, Data.ELEMS[elem].name, "（%s）" % why if why else "", note])
	pop(x, "%s%d%s" % [why + " " if why else "", amount, "!" if factor > 1 else ""], Data.ELEMS[elem].color if elem != "phys" else Color("ff7a66"), why == "重擊")
	if x.body:
		var push := Vector3.ZERO
		if by and by != x:
			push = x.basis.inverse() * (Vector3(x.position.x - by.position.x, 0, x.position.z - by.position.z).normalized() * (0.12 if x.boss else 0.32))
		x.body.flinch(push)
		x.body.hurt = x.hp * 3 <= x.max_hp
	x.tally.taken += before - x.hp
	if hud and x.team == 0 and before > x.hp:
		hud.sting(float(before - x.hp) / x.max_hp)
	if by and by != x:
		by.tally.dmg += amount
		if x.perk("martyr") and by.team != x.team and amount > 2:
			hurt(by, amount / 3, null, "反彈", elem)
	if x.alive():
		if x.boss and x.hp * 2 < x.max_hp and not x.has("enrage"):
			x.status["enrage"] = 1
			say("[color=#ff6b57]%s 陷入狂暴！[/color]" % x.title)
			banner.emit("%s 陷入狂暴" % x.title, Color("ff5a48"))
			if fx:
				fx.enrage(x)
		if x.hp * 10 < x.max_hp * 3 and x.sockets:
			for k in x.sockets:
				if x.sockets[k].has("brink") and not x.used.has("battle_brink_" + k):
					x.used["battle_brink_" + k] = true
					_react.append({"kind": "cast", "who": x, "id": k, "at": x})
		return amount
	_fall(x, by)
	if not x.alive():
		_judge(x, by, why)
	return amount


## 觀眾看到什麼就喝采什麼
func _judge(x: Unit, by: Unit, why: String) -> void:
	if x.owner_unit or x.team == 2:
		return
	if x.team == 0:
		_fallen = true
		return
	if by == null or by.team == 0 or why == "爆炸":
		if why in ["爆炸", "撞擊", "摔落", "火焰"]:
			feat("trick")
		elif why == "重擊":
			feat("finish")
	if active and active.team == 0:
		_spree += 1
		if _spree == 2:
			feat("chain")


func feat(id: String) -> void:
	if feats.has(id):
		return
	feats.append(id)
	say("[color=#ffd873]觀眾喝采：%s！[/color]" % Data.FEATS[id].name)
	if hud and not over:
		hud.praise(id)


## 最後一個指揮官倒下：憑本能的敵人慌了，依種類潰逃或發狂
func _panic() -> void:
	var crew := units.filter(func(y): return y.team == 1 and y.alive())
	if crew.any(func(y): return y.wits > 2):
		return
	for y in crew:
		if y.wits == 1:
			var id: String = Data.ENEMIES[y.cls].get("panic", "rout")
			say("　[color=#ffb347]%s%s！[/color]" % [y.title, "發狂了" if id == "rage" else "嚇得逃跑"])
			afflict(y, id, 2, null)


func _fall(x: Unit, by: Unit) -> void:
	if x.perk("phoenix") and not x.used.has("battle_phoenix"):
		x.used["battle_phoenix"] = true
		x.status.clear()
		x.hp = roundi(x.max_hp * 0.4)
		say("　[color=#ffb347]%s 浴火重生！[/color]" % x.title)
		pop(x, "浴火重生", Color("ffb347"), true)
		if fx:
			fx.heal(x)
		return
	if x.prop:
		x.temp = 0
		say("　%s被打壞了" % x.title)
		if fx:
			fx.death(x)
		return
	if x.team != 2:
		say("　[color=#ff6b57]%s 倒下了！[/color]" % x.title)
	if command and command.by == x:
		command = {}
		say("　[color=#8df0a0]%s倒下，敵人失去指揮！[/color]" % x.title)
		pop(x, "失去指揮", Color("8df0a0"), true)
	if x.perk("mitosis"): # 裂體與凋落都要在判定勝負之前
		_summon(x, "slimelet", 2)
	if x.has_meta("loot"):
		purse += x.get_meta("loot") + 4
		pop(x, "金幣 +%d" % (x.get_meta("loot") + 4), Color("ffd24a"))
		x.remove_meta("loot")
	if mod == "feud" and x.team == 1 and x.owner_unit == null:
		for y in units:
			if y != x and y.team == 1 and y.alive():
				y.dmg += 1
				pop(y, "血仇：傷害 +1", Color("ff7a66"))
	if x.perk("brood"):
		_summon(x, "skeleton", 1)
	if x.team == 1 and x.wits > 2 and winner() < 0:
		_panic()
	var had := x.status.duplicate()
	if x.has("hex") and x.giver.get("hex") and x.giver.hex.perk("contagion"):
		var near := units.filter(func(y): return y != x and y.team == x.team and y.alive() and Arena.flat(y.position, x.position) <= 6.0)
		near.sort_custom(func(a, b): return Arena.flat(a.position, x.position) < Arena.flat(b.position, x.position))
		for y in near.slice(0, 2):
			afflict(y, "hex", 2, x.giver.hex)
	x.status.clear()
	x.temp = 0
	x.refresh_pose()
	if by and by.team != x.team and x.team != 2:
		by.tally.kills += 1
		if by.perk("dreadful"):
			for y in foes_of(by):
				if Arena.flat(y.position, x.position) <= 5.0 and d(20) + guts(by, y) < by.dc():
					afflict(y, "fear", 2, by)
		if by.perk("reaper") and not by.used.has("reaper") and by == active:
			by.used["reaper"] = true
			by.action += 1
			pop(by, "收割：動作 +1", Color("ffd24a"))
		if is_instance_valid(by.patron) and by.patron.alive() and by.patron.used.get("battle_spoils", 0) < 2 and by.status.keys().any(func(k): return by.giver.get(k) == by.patron):
			by.patron.used["battle_spoils"] = by.patron.used.get("battle_spoils", 0) + 1
			_refuel(by.patron, 1)
	if x.owner_unit and x.owner_unit.alive():
		var boss := x.owner_unit
		if x.gift.has("corpse"):
			_burst(x.position, 3.0, 2, boss, "殘骸爆裂", Color("ff7a3a"))
		if x.gift.has("recall") and boss.used.get("battle_recall", 0) < 2:
			boss.used["battle_recall"] = boss.used.get("battle_recall", 0) + 1
			_refuel(boss, 1)
		if x.cls == "imp" and boss.perk("sacrifice"):
			_burst(x.position, 3.0, 3, boss, "獻祭", Data.ELEMS.dark.color)
			_refuel(boss, 1)
	if x.team == 1 and x.owner_unit == null and units.any(func(y): return y.perk("tide")):
		for y in units.filter(func(z): return z.alive() and z.perk("tide")):
			mend(y, y.max_hp / 10, null)
	if x.team != 2:
		for y in units:
			if y.alive() and y.team != x.team and y.perk("soulfeast") and y.sp < y.max_sp:
				y.sp += 1
	if x.team != 2:
		_last_gasp(x, had)
	if fx and (x.team != 0 or x.owner_unit):
		fx.death(x)
		if x.team == 1:
			arena.uproar()
	if fx and winner() >= 0:
		fx.finale(x)
	if x.perk("volatile"):
		_boom(x.position, BOOM_R, 3, by)


## 傳奇裝備：敵人帶著某種狀態倒下時的連鎖
func _last_gasp(x: Unit, had: Dictionary) -> void:
	var heirs := foes_of(x)
	if heirs.is_empty():
		return
	var near := foes_of(heirs[0])
	if had.has("poison") and heirs.any(func(y): return y.perk("epidemic")):
		for y in near:
			if Arena.flat(y.position, x.position) <= 5.0:
				afflict(y, "poison", 3, null)
	if had.has("hex"):
		for y in heirs.filter(func(z): return z.perk("whisper")):
			y.sp = mini(y.max_sp, y.sp + 1)
			if near:
				afflict(near.reduce(func(a, b): return a if Arena.flat(a.position, x.position) <= Arena.flat(b.position, x.position) else b), "hex", 3, y)
	if had.has("burn") and heirs.any(func(y): return y.perk("inferno")):
		add_surface("fire", x.position, 1.6, 2, heirs[0].team)
		_boom(x.position, 2.5, 2, null)


func ability_list(u: Unit) -> Array:
	var out := [Data.resolve(u, Data.attack(u), "attack")]
	for k in u.arts():
		out.append(Data.resolve(u, Data.SKILLS[k], k))
	for k in Data.COMMON:
		if (u.owner_unit or u.team == 1) and k != "shove":
			continue
		out.append(Data.resolve(u, Data.COMMON[k], k))
	if u.team == 0 and u.owner_unit == null and mod != "sober":
		for k in Data.ITEMS:
			if items.get(k, 0) > 0:
				var s := Data.resolve(u, Data.ITEMS[k], k)
				s.item = k
				if u.perk("bandolier") and not u.used.has("bandolier"):
					s.cost = ""
				out.append(s)
	if mod == "fog":
		for s in out:
			s.rng = minf(s.rng, 9.0)
	return out


## 裝了「聖罰」的治療也能指定敵人
func _either() -> bool:
	return selected.get("g", {}).has("judge")


# ---------- 玩家操作 ----------

func pick(s: Dictionary) -> void:
	if busy or afford(active, s) != "":
		if not busy:
			Sound.play("deny")
		return
	Sound.play("click")
	if s.tgt == "self" and s.r <= 0:
		_act({"path": PackedVector3Array(), "s": s, "t": active, "p": active.position})
	else:
		selected = {} if selected.get("id") == s.id else s
		_aim_key = []
		hud.rebuild()


func end_player_turn() -> void:
	if not busy:
		taught["end"] = true
		Sound.play("click")
		player_done.emit()


## 這個單位是不是由 AI 操作。召喚物跟著主人
func piloted(u: Unit) -> bool:
	return u.team != 0 or auto or (u.owner_unit if u.owner_unit else u).hosted


## 把這幾名鬥士交給 AI 或收回。正輪到他就馬上接手；收回則等他這次行動完
func set_hosted(who: Array, on: bool) -> void:
	for x: Unit in who:
		x.hosted = on
	Sound.play("click")
	if hud:
		hud._update_hosts()
	if not busy and piloted(active):
		player_done.emit()


func _act(a: Dictionary) -> void:
	busy = true
	aim = {}
	hud.rebuild()
	var u := active
	if a.path.size() > 1:
		taught["move"] = true
		await walk(u, a.path)
	if a.has("s"):
		taught["hit" if a.s.id == "attack" else "skill"] = true
	if a.has("s") and u.alive() and check(u, a.s, a.t, a.p, u.position) == "":
		await use(u, a.s, a.t, a.p)
	selected = {}
	_aim_key = []
	busy = false
	if not u.alive() or winner() >= 0 or piloted(u):
		player_done.emit()
	else:
		hud.rebuild()


func _process(dt: float) -> void:
	if fast:
		return
	_camera(dt / maxf(Engine.time_scale, 0.05)) # 鏡頭不跟著慢動作或戰鬥速度變
	if busy:
		return
	var hit := _mouse_hit()
	var t: Unit = hit.get("unit")
	var p: Vector3 = hit.get("p", Vector3.INF)
	var key := [t, p.snapped(Vector3.ONE * 0.1), selected.get("id"), active.position]
	# 鏡頭還在滑行、滑鼠沒動：敵人是自己滑走的，保留原本的目標，免得點攻擊變成走路
	var held: Unit = aim.get("t")
	if held and held != t and held.alive() and aim.has("s") and aim.s.id in ["attack", selected.get("id")] \
			and _focus.distance_to(cam_at) > 0.05 and mouse.distance_to(_aim_mouse) < 14:
		return
	if key != _aim_key:
		_aim_key = key
		_aim_mouse = mouse
		aim = _aim_at(t, p) if p.is_finite() else {}


func _mouse_hit() -> Dictionary:
	if get_viewport().gui_get_hovered_control() != null:
		return {}
	var near := _unit_near_mouse()
	if near:
		return {"unit": near, "p": near.position}
	var a := cam.project_ray_origin(mouse)
	var q := PhysicsRayQueryParameters3D.create(a, a + cam.project_ray_normal(mouse) * 200)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return {}
	if hit.collider.has_meta("unit"):
		var u: Unit = hit.collider.get_meta("unit")
		return {"unit": u, "p": u.position}
	return {"p": arena.grounded(hit.position)}


## 敵人常被柱子或隊友擋住，所以血條、名字和身體附近都算點到他。
func _unit_near_mouse() -> Unit:
	if selected.get("tgt") == "ground":
		return null
	var ally: bool = selected.get("tgt") == "ally"
	var best: Unit = null
	var gap := INF
	for x in units:
		if ((x.team == active.team) != ally and not (_either() and x.team == 1)) or (x.team != 0 and not x.alive()) or (ally and x.prop):
			continue
		var bar := hud.bar_at(x)
		var body_at := cam.unproject_position(x.position + Vector3.UP * 0.9 * x.size)
		var on_bar := x.team != 2 and Rect2(bar - Vector2(36, 24), Vector2(72, 48)).has_point(mouse)
		var g := minf(bar.distance_to(mouse), body_at.distance_to(mouse))
		if (on_bar or body_at.distance_to(mouse) < 24) and g < gap:
			gap = g
			best = x
	return best


## 預覽：會走哪條路、打到誰、機率多少、為什麼不行。點下去就照這份執行。
func _aim_at(t: Unit, p: Vector3) -> Dictionary:
	var u := active
	var s := selected
	if s.is_empty() and t and t.team != u.team and t.alive():
		s = Data.resolve(u, Data.attack(u), "attack")
		if mod == "fog":
			s.rng = minf(s.rng, 9.0)
	if s.is_empty():
		if t == u:
			return {"t": t}
		var full := route(u, p)
		var path := Arena.cut(full, u.move)
		return {"t": t, "full": full, "path": path, "ok": path.size() > 1, "threat": provokers(u, path), "hazard": hazards(u, path),
			"text": "%.1f / %.1f 公尺" % [Arena.length(path), u.move]}
	var a := {"s": s, "t": t if s.tgt != "self" else u, "p": p, "ok": false, "path": PackedVector3Array(), "threat": [], "hazard": []}
	if s.tgt == "ground":
		a.t = null
	var why := afford(u, s)
	if why == "":
		a.path = approach(u, s, a.t, p) if s.tgt == "ground" or a.t else PackedVector3Array()
		if a.path.is_empty():
			why = check(u, s, a.t, p, u.position)
	if why != "":
		a.text = why
		return a
	a.ok = true
	a.threat = provokers(u, a.path)
	a.hazard = hazards(u, a.path)
	var stood: Vector3 = a.path[-1]
	s = aimed(u, s, a.t, p, stood)
	a.hits = affected(u, s, a.t, p, stood)
	a.text = s.name
	if s.n > 0 and not s.has("heal"):
		a.friends = a.hits.filter(func(x): return x.team == u.team)
	if s.kind == "hit" and s.tgt == "foe":
		var o := odds(u, s, a.t, seat(u, s, a.t, p, stood))
		a.text = "%s　命中率 %d%%" % [s.name, roundi(o.p * 100)]
		a.notes = o.notes
	elif s.kind == "save" and s.tgt == "foe":
		a.text = "%s　成功率 %d%%" % [s.name, roundi(save_odds(u, a.t, s) * 100)]
	if s.n > 0 and not s.has("heal"):
		var est := {}
		for x in a.hits:
			est[x] = roundi(expected(u, s, x, a.path[-1]))
		a.est = est
	return a


func _input(e: InputEvent) -> void:
	if e is InputEventMouse:
		mouse = e.position


func _unhandled_input(e: InputEvent) -> void:
	if fast:
		return
	if e is InputEventMouseButton and e.pressed:
		match e.button_index:
			MOUSE_BUTTON_WHEEL_UP: cam_dist = maxf(9, cam_dist - 1.5)
			MOUSE_BUTTON_WHEEL_DOWN: cam_dist = minf(36, cam_dist + 1.5)
			MOUSE_BUTTON_RIGHT: _cancel()
			MOUSE_BUTTON_LEFT:
				if not busy and aim.get("ok", false):
					_act(aim)
				elif not busy and aim.has("s"):
					Sound.play("deny")
	elif e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
		cam_yaw -= e.relative.x * 0.006
	elif e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_SPACE:
			end_player_turn()
		elif e.keycode == KEY_ESCAPE and not selected.is_empty():
			_cancel()
			get_viewport().set_input_as_handled()
		elif e.keycode == KEY_T:
			hud.host_panel.visible = not hud.host_panel.visible
		elif e.keycode == KEY_F and active:
			cam_at = active.position
		elif e.keycode >= KEY_1 and e.keycode <= KEY_9 and not busy:
			var list := ability_list(active)
			if e.keycode - KEY_1 < list.size():
				pick(list[e.keycode - KEY_1])


func _cancel() -> void:
	if not busy and not selected.is_empty():
		selected = {}
		_aim_key = []
		hud.rebuild()


# ---------- 鏡頭 ----------

func _make_camera() -> void:
	cam = Camera3D.new()
	cam.fov = 42
	cam_at = Vector3(0, 0, 3)
	add_child(cam)
	mouse = get_viewport().get_mouse_position()
	_camera(1.0)


var _focus := Vector3(0, 0, 3)

func _camera(dt: float) -> void:
	var v := Vector3(
		int(Input.is_physical_key_pressed(KEY_D)) - int(Input.is_physical_key_pressed(KEY_A)), 0,
		int(Input.is_physical_key_pressed(KEY_S)) - int(Input.is_physical_key_pressed(KEY_W)))
	cam_yaw += (int(Input.is_physical_key_pressed(KEY_E)) - int(Input.is_physical_key_pressed(KEY_Q))) * dt * 1.8
	cam_at = (cam_at + v.rotated(Vector3.UP, cam_yaw) * dt * 14).limit_length(Arena.HALF + 2)
	_focus = _focus.lerp(cam_at, minf(1, dt * 5))
	cam.position = _focus + Vector3(0, 0.74, 0.68).rotated(Vector3.UP, cam_yaw) * cam_dist
	cam.look_at(_focus)
	cam.v_offset = -0.09 * cam_dist # 底部面板會擋住畫面，整體往上移
	arena.hide_near_gate(cam.position)
	if fx:
		cam.position += fx.shake_offset()
