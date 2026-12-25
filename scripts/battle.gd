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
var _spree := 0 # 這一招已經擊倒幾個
var _fallen := false # 有沒有隊友倒下過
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
	for i in foes.size():
		var e := Unit.make(foes[i], Data.ENEMIES[foes[i]], 1)
		e.scale_to(round_no, hard)
		if mod == "bloodmoon":
			e.dmg += 2
			e.max_hp = roundi(e.max_hp * 1.2)
		elif mod == "horde":
			e.max_hp = maxi(1, roundi(e.max_hp * 0.75))
		e.refill()
		_place(e, Vector3(-4.0 + (i % 5) * 2.0, 0, -Arena.HOME - (i / 5) * 1.6))
	_make_elites(contract.get("elites", 0))
	var seen := {}
	for u in units: # 同名敵人加編號
		if u.team == 1:
			seen[u.title] = seen.get(u.title, 0) + 1
			if units.filter(func(x): return x.team == 1 and x.cls == u.cls and x.affix == u.affix).size() > 1:
				u.set_meta("no", seen[u.title])
	for u in units:
		if u.has_meta("no"):
			u.title += " " + str(u.get_meta("no"))
	_dress_field()
	if not fast:
		hud = Hud.new()
		hud.battle = self
		add_child(hud)


func _make_elites(count: int) -> void:
	var pool := units.filter(func(u): return u.team == 1 and not u.boss)
	for i in mini(count, pool.size()):
		pool[i].add_affix(Data.AFFIXES.keys()[rng.randi() % Data.AFFIXES.size()])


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
	u.status.clear()
	u.used.clear()
	u.temp = u.start_temp + (6 + u.lvl * 2 if u.perk("ward") else 0)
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
	for turn in range(1, 200):
		turn_no = turn
		say("[color=#d8b25c]—— 第 %d 回合 ——[/color]" % turn)
		for u: Unit in order.duplicate():
			if u.alive():
				await _turn(u)
				await _phases()
			if winner() >= 0:
				over = true
				var won := winner() == 0
				if won:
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
	if not u.alive():
		u.end_turn()
		return
	u.begin_turn(turn_no == 1)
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


## 回合開始時的持續效果
func _upkeep(u: Unit) -> void:
	var hurt_by_fire := false
	for sf in surfaces_at(u.position):
		if sf.id == "holy" and u.team == sf.team:
			mend(u, d(8) + u.max_hp / 10, null)
		else:
			hurt_by_fire = hurt_by_fire or sf.id == "fire"
			_enter(u, sf, true)
	if u.has("burn") and u.alive() and not hurt_by_fire: # 站在火裡已經算過了
		hurt_by_fire = true
		hurt(u, d(4) + u.max_hp / 25, null, "燃燒", "fire")
	if u.has("poison") and u.alive():
		hurt(u, d(4) + u.max_hp / 25, null, "中毒", "poison")
	if u.alive() and (u.has("regen") or (u.perk("regrow") and not hurt_by_fire)) and u.hp < u.max_hp:
		mend(u, u.max_hp / 10 + 2, null)
	if hurt_by_fire:
		await pause(0.3)


func winner() -> int:
	if not units.any(func(u): return u.team == 0 and u.alive() and u.owner_unit == null):
		return 1
	if not units.any(func(u): return u.team == 1 and u.alive()):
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
	return s.rng > 2.5 and not s.has("strike")


func immune(x: Unit, id: String) -> bool:
	if x.team == 2:
		return id != "push"
	if x.perk("titan") and id in ["push", "prone"]:
		return true
	if x.perk("undead") and id in ["poison", "fear"]:
		return true
	if x.perk("flying") and id == "prone":
		return true
	if id == "burn" and x.res.get("fire", 1.0) <= 0:
		return true
	return id == "poison" and x.res.get("poison", 1.0) <= 0


func minions(u: Unit) -> int:
	return units.filter(func(x): return x.owner_unit == u and x.alive()).size()


## 召喚物上限
func _pack_size(u: Unit) -> int:
	return 4 if u.team == 1 else 1 + int(u.perk("alpha"))


## 目前付不付得起；空字串代表可以
func afford(u: Unit, s: Dictionary) -> String:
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
	if s.has("summon") and minions(u) >= _pack_size(u):
		return "召喚物已達上限"
	if s.has("item") and items.get(s.item, 0) < 1:
		return "道具已用完"
	return ""


## 站在 from 能不能對目標使用；空字串代表可以
func check(u: Unit, s: Dictionary, t: Unit, p: Vector3, from: Vector3) -> String:
	if s.tgt == "self":
		return ""
	if s.tgt != "ground":
		if t == null:
			return "請指定目標"
		if (s.tgt == "foe") == (t.team == u.team) or (s.tgt == "ally" and t.team == 2):
			return "目標不符"
		if s.tgt == "foe" and not t.alive():
			return "目標已倒下"
		if s.tgt == "foe" and t.has("hidden"):
			return "看不見目標"
		if s.has("downed") and t.alive():
			return "只能扶起倒下的隊友"
		if s.has("heal") and t.hp >= t.max_hp and (not u.perk("overflow") or s.has("item")):
			return "生命已滿"
		if not s.has("heal") and not t.alive():
			return "目標已倒下"
		if t.owner_unit and not t.alive():
			return "召喚物無法復活"
		p = t.position
	if Arena.flat(from, p) > s.rng:
		return "距離太遠"
	if s.rng <= 2.5 and absf(from.y - p.y) > LEDGE:
		return "高度差太大"
	if t != u and not arena.sight(from, p).los:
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
	var mid := from if s.tgt == "self" else p
	var end := line_end(s, from, p)
	for x in units:
		if (not x.alive() and not (s.has("heal") and x.owner_unit == null)) or (s.has("foes") and x.team == u.team) \
				or (s.has("allies") and x.team != u.team):
			continue
		var at := from if x == u else x.position
		if s.has("line"):
			if x == u:
				continue
			var a := Vector3(from.x, 0, from.z)
			var near := Geometry3D.get_closest_point_to_segment(Vector3(at.x, 0, at.z), a, Vector3(end.x, 0, end.z))
			if Arena.flat(near, at) <= s.line and arena.sight(from, at).los:
				out.append(x)
		elif Arena.flat(at, mid) <= s.r and (x == u or arena.sight(mid, at).los):
			out.append(x)
	return out


func line_end(s: Dictionary, from: Vector3, p: Vector3) -> Vector3:
	var dir := p - from
	dir.y = 0
	return from + dir.normalized() * s.rng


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
	if ranged and not u.perk("longshot") and arena.sight(from, t.position).cover:
		to_hit -= 2
		notes.append("掩體 -2")
	if units.any(func(x): return x != t and x.team == t.team and x.alive() and x.perk("aura") and Arena.flat(x.position, t.position) <= 2.4):
		armor += 2
		notes.append("盾衛保護 -2")
	if u.has("hidden"):
		good.append("隱身")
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
	if ranged and foes_of(u).any(func(x): return Arena.flat(x.position, from) <= Data.MELEE and not x.has("stun")):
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


func save_odds(u: Unit, t: Unit) -> float: # 目標豁免失敗的機率
	return clampf((u.dc() - t.save_bonus() - 1) / 20.0, 0.05, 0.95)


func can_sneak(u: Unit, s: Dictionary, t: Unit, adv: int) -> bool:
	return u.sneak > 0 and not u.used.has("sneak") and s.has("weapon") and adv >= 0 and (adv > 0 or _ally_beside(u, t))


## 擲出多少以上算重擊
func crit_at(u: Unit, x: Unit) -> int:
	var alone := u.perk("duel") and not units.any(func(y): return y != x and y.team == x.team and y.alive() and Arena.flat(y.position, x.position) <= 3.0)
	return 20 - int(u.perk("keen")) - (2 if alone else 0)


func _ally_beside(u: Unit, t: Unit) -> bool:
	return units.any(func(x): return x != u and x.team == u.team and x.alive() and Arena.flat(x.position, t.position) <= Data.MELEE + 0.3)


## 固定加成與額外骰：[骰數清單 [n,d], 固定值, 倍率]。實際傷害與畫面預估共用。
func _damage_parts(u: Unit, s: Dictionary, x: Unit, from: Vector3) -> Dictionary:
	var extra := []
	var flat: float = u.dmg * s.get("flat", 0.4 if s.hits > 2 and not s.has("weapon") else 1.0) # 武器連打精通後多一下，不能反而變弱
	var mult := 1.0
	var armed: bool = s.has("weapon")
	if s.kind == "hit" and x.has("mark"):
		extra.append([1, 6])
	if armed:
		flat += (3 if u.has("rage") else 0) + (5 if u.perk("bloodied") and u.hp * 2 < u.max_hp else 0)
		if u.perk("zeal"):
			extra.append([1, 8])
		if u.perk("debt"):
			flat += (u.max_hp - u.hp) * 10 / u.max_hp
		if u.perk("cloudstep") and u.used.get("walked", 0.0) >= 4.0:
			extra.append([mini(3, int(u.used.walked / 4.0)), 8])
		if u.perk("longshot") and Arena.flat(from, x.position) > 8.0:
			flat += 4
	if u.perk("farshot") and is_ranged(s) and not s.has("item"):
		var far := Arena.flat(from, x.position)
		flat += 2 * int(far / 4.0)
		if far < 6.0:
			mult *= 0.5
	if u.perk("glass"):
		mult *= 1.5
	if u.has("enrage"):
		flat += 2
	if u.perk("avenger") and units.any(func(y): return y.team == u.team and not y.alive() and y.owner_unit == null):
		flat += 5
	if u.perk("hunter") and x.hp * 5 < x.max_hp * 2:
		flat += 4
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
	if u.perk("giantbane") and (x.boss or x.affix != ""):
		mult *= 1.3
	if s.has("item") and u.perk("alchemist"):
		mult *= 2.0
	return {"extra": extra, "flat": flat, "mult": mult}


func resist(x: Unit, amount: float, elem: String) -> float:
	amount *= x.res.get(elem, 1.0)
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
	return amount


func expected(u: Unit, s: Dictionary, x: Unit, from: Vector3) -> float:
	var parts := _damage_parts(u, s, x, from)
	var sum: float = s.n * (s.d + 1) / 2.0 + parts.flat
	for e in parts.extra:
		sum += e[0] * (e[1] + 1) / 2.0
	if can_sneak(u, s, x, 0):
		sum += (u.sneak + u.lvl / 2) * 3.5
	return maxf(0, resist(x, sum * parts.mult, s.elem)) * s.hits


## 走這條路會被誰藉機攻擊
func provokers(u: Unit, path: PackedVector3Array) -> Array[Unit]:
	var out: Array[Unit] = []
	for i in range(1, path.size()):
		for x in _leaving(u, path[i - 1], path[i]):
			if not out.has(x):
				out.append(x)
	return out


func _leaving(u: Unit, a: Vector3, b: Vector3) -> Array[Unit]:
	if u.has("disengage") or u.has("hidden"):
		return []
	return foes_of(u).filter(func(x): return x.reaction and x.atk[2] <= 2.6 and not x.has("prone") and not x.has("stun") and not x.has("rout") \
		and Arena.flat(x.position, a) <= x.atk[2] and Arena.flat(x.position, b) > x.atk[2])


## 走這條路會踏進哪些有害地面
func hazards(u: Unit, path: PackedVector3Array) -> Array:
	var out := []
	if u.perk("flying") or surfaces.is_empty():
		return out
	for i in range(1, path.size()):
		for sf in surfaces_at(path[i]):
			if sf.id != "holy" and sf.id != "oil" and not out.has(sf) and Arena.flat(sf.pos, path[0]) > sf.r:
				out.append(sf)
	return out


# ---------- 地面效果 ----------

func add_surface(id: String, at: Vector3, r: float, turns: int, team: int) -> void:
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
			return
	var new := {"id": id, "pos": at, "r": r, "turns": turns, "team": team, "node": null}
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
	if mod == "swamp" and turn_no % 2 == 0 and surfaces.filter(func(sf): return sf.id == "poison").size() < SWAMP:
		_field_surface()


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
	if u.body and path.size() > 1:
		u.body.walking = true
	for i in range(1, path.size()):
		for x in _leaving(u, path[i - 1], path[i]):
			x.reaction = x.perk("bulwark")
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
		u.face(path[i])
		var k := 0.0
		while not fast and k < 1.0:
			await get_tree().process_frame
			k = minf(1, k + get_process_delta_time() * 7.5 / maxf(step, 0.01))
			u.position = path[i - 1].lerp(path[i], k)
		u.position = path[i]
		for sf in surfaces_at(path[i]):
			if Arena.flat(sf.pos, path[i - 1]) > sf.r:
				_enter(u, sf, false)
		if not u.alive() or u.has("prone") or (u.move <= 0 and i + 1 < path.size()):
			break
	if u.body:
		u.body.walking = false
	u.refresh_pose()


func use(u: Unit, s: Dictionary, t: Unit, p: Vector3) -> void:
	_spree = 0
	var veiled := u.has("hidden")
	match s.cost:
		"a": u.action -= 1
		"b": u.bonus -= 1
	u.sp -= s.sp
	if s.hp_cost > 0:
		u.hp = maxi(1, u.hp - roundi(u.max_hp * s.hp_cost))
	if s.has("once"):
		u.used["battle_" + s.id] = true
	if s.has("item"):
		items[s.item] -= 1
		u.used["bandolier"] = true
	if t and s.tgt != "ground":
		p = t.position
	if s.tgt != "self":
		u.face(p)
	say("[b]%s[/b] 使用 [color=#%s]%s[/color]%s" % [u.title, Data.ELEMS[s.elem].color.to_html(false), s.name, "（%s）" % t.title if t and t != u and s.tgt != "ground" else ""])
	if hud and s.id != "attack":
		hud.announce(u, s)
	if s.has("strike") and Arena.flat(u.position, p) > Data.MELEE:
		var spot := landing(u, t, u.position)
		if spot.is_finite():
			if fx:
				await fx.dash(u, spot, s)
			u.position = spot
			u.face(p)
	if s.has("tp"):
		var from := u.position
		if fx:
			await fx.teleport(u, arena.grounded(p), s)
		u.position = arena.grounded(p)
		if from.distance_to(u.position) > 0.1:
			_land(u, from)
	var origin := u.position
	var hits := affected(u, s, t, p, origin)
	if u.team == 0 and s.n > 0 and hits.filter(func(x): return x.team == 1).size() > 1:
		blasts += 1
	if s.has("dash"):
		u.move += u.speed
	if s.has("surge"):
		u.action += 1
	if s.has("gain"):
		var got: int = s.gain * (2 if s.has("item") and u.perk("alchemist") else 1)
		u.sp = mini(u.max_sp, u.sp + got)
		pop(u, "能量 +%d" % got, Color("8fc7ff"))
	if s.has("summon"):
		_summon(u, s.summon[0], s.summon[1])
	if s.has("cleanse"):
		for k in u.status.keys():
			if Data.STATUS[k].has("bad"):
				u.status.erase(k)
	for i in s.hits:
		if hud and s.kind == "hit" and hits.size() == 1:
			hud.spin(hits[0], Marks.TEAM[u.team])
		if fx:
			fx.chain = i
			await fx.cast(u, s, t, p, hits)
		for x in hits:
			if x.alive() or s.has("heal"):
				_apply(u, s, x, origin if s.tgt == "self" or s.has("line") or s.tgt != "ground" else p)
		if s.tgt == "foe" and (not t.alive() or not u.alive()):
			break
		await pause(0.3 if i == s.hits - 1 else 0.16 if s.has("weapon") else 0.05)
	if s.has("surf"):
		var at := origin if s.tgt == "self" else p
		if s.has("line"):
			for k in 3:
				add_surface(s.surf[0], origin + (line_end(s, origin, p) - origin) * (0.3 + 0.3 * k), s.line, s.surf[1], u.team)
		else:
			add_surface(s.surf[0], at, s.r, s.surf[1], u.team)
	elif s.elem == "fire" and s.tgt == "ground":
		ignite(p, s.r)
	if s.tgt == "foe" or (s.n > 0 and not s.has("heal")):
		u.status.erase("hidden")
		if veiled and _spree > 0 and u.alive() and u.perk("silent"):
			afflict(u, "hidden", 2, u)
	if u.body:
		u.body.refresh(u)


func _summon(u: Unit, id: String, count: int) -> void:
	if u.perk("alpha"):
		count = mini(count + 1, _pack_size(u) - minions(u))
	for i in count:
		if units.size() > 24:
			return
		var x := Unit.make(id, Data.ENEMIES[id], u.team)
		x.owner_unit = u
		if u.team == 1:
			x.scale_to(round_no, hard)
		else:
			x.scale_with(u)
		var side := Vector3(1.4 if i % 2 == 0 else -1.4, 0, -0.6).rotated(Vector3.UP, u.rotation.y)
		var at := arena.nearest_free(arena.grounded(u.position + side), others(x))
		_place(x, at)
		x.rotation.y = u.rotation.y
		order.insert(order.find(u) + 1, x)
		if fx:
			fx.summon(at, x)
		say("　%s 出現在場上" % x.title)
	if hud:
		hud.rebuild()


func _apply(u: Unit, s: Dictionary, x: Unit, origin: Vector3) -> void:
	var crit := false
	var saved := false
	var adv := 0
	var slowed := x.has("slow")
	if s.kind == "hit":
		var o := odds(u, s, x, u.position)
		adv = o.adv
		var r := d(20)
		if adv != 0:
			var r2 := d(20)
			r = maxi(r, r2) if adv > 0 else mini(r, r2)
		crit = r >= crit_at(u, x)
		var miss: bool = r == 1 or (not crit and r + o.to_hit < o.armor)
		if hud:
			hud.settle(x, r, "%d%+d 對 %d" % [r, o.to_hit, o.armor], -1 if miss else int(crit), Marks.TEAM[u.team])
		if miss:
			say("　擲出 %d%+d，對上防禦 %d：未命中" % [r, o.to_hit, o.armor])
			pop(x, "未命中", Color("c4c0b8"))
			if fx:
				fx.miss(x)
			if x.perk("riposte") and x.reaction and x.alive() and not x.has("stun") and s.has("weapon") and Arena.flat(u.position, x.position) <= 2.6:
				x.reaction = false
				pop(x, "還擊", Color("ffb86b"))
				x.face(u.position)
				_apply(x, Data.resolve(x, Data.attack(x), "attack"), u, x.position)
			return
		say("　擲出 %d%+d，對上防禦 %d：%s" % [r, o.to_hit, o.armor, "[color=#ffd24a]重擊！[/color]" if crit else "命中"])
	elif s.kind == "save":
		var r := d(20)
		saved = r + x.save_bonus() >= u.dc()
		if hud:
			hud.settle(x, r, "豁免 %d%+d 對 %d" % [r, x.save_bonus(), u.dc()], 0 if saved else -1, Marks.TEAM[x.team])
		say("　%s 豁免 %d%+d，難度 %d：%s" % [x.title, r, x.save_bonus(), u.dc(), "成功" if saved else "失敗"])
		if saved and s.n == 0:
			pop(x, "抵抗", Color("c4c0b8"))
	if s.has("heal"):
		var amount: int = dice(s.n, s.d) + (0 if s.has("raw") else u.lvl + x.max_hp / 10)
		if s.has("item") and u.perk("alchemist"):
			amount *= 2
		if x.perk("debt"):
			amount /= 2
		if not s.has("item"):
			amount += u.cure
			if u.perk("overflow"):
				x.temp = maxi(x.temp, mini(20, amount - (x.max_hp - x.hp)))
		mend(x, amount, u)
		if u.perk("grace") and not s.has("item"):
			x.temp = maxi(x.temp, 6 + u.lvl)
	elif s.n > 0:
		var parts := _damage_parts(u, s, x, u.position)
		var twice := 2 if crit else 1
		var sum: float = dice(s.n * twice, s.d) + parts.flat + (u.crit if crit else 0)
		for e in parts.extra:
			sum += dice(e[0] * twice, e[1])
		if can_sneak(u, s, x, adv):
			u.used["sneak"] = true
			sum += dice((u.sneak + u.lvl / 2) * twice, 6)
			say("　[color=#c9a4ff]偷襲！[/color]")
		sum *= parts.mult
		if saved:
			sum *= 0.5
		if fx:
			fx.impact(x, s.elem, crit)
			if crit:
				arena.uproar()
		var dealt := hurt(x, int(sum), u, "重擊" if crit else "", s.elem)
		if crit and u.perk("storm"):
			_arc(u, x)
		if s.has("weapon"):
			u.used.erase("walked")
		if s.has("drain"):
			mend(u, dealt / 2, u)
		if s.has("sweep"):
			_sweep(u, x, s, dealt / 2)
		if s.has("weapon") and dealt > 0 and u.alive():
			var back := u.leech + (2 if u.perk("flow") else 0)
			if back > 0:
				u.hp = mini(u.max_hp, u.hp + back)
			if x.perk("thorns") and not is_ranged(s):
				hurt(u, 5 + x.lvl, null, "荊棘")
			if u.perk("judgement"):
				var hurt_ones := units.filter(func(y): return y.team == u.team and y.alive() and y.hp < y.max_hp and Arena.flat(y.position, u.position) <= 5.0)
				if hurt_ones:
					mend(hurt_ones.reduce(func(a, b): return a if a.hp * b.max_hp <= b.hp * a.max_hp else b), dealt / 3, u)
			if x.alive():
				_on_hit(u, x)
		if x.alive() and s.elem == "fire" and u.perk("pyro"):
			afflict(x, "burn", 2, u)
		if x.alive() and u.perk("chill"):
			afflict(x, "slow", 1, u)
		if x.alive() and slowed and not x.boss and u.perk("shatter"):
			afflict(x, "rooted", 1, u)
	if saved or not x.alive():
		return
	if s.has("temp") and (x == u or x.team == u.team):
		x.temp = maxi(x.temp, s.temp + u.lvl * 2)
		pop(x, "護盾 %d" % x.temp, Color("9fd0ff"))
	elif s.has("temp"):
		u.temp = maxi(u.temp, s.temp + u.lvl * 2)
	if s.has("fx"):
		afflict(x, s.fx[0], s.fx[1], u)
	if s.push != 0.0 and not immune(x, "push"):
		_push(origin, x, s.push, u)


## 連擊的橫掃：自己身邊、除了目標以外的敵人
func _sweep(u: Unit, x: Unit, s: Dictionary, amount: int) -> void:
	for y in foes_of(u).filter(func(z): return z != x and Arena.flat(z.position, u.position) <= s.sweep):
		if fx:
			fx.impact(y, s.elem, false)
		hurt(y, amount, u, "橫掃", s.elem)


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


func afflict(x: Unit, id: String, turns: int, by: Unit) -> void:
	if immune(x, id):
		if by:
			pop(x, "免疫", Color("c4c0b8"))
		return
	if id == "stun" and x.boss: # 首領只會被拖慢
		id = "slow"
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


func mend(x: Unit, amount: int, by: Unit) -> void:
	var up := not x.alive()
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


func _push(origin: Vector3, x: Unit, dist: float, by: Unit) -> void:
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
	if by.perk("crusher") and Arena.flat(from, to) < dist - 0.7 and x.alive():
		say("　%s 撞上障礙！" % x.title)
		hurt(x, dice(2, 6) + by.lvl, by, "撞擊")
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
func hurt(x: Unit, amount: int, by: Unit, why: String, elem := "phys") -> int:
	if not x.alive():
		return 0
	var factor: float = x.res.get(elem, 1.0)
	amount = int(resist(x, amount, elem))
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
	var absorbed := mini(x.temp, amount)
	x.temp -= absorbed
	var before := x.hp
	x.hp = maxi(1 if x.has("undying") else 0, x.hp - (amount - absorbed))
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
	if x.team != 2:
		say("　[color=#ff6b57]%s 倒下了！[/color]" % x.title)
	if command and command.by == x:
		command = {}
		say("　[color=#8df0a0]%s倒下，敵人失去指揮！[/color]" % x.title)
		pop(x, "失去指揮", Color("8df0a0"), true)
	if x.team == 1 and x.wits > 2 and winner() < 0:
		_panic()
	var had := x.status.duplicate()
	x.status.clear()
	x.temp = 0
	x.refresh_pose()
	if by and by.team != x.team and x.team != 2:
		by.tally.kills += 1
		if by.perk("reaper") and not by.used.has("reaper") and by == active:
			by.used["reaper"] = true
			by.action += 1
			pop(by, "收割：動作 +1", Color("ffd24a"))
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
	if had.has("poison") and heirs.any(func(y): return y.perk("plague")):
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
	if u.team == 0 and u.owner_unit == null:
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
		await walk(u, a.path)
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
		if (x.team == active.team) != ally or (x.team != 0 and not x.alive()):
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
	a.hits = affected(u, s, a.t, p, a.path[-1])
	a.text = s.name
	if s.n > 0 and not s.has("heal"):
		a.friends = a.hits.filter(func(x): return x.team == u.team)
	if s.kind == "hit" and s.tgt == "foe":
		var o := odds(u, s, a.t, a.path[-1])
		a.text = "%s　命中率 %d%%" % [s.name, roundi(o.p * 100)]
		a.notes = o.notes
	elif s.kind == "save" and s.tgt == "foe":
		a.text = "%s　成功率 %d%%" % [s.name, roundi(save_odds(u, a.t) * 100)]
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
