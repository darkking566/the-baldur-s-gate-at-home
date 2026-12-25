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
var path := "" # 點數最多的流派，由 Run.rebuild 更新
var start: Array = [] # 起手技能
var talents: Array = [] # 點過的天賦，照順序，見 Talents
var sockets := {} # 技能代號 -> 裝著的寶石，普通攻擊是 "attack"，見 Gems
var holes := {} # 打過孔的技能
var souls := {} # 裝著「飲魂成長」的招式 -> 擊倒數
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
var affixes: Array = [] # 精英詞綴，見 Data.AFFIXES
var owner_unit: Unit # 召喚者
var status := {} # id -> 剩餘回合
var taunter: Unit
var action := 0
var bonus := 0
var move := 0.0
var reaction := true
var used := {} # 每回合一次的效果；"battle_" 開頭的是每場一次
var body: Figure
# 以下是單場戰鬥用的，每場由 fresh() 清空
var cool := {} # 技能代號 -> 還要等幾個自己的回合
var moved := 0.0 # 本回合走了幾公尺
var casts := 0 # 本回合用過幾招
var grudge := 0 # 上回合之後：1 有隊友受傷、2 有隊友倒下
var giver := {} # 狀態 -> 是誰給的
var debt := {} # 下回合要還的：move 移動減半、bonus 沒有附贈動作、action 多幾個動作
var brand := "" # 下次受到這個屬性會多受五成
var hot := [] # 緩釋治療 [每回合, 剩幾回合]
var fuse: Unit # 護盾被打破時替誰爆炸
var barb := 0 # 荊棘護罩的傷害
var fury := 0 # 戰意的傷害加成
var virulent := false # 中毒傷害加倍
var forted := false # 移動堡壘保護中
var patron: Unit # 擊倒敵人時誰恢復能量
var mirror := false # 鏡影等著重複下一招
var gift := {} # 召喚物身上的寶石效果
var might := 1.0 # 傷害倍率（召喚寶石）
var prop := false # 圖騰與分身：不行動、不算隊友
var model := "" # 借用別的模型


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
	u.leech = from.get("leech", 0)
	u.elem = from.get("elem", "phys")
	u.res = from.get("res", {})
	u.perks = from.get("perks", []).duplicate()
	u.boss = from.has("boss")
	u.wits = from.get("wits", 2)
	u.model = from.get("model", "")
	u.skills = from.skills.duplicate()
	u.start = u.skills.duplicate()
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
	var ranks: Dictionary = Data.RANKS.get(cls, {})
	for k in ranks:
		if lvl >= k:
			learn(ranks[k])
	refill()


## 敵人學會一招或一個被動
func learn(id: String) -> void:
	if Data.PERKS.has(id):
		if not perks.has(id):
			perks.append(id)
	elif not skills.has(id):
		skills.append(id)
		max_sp += 2


## 抽幾個適合這個單位、不重複的詞綴
func roll_affixes(count: int, rng: RandomNumberGenerator) -> void:
	var pool := Data.AFFIXES.keys().filter(func(k):
		var a: Dictionary = Data.AFFIXES[k]
		return not (boss and a.has("mob")) and a.get("need", "") != ("near" if atk[2] > 3 else "far") \
			and not perks.has(a.get("perk", "")) and not skills.has(a.get("skill", "")))
	var got := []
	while got.size() < count and not pool.is_empty():
		got.append(pool.pop_at(rng.randi() % pool.size()))
	if got:
		add_affixes(got)


func add_affixes(ids: Array) -> void:
	affixes = ids
	title = Data.AFFIXES[ids[0]].name + title # 名字只放第一個，其餘看數量與說明
	var more := 1.0
	var shield := 0.0
	for id in ids:
		var a: Dictionary = Data.AFFIXES[id]
		more += a.get("hp", 1.0) - 1.0
		shield += a.get("shield", 0.0)
		for k in ["hit", "dmg", "ac", "speed", "init", "leech"]:
			set(k, get(k) + a.get(k, 0))
		for k in ["perk", "skill"]:
			if a.has(k):
				learn(a[k])
		if a.has("res"):
			res = res.duplicate() # 原本的表是常數
			for e in a.res:
				res[e] = res.get(e, 1.0) * a.res[e]
		size *= a.get("size", 1.0)
	scale = Vector3.ONE * size
	max_hp = roundi(max_hp * more)
	if body:
		body.elite_glow()
	refill()
	temp = roundi(max_hp * shield)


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
	return ac + (3 if has("guard") else 0) - (2 if has("sunder") else 0) - (4 if has("open") else 0)


## 冷卻還要等幾個回合。剛用掉的這一回合不算
func wait(id: String) -> int:
	return cool.get(id, 0) - int(used.has("fired_" + id))


## 身上有哪些負面狀態
func ills() -> Array:
	return status.keys().filter(func(k): return Data.STATUS[k].has("bad"))


func fresh() -> void:
	status.clear()
	used.clear()
	cool.clear()
	giver.clear()
	debt.clear()
	hot = []
	moved = 0.0
	casts = 0
	grudge = 0
	brand = ""
	fuse = null
	barb = 0
	fury = 0
	virulent = false
	forted = false
	patron = null
	mirror = false


func save_bonus() -> int:
	return save + (2 if has("bless") else 0) - (3 if has("hex") else 0)


func dc() -> int:
	return 8 + hit


func begin_turn(first: bool) -> void:
	action = 1 + int(has("haste")) + int(has("enrage")) + int(first and perk("firstmover"))
	bonus = 1 + int(perk("twin")) - int(first and perk("clumsy"))
	reaction = true
	for k in used.keys():
		if not k.begins_with("battle_"):
			used.erase(k)
	for k in ["disengage", "endure", "open"]:
		status.erase(k)
	moved = 0.0
	casts = 0
	move = speed + (3.0 if has("haste") else 0.0) + (3.0 if perk("flow") else 0.0) + (4.0 if has("quick") else 0.0)
	status.erase("quick")
	action += debt.get("action", 0)
	if debt.has("bonus"):
		bonus = 0
	if debt.has("move"):
		move *= 0.5
	debt.clear()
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
	grudge = 0
	for k in cool.keys():
		cool[k] -= 1
		if cool[k] <= 0:
			cool.erase(k)
	for k in status.keys():
		if k in ["disengage", "prone", "enrage", "endure", "open", "quick"]:
			continue
		status[k] -= 1
		if status[k] <= 0:
			status.erase(k)
	virulent = virulent and has("poison")
	forted = forted and has("guard")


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
