class_name Brain
## 敵人與自動測試共用的 AI：列出每個能用的技能與目標，估算價值，挑最好的做。
## 智力（Data.WITS）決定會不會挑位置、拉開距離、下命令。


const GUARD_R := 5.0 # 離指揮官這麼近算威脅


static func take_turn(b: Battle, u: Unit) -> void:
	await _lead(b, u)
	for i in 10:
		if not u.alive() or b.winner() >= 0:
			return
		var best := _plan(b, u)
		if best.is_empty():
			if await _escape(b, u):
				continue
			break
		if best.path.size() > 1:
			await b.walk(u, best.path)
			if not u.alive() or b.check(u, best.s, best.t, best.p, u.position) != "":
				continue
		await b.use(u, best.s, best.t, best.p)
		await b.pause(0.2)
	if u.action > 0:
		await _advance(b, u)
	else:
		await _fall_back(b, u)
	await _step_out(b, u)


## 會指揮的敵人在自己回合開始時下命令；場上同時只有一個人指揮
static func _lead(b: Battle, u: Unit) -> void:
	var now := b.told()
	if u.team != 1 or u.wits < 3 or (now and now.by != u):
		return
	b.command = {}
	var crew := b.units.filter(func(x): return x.team == 1 and x.alive() and x.wits < u.wits)
	var foes := b.foes_of(u).filter(func(x): return not x.has("hidden"))
	if crew.is_empty() or foes.is_empty():
		return
	if u.hp < u.max_hp * 0.6 and foes.any(func(x): return Arena.flat(x.position, u.position) < GUARD_R):
		b.command = {"id": "guard", "by": u, "target": u}
		b.say("[color=#ffb347]%s下令：保護我！[/color]" % u.title)
		b.pop(u, "保護我！", Color("ffb347"), true)
	else:
		var best: Unit = foes[0]
		for x in foes:
			if _prey(crew, x) > _prey(crew, best):
				best = x
		b.command = {"id": "focus", "by": u, "target": best}
		b.say("[color=#ffb347]%s下令：圍攻%s！[/color]" % [u.title, best.title])
		b.pop(u, "圍攻%s！" % best.title, Color("ffb347"), true)
	await b.pause(0.6)


## 指揮官眼中這個目標值不值得圍攻：快倒的、會治療的、好打的、離部下近的
static func _prey(crew: Array, x: Unit) -> float:
	var far: float = crew.reduce(func(sum, y): return sum + Arena.flat(x.position, y.position), 0.0) / crew.size()
	return 8.0 * (1.0 - float(x.hp) / x.max_hp) - x.armor() * 0.5 - far * 0.4 \
		+ (4.0 if x.skills.any(func(k): return Data.SKILLS[k].has("heal")) else 0.0) - (4.0 if x.owner_unit else 0.0)


## 命令讓這個目標多值幾分。只是加分，不是強制：笨的加得少，順手有更好的還是會打別人
static func _wanted(b: Battle, u: Unit, x: Unit) -> float:
	var c := b.told()
	if u.team != 1 or c.is_empty():
		return 0.0
	if c.target == x or (c.id == "guard" and x.team == 0 and Arena.flat(x.position, c.by.position) < GUARD_R):
		return 2.5 if u.wits == 1 else 5.0
	return 0.0


## 附近幾圈走得到、站得住的落腳點
static func _spots(b: Battle, u: Unit) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for r in [2.0, 3.5, 5.0, 7.0, 9.0]:
		for i in 12:
			var p := b.arena.grounded(u.position + Vector3(cos(TAU * i / 12), 0, sin(TAU * i / 12)) * r)
			if r <= u.move and not b.arena.grid.is_point_solid(b.arena.cell(p)) and not _bad_ground(b, p):
				out.append(p)
	return out


## 走得到那個點就回傳路徑，否則是空的
static func _way(b: Battle, u: Unit, p: Vector3) -> PackedVector3Array:
	var path := b.route(u, p)
	return path if Arena.length(path) <= u.move and Arena.flat(path[-1], p) < 0.6 else PackedVector3Array()


## 遠程打完後往後退。遠離火力、能躲就躲，但超過 9 公尺不加分
static func _fall_back(b: Battle, u: Unit) -> void:
	if not u.alive() or u.wits < 2 or u.atk[2] <= 3 or u.move < 1:
		return
	var foes := b.foes_of(u)
	var room := func(p: Vector3) -> float:
		return foes.reduce(func(m, x): return minf(m, Arena.flat(x.position, p)), 9.0) * 0.5 - _peril(b, u, p)
	var top: float = room.call(u.position) + 1.0
	var best := PackedVector3Array()
	for p in _spots(b, u):
		if room.call(p) > top:
			var path := _way(b, u, p)
			if path.size() > 1 and b.provokers(u, path).is_empty():
				top = room.call(p)
				best = path
	if not best.is_empty():
		await b.walk(u, best)


## 回合結束前離開火海或毒霧
static func _step_out(b: Battle, u: Unit) -> void:
	if not u.alive() or u.move < 1 or u.perk("flying") or not _bad_ground(b, u.position):
		return
	for p in _spots(b, u):
		var path := _way(b, u, p)
		if path.size() > 1 and b.provokers(u, path).is_empty():
			await b.walk(u, path)
			return


static func _bad_ground(b: Battle, p: Vector3) -> bool:
	return b.surfaces_at(p).any(func(sf): return sf.id in ["fire", "poison"])


## 這回合打不到人：往最近的敵人靠近，有命令就優先往目標去
static func _advance(b: Battle, u: Unit) -> void:
	if not u.alive() or u.action < 1:
		return
	var foes := b.foes_of(u).filter(func(x): return not x.has("hidden"))
	if foes.is_empty():
		return
	var far := func(x): return Arena.flat(x.position, u.position) - _wanted(b, u, x) * 2.0
	foes.sort_custom(func(x, y): return far.call(x) < far.call(y))
	var full := b.route(u, foes[0].position, foes[0])
	if u.wits > 1 and b.turn_no <= 2 and u.move > 0:
		await _creep(b, u, full)
		return
	if Arena.length(full) > u.move and u.move > 0:
		u.action -= 1
		u.move += u.speed
	full = Arena.cut(full, u.move)
	while full.size() > 1 and Arena.flat(full[-1], foes[0].position) < 1.2:
		full.remove_at(full.size() - 1)
	await b.walk(u, full)


## 開場還打不到人：走到對方這回合衝不過來的地方就停，讓對方先送上門
static func _creep(b: Battle, u: Unit, full: PackedVector3Array) -> void:
	var path := Arena.cut(full, u.move)
	while path.size() > 1 and b.foes_of(u).any(func(x): return x.atk[2] <= 3 and Arena.flat(x.position, path[-1]) < x.speed + x.atk[2]):
		path.remove_at(path.size() - 1)
	await b.walk(u, path)


static func _plan(b: Battle, u: Unit) -> Dictionary:
	var best := {}
	var top := 0.5
	var known := {}
	var ready := [] # 不用走動就能先放的鋪墊：印記、詛咒、狂怒、祝福
	for s in b.ability_list(u):
		if b.afford(u, s) != "" or (s.has("tp") and s.n == 0) or s.has("dash") or s.has("gain") or s.id == "disengage":
			continue
		var targets: Array = [u] if s.tgt == "self" else b.units
		for t: Unit in targets:
			if not t.alive() and not s.has("heal"):
				continue
			if s.tgt == "ground" and t.has("hidden"):
				continue
			if s.tgt == "ground" and (t.team == u.team) != (s.has("allies")):
				continue
			if t.team == 2 and s.id == "shove":
				continue
			for p in _aims(b, u, s, t):
				var path := b.approach(u, s, t, p, known)
				if path.is_empty():
					continue
				var v: float = _value(b, u, s, t, p, path[-1]) - s.sp * 1.3 - _toll(b, u, path)
				if u.wits == 1 and t.team != u.team:
					v -= Arena.flat(u.position, t.position) * 0.3
				var one := {"s": s, "t": t, "p": p, "path": path}
				if u.wits > 1 and s.tgt == "self" and s.has("foes") and s.n > 0:
					v = _stand(b, u, one) - s.sp * 1.3
				if u.wits > 1 and s.cost == "b" and s.n == 0 and s.has("fx") and s.fx[0] != "hidden" and one.path.size() == 1 and v > 0.5:
					ready.append([v, one])
				elif u.wits > 1 and u.move > 0 and s.tgt == "foe" and s.rng <= 2.6 and s.push > 0 and v > 0.5 - 3.0:
					v = _stand(b, u, one, _around(b, u, t)) - s.sp * 1.3
				if v > top:
					top = v
					best = one
	if best and u.wits > 1 and best.t != u and Battle.is_ranged(best.s) and not best.s.has("tp"):
		_stand(b, u, best)
	if best and best.s.cost == "a" and best.s.n > 0:
		ready = ready.filter(func(o): return u.sp - o[1].s.sp >= best.s.sp and (o[1].s.tgt != "foe" or o[1].t == best.t or best.s.r > 0))
		if not ready.is_empty():
			return ready.reduce(func(x, y): return x if x[0] >= y[0] else y)[1]
	return best


## 可以瞄準的點：目標腳下；範圍技再加上他和旁邊敵人的中間，一次多炸幾個
static func _aims(b: Battle, u: Unit, s: Dictionary, t: Unit) -> Array[Vector3]:
	var out: Array[Vector3] = [t.position]
	if u.wits > 1 and s.tgt == "ground" and s.r > 0 and not s.has("tp"):
		for x in b.units:
			if x != t and x.team == t.team and x.alive() and not x.has("hidden") and Arena.flat(x.position, t.position) <= s.r * 2:
				out.append(b.arena.grounded((x.position + t.position) / 2))
	return out


## 這個單位每回合大概能打出多少傷害，用來判斷誰該先倒、控制誰最划算
static func _might(x: Unit) -> float:
	var m: float = (x.atk[0] * (x.atk[1] + 1) / 2.0 + x.dmg + x.sneak * 3.5) * 0.65
	if x.sp > 0:
		m *= 1.3
	if x.skills.any(func(k): return Data.SKILLS[k].has("heal") and Data.SKILLS[k].tgt == "ally"):
		m += 4.0
	return m * (1.8 if x.has("haste") or x.has("enrage") else 1.0)


## 這個狀態對 x 值幾分
static func _state(b: Battle, u: Unit, x: Unit, s: Dictionary) -> float:
	var m := _might(x)
	var turns: int = s.fx[1]
	var mates := b.units.filter(func(y): return y.team == u.team and y.alive()).size()
	var pinned: bool = b.foes_of(x).any(func(y): return Arena.flat(y.position, x.position) <= x.atk[2])
	match s.fx[0]:
		"stun": return 1.5 if x.boss else m + 1.5
		"rooted": return 1.5 if pinned or x.atk[2] > 3 else m * 0.7 + 1.0
		"slow": return 1.0 if pinned or x.atk[2] > 3 else 2.0
		"prone": return 2.0 + (1.0 if pinned else 0.0)
		"poison", "burn": return minf(x.hp, turns * (2.5 + x.max_hp / 25.0)) * 0.7 + (m * 0.3 if s.fx[0] == "poison" else 0.0)
		"fear": return m * 0.35 * mini(turns, 2)
		"mark": return minf(x.hp * 0.35, 2.0 * mates)
		"hex": return minf(x.hp * 0.2, 1.6 * mates) + 1.0
		"bless": return m * 0.12 * mini(turns, 2)
		"guard": return 3.0 if b.foes_of(x).any(func(y): return Arena.flat(y.position, x.position) < 6.0) else 1.0
		"haste": return m * mini(turns, 2) * 0.8
	return s.ai


## 對手下回合打得到這個位置的有多少火力；掩體後面少算一點，看不到的不算
static func _peril(b: Battle, u: Unit, p: Vector3) -> float:
	var sum := 0.0
	for x in b.foes_of(u):
		if x.has("stun"):
			continue
		var gap := Arena.flat(x.position, p)
		if x.atk[2] <= 3:
			sum += _might(x) * clampf((x.speed + x.atk[2] + 1.0 - gap) / 3.0, 0, 1)
		elif gap <= x.atk[2] + x.speed * 0.5:
			var see := b.arena.sight(x.position, p)
			sum += _might(x) * (0.4 if not see.los else 0.8 if see.cover else 1.0)
	return sum


## 被貼身的遠程：有瞬移就先脫身
static func _escape(b: Battle, u: Unit) -> bool:
	if u.wits < 2 or u.atk[2] <= 3 or not b.foes_of(u).any(func(x): return Arena.flat(x.position, u.position) < 3.0):
		return false
	for s in b.ability_list(u):
		if not s.has("tp") or s.n > 0 or b.afford(u, s) != "":
			continue
		var low := _peril(b, u, u.position) - 2.0
		var spot := Vector3.INF
		for r in [5.0, 7.0, 9.0]:
			for i in 12:
				var p := b.arena.grounded(u.position + Vector3(cos(TAU * i / 12), 0, sin(TAU * i / 12)) * r)
				if b.arena.grid.is_point_solid(b.arena.cell(p)) or _bad_ground(b, p) or b.check(u, s, null, p, u.position) != "":
					continue
				var v := _peril(b, u, p)
				if v < low:
					low = v
					spot = p
		if spot.is_finite():
			await b.use(u, s, null, spot)
			return true
	return false


## 走這條路要付的代價：藉機攻擊、有害地面。憑本能的不管藉機攻擊
static func _toll(b: Battle, u: Unit, path: PackedVector3Array) -> float:
	return (0.0 if u.wits == 1 else b.provokers(u, path).size() * 3.0) + path.size() * 0.02 + b.hazards(u, path).size() * 5.0


## 目標身邊一圈：從哪一側推，決定他摔下去還是撞牆
static func _around(b: Battle, u: Unit, t: Unit) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for i in 8:
		var p := b.arena.grounded(t.position + Vector3(cos(TAU * i / 8), 0, sin(TAU * i / 8)) * 1.4)
		if not b.arena.grid.is_point_solid(b.arena.cell(p)) and not _bad_ground(b, p) and Arena.flat(p, u.position) <= u.move:
			out.append(p)
	return out


## 遠程出手前換個更好的位置：高地、沒有掩體擋著、沒被貼身
static func _stand(b: Battle, u: Unit, best: Dictionary, spots := _spots(b, u)) -> float:
	var care := 0.12 if best.s.tgt != "self" else 0.0
	var top := _value(b, u, best.s, best.t, best.p, best.path[-1]) - _toll(b, u, best.path) + 0.3
	if care > 0:
		top -= _peril(b, u, best.path[-1]) * care
	for p in spots:
		if b.check(u, best.s, best.t, best.p, p) != "":
			continue
		var v := _value(b, u, best.s, best.t, best.p, p)
		if care > 0 and v > top:
			v -= _peril(b, u, p) * care
		if v <= top:
			continue
		var path := _way(b, u, p)
		if path.is_empty() or b.check(u, best.s, best.t, best.p, path[-1]) != "":
			continue
		v -= _toll(b, u, path)
		if v > top:
			top = v
			best.path = path
	return top - 0.3


static func _value(b: Battle, u: Unit, s: Dictionary, t: Unit, p: Vector3, from: Vector3) -> float:
	var foes := b.foes_of(u)
	var reach := func(d: float): return foes.any(func(x): return Arena.flat(x.position, from) <= d)
	if s.has("surge"):
		return 9.0 if u.action == 0 and reach.call(u.atk[2]) else 0.0
	if s.has("summon"):
		if u.wits > 1: # 召來的人大約能打兩回合，還會替人挨打
			var pet: Dictionary = Data.ENEMIES[s.summon[0]]
			var grow := (b.round_no - 1) / 3 if u.team == 1 else u.lvl - 1
			return s.summon[1] * (pet.atk[0] * (pet.atk[1] + 1) / 2.0 + pet.dmg + grow) * 0.65 * 2.5
		return s.ai
	if s.hp_cost > 0 and u.hp < u.max_hp * (s.hp_cost + 0.25):
		return 0.0
	if s.has("low"):
		return s.low if u.hp < u.max_hp * 0.35 and reach.call(6.0) else 0.0
	var near: bool = reach.call(maxf(6.0, u.atk[2]))
	var v: float = -u.max_hp * s.hp_cost * 0.4
	for x in b.affected(u, s, t, p, from):
		if s.has("heal"):
			if x.hp < x.max_hp * 0.45:
				v += minf(s.n * (s.d + 1) / 2.0, x.max_hp - x.hp) + (10.0 if not x.alive() else 0.0)
			continue
		if x.team == 2: # 火藥桶：看爆炸會波及誰
			for y in b.units:
				if y.alive() and y.team != 2 and Arena.flat(y.position, x.position) <= Battle.BOOM_R:
					v += 9.0 if y.team != u.team else -14.0
			continue
		var chance := 1.0
		if s.kind == "hit":
			chance = b.odds(u, s, x, from).p
		elif s.kind == "save":
			chance = b.save_odds(u, x)
		var worth := 0.0
		if s.n > 0:
			var full: float = b.expected(u, s, x, from)
			worth = minf(full, x.hp + x.temp) * (chance if s.kind != "save" else (1 + chance) / 2)
			if full >= x.hp:
				worth += (_might(x) if u.wits > 1 else 6.0) * chance
			elif u.wits > 1: # 打在越快倒、越危險的人身上越值得
				worth += minf(worth / maxf(1, x.hp + x.temp), 1.0) * _might(x) * 0.6
			if u.has("taunt") and x == u.taunter:
				worth += 4
			worth += _wanted(b, u, x) * chance
		if s.has("fx") and not x.has(s.fx[0]) and near and not b.immune(x, s.fx[0]):
			worth += (_state(b, u, x, s) if u.wits > 1 else s.ai) * chance
		if s.has("temp") and near:
			worth += 1.5 if x.temp < s.temp else 0.0
		if s.has("pull") and Arena.flat(x.position, p) > 1.0:
			worth += 1.0
		if s.id == "shove":
			worth = _shove_value(b, u, x, from, s.push) * chance
		elif u.wits > 1 and s.push > 0 and x.team != u.team:
			worth += _shove_value(b, u, x, from, s.push) * chance
		v += worth if x.team != u.team or s.has("allies") or s.tgt in ["ally", "self"] else -worth * 1.5
	return v


static func _shove_value(b: Battle, u: Unit, x: Unit, from: Vector3, dist: float) -> float:
	var dir := x.position - from
	dir.y = 0
	if dir.length() < 0.01 or b.immune(x, "push"):
		return 0.0
	var land := b.arena.shove(x.position, dir.normalized(), dist, b.others(x))
	if x.position.y - land.y > Battle.LEDGE:
		return 10.0
	if x.perk("flying"):
		return 0.0
	if u.wits > 1 and u.perk("crusher") and Arena.flat(land, x.position) < dist - 0.6:
		return 7.0
	for sf in b.surfaces_at(land):
		if sf.id in ["fire", "poison"] and not b.surfaces_at(x.position).has(sf):
			return 7.0
	return 0.0
