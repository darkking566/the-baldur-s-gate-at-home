class_name Talents
## 天賦盤：每個職業一個圓盤，四條支線就是四個流派。內容在 Data.CLASSES 的 paths 與 links，這裡負責走法。
##
## 支線：起點 ─ s1 ─ m1 ─┬ s2 ┬─ m2 ─ s4 ─ big，相鄰支線的 m2 之間有一個連接天賦 x0–x3
##                        └ s3 ┘
## s 是小型、m 是中型（m1 被動加第一招、m2 第二招）、big 是大型

const BIG_MAX := 2
const STATS := { # 欄位、數值、說明、圖示
	"hp": ["max_hp", 5, "最大生命 +5", "heart"], "hit": ["hit", 1, "命中 +1，敵人也更難豁免", "target"], "dmg": ["dmg", 1, "傷害 +1", "fist"],
	"ac": ["ac", 1, "防禦 +1", "shield"], "sp": ["max_sp", 1, "最大能量 +1", "ether"], "save": ["save", 1, "豁免 +1", "dome"],
	"speed": ["speed", 1.0, "移動 +1 公尺", "boot"], "init": ["init", 2, "先攻 +2", "hourglass"],
}
## 只改某一招的大型天賦，要先學會那招
const NEEDS := {"allout": "surge", "headsman": "execute", "upheaval": "trip", "drinkblood": "bloodcut", "endlessspin": "whirl", "panicroar": "roar",
	"hitrun": "blink", "plague": "rupture", "thousand": "fan", "wolfpack": "wolfcall", "quicksand": "snare", "precision": "volley", "phase": "misty",
	"holyland": "sanctum", "intercede": "bless", "bulwark": "guard", "sacrifice": "imp", "gravity": "grasp", "contagion": "hex",
	"panicspread": "dread", "traceless": "windstep", "through": "palm"}
const SIZES := {"small": "小型", "mid": "中型", "big": "大型"}

static var _discs := {}


## 天賦代號 -> {id, path, size, links, at 圓盤上的位置, icon, 以及 stat／skill+way／perk／learn／need}；起點是 "core"
static func disc(cls: String) -> Dictionary:
	if _discs.has(cls):
		return _discs[cls]
	var out := {"core": {"id": "core", "size": "core", "path": "", "links": [], "at": Vector2.ZERO}}
	var c: Dictionary = Data.CLASSES[cls]
	var order: Array = c.paths.keys()
	for i in order.size():
		var k: String = order[i]
		var p: Dictionary = c.paths[k]
		var turn := TAU * i / order.size() - PI / 2
		var put := func(slot: String, size: String, far: float, side: float, more: Dictionary) -> void:
			more.merge({"id": k + "." + slot, "path": k, "size": size, "links": [], "at": Vector2.from_angle(turn + side) * far})
			out[more.id] = more
		put.call("s1", "small", 0.19, 0.0, _small(p.small[0]))
		put.call("m1", "mid", 0.35, 0.0, {"perk": p.perk, "learn": p.skills[0], "icon": Data.SKILLS[p.skills[0]].icon})
		put.call("s2", "small", 0.5, -0.27, _small(p.small[1]))
		put.call("s3", "small", 0.5, 0.27, _small(p.small[2]))
		put.call("m2", "mid", 0.64, 0.0, {"learn": p.skills[1], "icon": Data.SKILLS[p.skills[1]].icon})
		put.call("s4", "small", 0.8, 0.0, _small(p.small[3]))
		put.call("big", "big", 1.0, 0.0, {"perk": p.big, "icon": Data.PERKS[p.big].icon, "need": NEEDS.get(p.big, "")})
		var x := _small(c.links[i])
		x.merge({"id": "x%d" % i, "path": "", "size": "small", "links": [], "at": Vector2.from_angle(turn + PI / 4) * 0.64})
		out[x.id] = x
	var tie := func(a: String, b: String) -> void:
		out[a].links.append(b)
		out[b].links.append(a)
	for i in order.size():
		var k: String = order[i]
		for o in [["core", "s1"], ["s1", "m1"], ["m1", "s2"], ["m1", "s3"], ["s2", "m2"], ["s3", "m2"], ["m2", "s4"], ["s4", "big"]]:
			tie.call("core" if o[0] == "core" else k + "." + o[0], k + "." + o[1])
		tie.call(k + ".m2", "x%d" % i)
		tie.call("x%d" % i, order[(i + 1) % order.size()] + ".m2")
	_discs[cls] = out
	return out


static func _small(code: String) -> Dictionary:
	if code.contains(":"):
		var part := code.split(":")
		return {"skill": part[0], "way": part[1], "need": part[0], "icon": Data.SKILLS[part[0]].icon}
	return {"stat": code, "icon": STATS[code][3]}


## 這個天賦教哪一招。換過起手的人已經會了，就改教原本起手裡沒帶的那招，一對一對應
static func teaches(u: Unit, n: Dictionary) -> String:
	var k: String = n.get("learn", "")
	if k == "" or not u.start.has(k):
		return k
	var c: Dictionary = Data.CLASSES[u.cls]
	var known: Array = u.start.filter(func(s): return c.paths.values().any(func(p): return p.skills.has(s)))
	var left: Array = c.skills.filter(func(s): return not u.start.has(s))
	var i := known.find(k)
	return left[i] if i < left.size() else k


static func title(u: Unit, n: Dictionary) -> String:
	if n.has("stat"):
		return STATS[n.stat][2]
	if n.has("way"):
		return "精通「%s」" % Data.SKILLS[n.skill].name
	if n.size == "big":
		return Data.PERKS[n.perk].name
	return ("%s＋%s" % [Data.PERKS[n.perk].name, Data.SKILLS[teaches(u, n)].name]) if n.has("perk") else Data.SKILLS[teaches(u, n)].name


static func text(u: Unit, n: Dictionary) -> String:
	if n.has("stat"):
		return ""
	if n.has("way"):
		return Data.masteries(n.skill)[n.way]
	var out := []
	if n.has("perk"):
		out.append(Data.perk_text(n.perk))
	if n.has("learn"):
		var s: Dictionary = Data.SKILLS[teaches(u, n)]
		out.append("學會「%s」：%s" % [s.name, s.desc])
	if n.size == "big":
		out.append("「%s」的兩招各多 1 個寶石插槽。" % Data.CLASSES[u.cls].paths[n.path].name)
	return "\n".join(out)


## 為什麼不能點；空字串代表可以（不看點數）
static func blocked(u: Unit, id: String) -> String:
	var all := disc(u.cls)
	var n: Dictionary = all[id]
	if u.talents.has(id):
		return "已經點過"
	if not n.links.any(func(k): return k == "core" or u.talents.has(k)):
		return "要先點相連的天賦"
	if n.get("need", "") != "" and not u.skills.has(n.need):
		return "要先學會「%s」" % Data.SKILLS[n.need].name
	if n.size == "big" and u.talents.filter(func(k): return all[k].size == "big").size() >= BIG_MAX:
		return "大型天賦最多 %d 個" % BIG_MAX
	return ""


## 每個流派點了幾點
static func spread(u: Unit) -> Dictionary:
	var out := {}
	var all := disc(u.cls)
	for k in Data.CLASSES[u.cls].paths:
		out[k] = u.talents.filter(func(id): return all[id].path == k).size()
	return out


## 點數最多的流派；一樣多時看誰先點
static func main_path(u: Unit) -> String:
	var got := spread(u)
	var best := ""
	for id in u.talents:
		var k: String = disc(u.cls)[id].path
		if k != "" and (best == "" or got[k] > got[best]):
			best = k
	return best


## 推薦的下一個天賦：先把主流派走到底，再走旁邊的流派，最後補滿。lean 是還沒開始時想走的流派
static func suggest(u: Unit, lean := "") -> String:
	var order: Array = Data.CLASSES[u.cls].paths.keys()
	var from := main_path(u)
	if from == "":
		from = lean if lean else order[0]
	var i := order.find(from)
	for k in [from, order[(i + 1) % 4], order[(i + 3) % 4], order[(i + 2) % 4]]:
		for slot in ["s1", "m1", "s2", "s3", "m2", "s4", "big"]:
			var id: String = k + "." + slot
			if slot == "s3" and u.talents.has(k + ".s2") and not u.talents.has(k + ".big"):
				continue # 往外走只需要其中一個
			if blocked(u, id) == "":
				return id
	for id in disc(u.cls):
		if id != "core" and blocked(u, id) == "":
			return id
	return ""


## 把天賦給的東西加到英雄身上。數值重算由 Run.rebuild 負責
static func give(u: Unit, id: String) -> void:
	var n: Dictionary = disc(u.cls)[id]
	if n.has("stat"):
		var x: Array = STATS[n.stat]
		u.set(x[0], u.get(x[0]) + x[1])
	if n.has("way"):
		u.mastery[n.skill] = n.way
	if n.has("perk"):
		u.perks.append(n.perk)
	if n.has("learn") and not u.skills.has(teaches(u, n)):
		u.skills.append(teaches(u, n))


## 這招屬於哪個流派；起手技能是空字串
static func path_of(u: Unit, skill: String) -> String:
	var paths: Dictionary = Data.CLASSES.get(u.cls, {}).get("paths", {})
	for k in paths:
		if paths[k].skills.has(skill) and not u.start.has(skill):
			return k
	return ""
