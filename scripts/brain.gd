class_name Brain
## 敵人與自動測試共用的 AI：列出每個能用的技能與目標，估算價值，挑最好的做。


static func take_turn(b: Battle, u: Unit) -> void:
	for i in 10:
		if not u.alive() or b.winner() >= 0:
			return
		var best := _plan(b, u)
		if best.is_empty():
			break
		if best.path.size() > 1:
			await b.walk(u, best.path)
			if not u.alive() or b.check(u, best.s, best.t, best.p, u.position) != "":
				continue
		await b.use(u, best.s, best.t, best.p)
		await b.pause(0.2)
	await _advance(b, u)
	await _step_out(b, u)


## 回合結束前離開火海或毒霧
static func _step_out(b: Battle, u: Unit) -> void:
	if not u.alive() or u.move < 1 or u.perk("flying") or not _bad_ground(b, u.position):
		return
	for r in [2.0, 3.5, 5.0]:
		for i in 12:
			var p := b.arena.grounded(u.position + Vector3(cos(TAU * i / 12), 0, sin(TAU * i / 12)) * r)
			if r > u.move or b.arena.grid.is_point_solid(b.arena.cell(p)) or _bad_ground(b, p):
				continue
			var path := b.arena.path(u.position, p, b.others(u))
			if Arena.length(path) <= u.move and Arena.flat(path[-1], p) < 0.6 and b.provokers(u, path).is_empty():
				await b.walk(u, path)
				return


static func _bad_ground(b: Battle, p: Vector3) -> bool:
	return b.surfaces_at(p).any(func(sf): return sf.id in ["fire", "poison"])


## 這回合打不到人：往最近的敵人靠近
static func _advance(b: Battle, u: Unit) -> void:
	if not u.alive() or u.action < 1:
		return
	var foes := b.foes_of(u).filter(func(x): return not x.has("hidden"))
	if foes.is_empty():
		return
	foes.sort_custom(func(x, y): return Arena.flat(x.position, u.position) < Arena.flat(y.position, u.position))
	var full := b.arena.path(u.position, foes[0].position, b.others(u, foes[0]))
	if Arena.length(full) > u.move and u.move > 0:
		u.action -= 1
		u.move += u.speed
	full = Arena.cut(full, u.move)
	while full.size() > 1 and Arena.flat(full[-1], foes[0].position) < 1.2:
		full.remove_at(full.size() - 1)
	await b.walk(u, full)


static func _plan(b: Battle, u: Unit) -> Dictionary:
	var best := {}
	var top := 0.5
	var known := {}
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
			var p := t.position
			var path := b.approach(u, s, t, p, known)
			if path.is_empty():
				continue
			var v: float = _value(b, u, s, t, p, path[-1]) - s.sp * 1.3 - b.provokers(u, path).size() * 3.0 \
				- path.size() * 0.02 - b.hazards(u, path).size() * 5.0
			if v > top:
				top = v
				best = {"s": s, "t": t, "p": p, "path": path}
	return best


static func _value(b: Battle, u: Unit, s: Dictionary, t: Unit, p: Vector3, from: Vector3) -> float:
	var foes := b.foes_of(u)
	var reach := func(d: float): return foes.any(func(x): return Arena.flat(x.position, from) <= d)
	if s.has("surge"):
		return 9.0 if u.action == 0 and reach.call(u.atk[2]) else 0.0
	if s.has("summon"):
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
				worth += 6 * chance
			if u.has("taunt") and x == u.taunter:
				worth += 4
		if s.has("fx") and not x.has(s.fx[0]) and near and not b.immune(x, s.fx[0]):
			worth += s.ai * chance
		if s.has("temp") and near:
			worth += 1.5 if x.temp < s.temp else 0.0
		if s.has("pull") and Arena.flat(x.position, p) > 1.0:
			worth += 1.0
		if s.id == "shove":
			worth = _shove_value(b, u, x, from, s.push) * chance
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
	for sf in b.surfaces_at(land):
		if sf.id in ["fire", "poison"] and not b.surfaces_at(x.position).has(sf):
			return 7.0
	return 0.0
