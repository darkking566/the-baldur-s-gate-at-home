class_name Unit
extends Node3D
## 一個戰鬥單位的數值與狀態。英雄會跨場次保留，敵人與召喚物打完就丟。外觀在 Figure。

static var bare := false # 自動測試不建模型

var title := ""
var cls := ""
var team := 0 # 0 玩家 / 1 敵人 / 2 中立物（火藥桶）
var color := Color.WHITE
var size := 1.0
var weapon := ""
var look := ""
var elem := "phys"
var lvl := 1
var hp := 1
var max_hp := 1
var temp := 0 # 護盾值，先扣它
var sp := 0
var max_sp := 0
var ac := 10
var hit := 0
var dmg := 0
var init := 0
var save := 0
var speed := 9.0
var leech := 0
var sneak := 0 # 偷襲骰數
var atk := [1, 6, 1.8] # 骰數、面數、射程
var skills: Array = []
var perks: Array = []
var mastery := {} # 技能代號 -> 精通路線
var res := {}
var path := "" # 流派
var weapon_lv := 0
var armor_lv := 0
var gear := {} # 欄位（Data.WORN）-> 裝備
# 只有裝備會給的數值
var crit := 0
var start_temp := 0
var shove_far := 0
var cure := 0
var area := 0.0
var reach := 0
var tally := {"dmg": 0, "heal": 0, "kills": 0, "taken": 0}

var boss := false
var wits := 2 # 見 Data.WITS
var hosted := false # 玩家把這名鬥士交給 AI；跨場次保留，不進存檔
var affix := ""
var owner_unit: Unit # 召喚者
var status := {} # id -> 剩餘回合
var taunter: Unit
var action := 0
var bonus := 0
var move := 0.0
var reaction := true
var used := {} # 每回合一次的效果；"battle_" 開頭的是每場一次
var body: Figure


static func make(id: String, from: Dictionary, side: int) -> Unit:
	var u := Unit.new()
	u.cls = id
	u.team = side
	u.title = from.name
	u.max_hp = from.hp
	u.max_sp = from.sp
	for k in ["color", "ac", "hit", "dmg", "init", "save", "speed", "weapon", "atk"]:
		u.set(k, from[k])
	u.look = from.get("look", id)
	u.size = from.get("size", 1.0)
	u.sneak = from.get("sneak", 0)
	u.elem = from.get("elem", "phys")
	u.res = from.get("res", {})
	u.perks = from.get("perks", []).duplicate()
	u.boss = from.has("boss")
	u.wits = from.get("wits", 2)
	u.skills = from.skills.slice(0, 2) if from.has("paths") else from.skills.duplicate()
	u.refill()
	if not bare:
		u.body = Figure.new()
		u.body.build(u)
		u.add_child(u.body)
		u.add_child(_click_body(u))
		u.scale = Vector3.ONE * u.size
	return u


## 滑鼠點選用的碰撞體，刻意比模型大一點
static func _click_body(u: Unit) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.set_meta("unit", u)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.5
	cap.height = 1.9
	cs.shape = cap
	cs.position.y = 0.95
	sb.add_child(cs)
	return sb


## 敵人隨場次無上限變強
func scale_to(round_no: int, hard: Dictionary) -> void:
	var l := (round_no - 1) / 3
	lvl = 1 + l
	var late := maxi(0, round_no - 10) # 英雄九格裝備穿滿後長得比固定成長快，後期要加速才追得上
	max_hp = maxi(1, roundi(max_hp * (1.0 + 0.11 * (round_no - 1) + 0.012 * late * late) * hard.hp))
	hit += l + late / 3 + hard.hit
	dmg += l + late / 3 + hard.dmg
	save += l
	ac += l / 2
	refill()


func add_affix(id: String) -> void:
	var a: Dictionary = Data.AFFIXES[id]
	affix = id
	title = a.name + title
	max_hp = roundi(max_hp * a.hp)
	for k in ["dmg", "ac", "speed", "init", "leech"]:
		set(k, get(k) + a.get(k, 0))
	if a.has("perk") and not perks.has(a.perk):
		perks.append(a.perk)
	if a.has("size"):
		size *= a.size
		scale = Vector3.ONE * size
	if body:
		body.elite_glow()
	refill()


## 召喚物跟著召喚者成長
func scale_with(u: Unit) -> void:
	lvl = u.lvl
	max_hp = roundi(max_hp * (1.0 + 0.22 * (u.lvl - 1)))
	hit += u.lvl - 1
	dmg += u.lvl - 1
	save += (u.lvl - 1) / 2
	ac += (u.lvl - 1) / 2
	refill()


func level_up() -> void:
	lvl += 1
	max_hp += 5
	hit += 1
	if lvl % 2 == 1:
		save += 1
	refill()


func refill() -> void:
	hp = max_hp
	sp = max_sp
	temp = 0
	status.clear()


func alive() -> bool:
	return hp > 0


func has(id: String) -> bool:
	return status.has(id)


## 會用的技能，含傳奇裝備附的
func arts() -> Array:
	var out := skills.duplicate()
	for g in gear.values():
		var id: String = Data.LEGENDS[g.legend].get("skill", "") if g.legend else ""
		if id and not out.has(id):
			out.append(id)
	return out


## 不重複的被動，給畫面列說明用
func traits() -> Array:
	var out := {}
	for k in perks:
		out[k] = true
	return out.keys()


func perk(id: String) -> bool:
	return perks.has(id)


func armor() -> int:
	return ac + (3 if has("guard") else 0)


func save_bonus() -> int:
	return save + (2 if has("bless") else 0) - (3 if has("hex") else 0)


func dc() -> int:
	return 8 + hit


func begin_turn(first: bool) -> void:
	action = 1 + int(has("haste")) + int(has("enrage")) + int(first and perk("firstmover"))
	bonus = 1 + int(perk("twin"))
	reaction = true
	for k in used.keys():
		if not k.begins_with("battle_"):
			used.erase(k)
	status.erase("disengage")
	move = speed + (3.0 if has("haste") else 0.0) + (3.0 if perk("flow") else 0.0)
	if has("rooted"):
		move = 0
	if has("slow"):
		move *= 0.5
	if has("prone"): # 起身花掉一半移動
		move *= 0.5
		status.erase("prone")
	if has("stun"):
		action = 0
		bonus = 0
		move = 0


func end_turn() -> void:
	action = 0
	bonus = 0
	move = 0
	for k in status.keys():
		if k in ["disengage", "prone", "enrage"]:
			continue
		status[k] -= 1
		if status[k] <= 0:
			status.erase(k)


func refresh_pose() -> void:
	if body:
		body.set_down(not alive() or has("prone"))
		body.hurt = alive() and hp * 3 <= max_hp


func face(p: Vector3) -> void:
	var d := p - position
	if Vector2(d.x, d.z).length() > 0.05:
		var before := rotation.y
		rotation.y = atan2(-d.x, -d.z)
		if body:
			body.hip.rotation.y = wrapf(body.hip.rotation.y + before - rotation.y, -PI, PI)
