class_name Data
## 所有數值都在這裡：職業、流派、技能、敵人、道具、裝備、場地規則。調平衡只要改這個檔。
##
## 技能欄位：
## cost "a" 動作 / "b" 附贈動作 / "" 免費；sp 能量；hp_cost 消耗生命；rng 射程（公尺，2.5 以下算近戰）
## tgt "foe" / "ally" / "self" / "ground"；r 範圍半徑；line 直線寬度（從自己射向目標，長度為 rng）
## kind "hit" 擲命中 / "save" 目標擲豁免（成功減半） / "auto" 必定生效
## n,d 骰數與面數；elem 屬性；heal 治療；temp 給予護盾值；fx 附加狀態 [id, 回合]；push 推開距離（負數是拉近）
## surf 留下地面效果 [id, 回合]；summon [單位, 數量]；strike 閃到目標身邊再打；ai 給 AI 的額外評分
## combo [狀態, 額外骰數]：目標有該狀態時傷害更高；execute 目標半血以下傷害加倍

const MELEE := 1.8

const ELEMS := {
	"phys": {"name": "物理", "color": Color("ffe3b3")}, "fire": {"name": "火焰", "color": Color("ff7a2a")},
	"cold": {"name": "冰霜", "color": Color("7fd4ff")}, "bolt": {"name": "雷電", "color": Color("b9a2ff")},
	"poison": {"name": "毒素", "color": Color("9be04a")}, "holy": {"name": "神聖", "color": Color("ffe889")},
	"dark": {"name": "黑暗", "color": Color("c063e8")},
}

const STATUS := {
	"prone": {"name": "倒地", "bad": true, "desc": "近戰攻擊它有優勢，遠程有劣勢。起身花一半移動。"},
	"rooted": {"name": "定身", "bad": true, "desc": "無法移動，攻擊它有優勢。"},
	"slow": {"name": "緩速", "bad": true, "desc": "移動距離減半。"},
	"stun": {"name": "暈眩", "bad": true, "desc": "跳過下一回合，攻擊它有優勢。"},
	"poison": {"name": "中毒", "bad": true, "desc": "每回合受到傷害，自己攻擊有劣勢。"},
	"burn": {"name": "燃燒", "bad": true, "desc": "每回合受到火焰傷害。"},
	"fear": {"name": "恐懼", "bad": true, "desc": "自己攻擊有劣勢。"},
	"rout": {"name": "潰逃", "bad": true, "desc": "只顧著逃離對手，不會攻擊。"},
	"mark": {"name": "印記", "bad": true, "desc": "被命中時多受 1d6 傷害。"},
	"hex": {"name": "詛咒", "bad": true, "desc": "豁免 -3，受到的傷害增加兩成。"},
	"taunt": {"name": "挑釁", "bad": true, "desc": "攻擊挑釁者以外的目標有劣勢。"},
	"rage": {"name": "狂怒", "desc": "武器傷害 +3，受到的物理傷害減半。"},
	"bless": {"name": "祝福", "desc": "命中與豁免 +2。"},
	"guard": {"name": "護盾術", "desc": "防禦 +3。"},
	"hidden": {"name": "隱身", "desc": "敵人無法指定你。下次攻擊有優勢，出手後現身。"},
	"haste": {"name": "加速", "desc": "每回合多一個動作，移動 +3。"},
	"undying": {"name": "不屈", "desc": "生命不會低於 1。"},
	"regen": {"name": "再生", "desc": "每回合恢復生命。"},
	"enrage": {"name": "狂暴", "desc": "每回合多一個動作，傷害 +2。"},
	"disengage": {"name": "撤離", "desc": "本回合離開敵人身邊不會被藉機攻擊。"},
	"sunder": {"name": "破甲", "bad": true, "desc": "防禦 -2。"},
	"open": {"name": "門戶大開", "bad": true, "desc": "防禦 -4，到自己下回合開始。"},
	"endure": {"name": "堅忍", "desc": "受到的傷害少兩成，到自己下回合開始。"},
	"zest": {"name": "激勵", "desc": "下一次造成傷害的招式威力 +25%。"},
	"quick": {"name": "提速", "desc": "下回合多走 4 公尺。"},
	"barbs": {"name": "荊棘護罩", "desc": "被近戰攻擊命中時，攻擊者會受傷。"},
	"fervor": {"name": "戰意", "desc": "嚇到越多敵人，武器傷害越高。"},
}

const SURFACES := {
	"fire": {"name": "火焰", "color": Color("ff6a1f"), "desc": "踏入或在裡面開始回合會受傷並燃燒。"},
	"oil": {"name": "油漬", "color": Color("4a3a22"), "desc": "緩速。碰到火會燒起來。"},
	"poison": {"name": "毒霧", "color": Color("7fc832"), "desc": "踏入或在裡面開始回合會中毒。碰到火會爆燃。"},
	"ice": {"name": "冰面", "color": Color("9fe0ff"), "desc": "踏入可能滑倒，並且緩速。"},
	"mire": {"name": "流沙", "color": Color("8a6a3c"), "desc": "緩速，而且剩下的移動力減半。"},
	"holy": {"name": "聖域", "color": Color("ffe27a"), "desc": "施放方在裡面開始回合會恢復生命。"},
}

const COMMON := {
	"shove": {"name": "推撞", "icon": "push", "cost": "b", "rng": MELEE, "tgt": "foe", "kind": "save", "push": 4.0, "ai": 1.0,
		"desc": "推開 4 公尺。推下高台會摔傷倒地，也能推進火裡。"},
	"dash": {"name": "疾走", "icon": "boot", "cost": "a", "tgt": "self", "kind": "auto", "dash": true, "desc": "本回合可以再走一份移動距離。"},
	"disengage": {"name": "撤離", "icon": "back", "cost": "a", "tgt": "self", "kind": "auto", "fx": ["disengage", 1],
		"desc": "本回合離開敵人身邊時，不會被藉機攻擊。"},
	"help": {"name": "扶起", "icon": "lift", "cost": "a", "rng": MELEE, "tgt": "ally", "kind": "auto", "heal": true, "n": 1, "d": 4, "raw": true, "downed": true,
		"desc": "讓身旁倒下的隊友以少量生命站起來。"},
}

const SKILLS := {
	# ---- 戰士 ----
	"double": {"name": "連擊", "icon": "swords", "cost": "a", "sp": 1, "weapon": true, "hits": 2, "grow": 3, "sweep": 2.6, "desc": "連續攻擊同一目標，每三級多揮一刀。每次命中都橫掃身邊其他敵人，造成一半傷害。"},
	"wind": {"name": "回氣", "icon": "heart", "cost": "b", "sp": 1, "tgt": "self", "kind": "auto", "heal": true, "n": 2, "d": 8, "desc": "恢復自己的生命。"},
	"surge": {"name": "動作激增", "icon": "surge", "cost": "", "sp": 2, "tgt": "self", "kind": "auto", "surge": true, "desc": "本回合立刻多一個動作。"},
	"trip": {"name": "絆摔", "icon": "down", "cost": "a", "sp": 1, "weapon": true, "fx": ["prone", 1], "ai": 3.0, "desc": "武器攻擊，命中後使目標倒地。"},
	"taunt": {"name": "挑釁", "icon": "roar", "cost": "b", "sp": 1, "tgt": "self", "r": 6.0, "kind": "auto", "foes": true, "fx": ["taunt", 2], "temp": 8, "ai": 3.0, "desc": "周圍敵人攻擊你以外的目標有劣勢，自己獲得護盾值。"},
	"wall": {"name": "盾牆", "icon": "shield", "cost": "b", "sp": 1, "tgt": "self", "r": 3.0, "kind": "auto", "allies": true, "fx": ["guard", 2], "ai": 2.5, "desc": "自己與身邊隊友 2 回合內防禦 +3。"},
	"execute": {"name": "處決", "icon": "skull", "cost": "a", "sp": 1, "weapon": true, "xn": 1, "execute": true, "desc": "沉重一擊。目標生命低於一半時傷害加倍。"},
	"charge": {"name": "突進斬", "icon": "arrow", "cost": "a", "sp": 1, "weapon": true, "range": 9.0, "strike": true, "push": 2.0, "desc": "衝到 9 公尺內的敵人面前攻擊並推開。"},
	"expose": {"name": "破綻斬", "icon": "target", "cost": "a", "sp": 1, "weapon": true, "fx": ["mark", 2], "ai": 3.0, "desc": "武器攻擊，命中後留下印記，之後每次被命中多受 1d6 傷害。"},
	"nail": {"name": "釘地一擊", "icon": "hammer", "cost": "a", "sp": 1, "weapon": true, "xn": 1, "fx": ["rooted", 1], "ai": 3.0, "desc": "沉重的武器攻擊，命中後把目標釘在原地。"},
	# ---- 野蠻人 ----
	"rage": {"name": "狂怒", "icon": "rage", "cost": "b", "sp": 1, "tgt": "self", "kind": "auto", "fx": ["rage", 3], "ai": 6.0, "desc": "3 回合內武器傷害 +3，受到的物理傷害減半。"},
	"whirl": {"name": "旋風斬", "icon": "swirl", "cost": "a", "sp": 1, "tgt": "self", "r": 2.6, "kind": "hit", "n": 2, "d": 8, "foes": true, "desc": "攻擊身邊所有敵人。"},
	"launch": {"name": "重擊擊飛", "icon": "launch", "cost": "a", "sp": 1, "weapon": true, "push": 6.0, "ai": 2.0, "desc": "武器攻擊，命中後把目標擊飛 6 公尺。"},
	"roar": {"name": "震懾怒吼", "icon": "roar", "cost": "b", "sp": 1, "tgt": "self", "r": 5.0, "kind": "save", "foes": true, "fx": ["fear", 2], "ai": 3.0, "desc": "周圍敵人陷入恐懼，攻擊變得困難。"},
	"bloodcut": {"name": "血怒斬", "icon": "bloodcut", "cost": "a", "hp_cost": 0.12, "weapon": true, "xn": 2, "desc": "消耗自己一成二的生命，換取更重的一擊。"},
	"undying": {"name": "死戰不退", "icon": "skull", "cost": "b", "sp": 2, "tgt": "self", "kind": "auto", "fx": ["undying", 2], "ai": 0.0, "low": 9.0, "desc": "2 回合內生命不會低於 1。"},
	"quake": {"name": "撼地", "icon": "quake", "cost": "a", "sp": 2, "tgt": "self", "r": 4.5, "kind": "save", "n": 2, "d": 8, "foes": true, "fx": ["prone", 1], "ai": 2.0, "desc": "震倒周圍的敵人。"},
	"leap": {"name": "躍擊", "icon": "arrow", "cost": "a", "sp": 1, "tgt": "ground", "rng": 9.0, "r": 2.4, "kind": "save", "n": 2, "d": 8, "foes": true, "tp": true, "push": 2.0, "desc": "跳到指定位置，落地時震開敵人。"},
	"hatchet": {"name": "迴旋飛斧", "icon": "fan", "cost": "a", "sp": 1, "tgt": "ground", "rng": 12.0, "line": 1.1, "kind": "save", "n": 2, "d": 8, "foes": true, "desc": "擲出飛斧，劃過直線上的所有敵人，不傷隊友。"},
	"breaker": {"name": "碎膽擊", "icon": "fang", "cost": "a", "sp": 1, "weapon": true, "combo": ["fear", 2], "desc": "武器攻擊。目標恐懼時多 2 顆傷害骰。"},
	# ---- 盜賊 ----
	"hide": {"name": "煙霧隱身", "icon": "eye", "cost": "b", "sp": 1, "tgt": "self", "kind": "auto", "fx": ["hidden", 2], "ai": 4.0, "desc": "敵人無法指定你，直到你攻擊。隱身攻擊有優勢。"},
	"venom": {"name": "毒刃", "icon": "venom", "cost": "a", "sp": 1, "weapon": true, "elem": "poison", "fx": ["poison", 3], "ai": 5.0, "desc": "武器攻擊，命中後使目標中毒。"},
	"blink": {"name": "暗影步", "icon": "moon", "cost": "b", "sp": 1, "tgt": "ground", "rng": 9.0, "kind": "auto", "tp": true, "elem": "dark", "desc": "瞬間移動到看得見的位置，不觸發藉機攻擊。"},
	"fan": {"name": "飛刀扇", "icon": "fan", "cost": "a", "sp": 1, "tgt": "ground", "rng": 9.0, "r": 2.5, "kind": "save", "n": 2, "d": 8, "foes": true, "desc": "對範圍內的敵人擲出飛刀，不傷隊友。"},
	"ambush": {"name": "影襲", "icon": "ambush", "cost": "a", "sp": 1, "weapon": true, "range": 12.0, "strike": true, "aim": 4, "elem": "dark", "desc": "閃到目標身邊突刺，命中 +4。"},
	"throat": {"name": "割喉", "icon": "skull", "cost": "a", "sp": 2, "weapon": true, "fx": ["stun", 1], "xn": 1, "ai": 6.0, "desc": "武器攻擊，命中後使目標暈眩一回合。"},
	"smog": {"name": "毒霧彈", "icon": "cloud", "cost": "b", "sp": 1, "tgt": "ground", "rng": 11.0, "r": 2.8, "kind": "save", "elem": "poison", "fx": ["poison", 2], "surf": ["poison", 3], "ai": 4.0, "desc": "留下一片毒霧。毒霧碰到火會爆燃。"},
	"rupture": {"name": "劇毒引爆", "icon": "burst", "cost": "a", "sp": 1, "tgt": "foe", "rng": 11.0, "kind": "auto", "n": 2, "d": 8, "elem": "poison", "combo": ["poison", 4], "desc": "必定命中。目標中毒時多 4 顆傷害骰。"},
	"bind": {"name": "影縛", "icon": "chain", "cost": "a", "sp": 1, "tgt": "foe", "rng": 11.0, "kind": "save", "n": 2, "d": 6, "elem": "dark", "fx": ["rooted", 1], "ai": 3.0, "desc": "影子纏住一名敵人，造成傷害並使它定身。"},
	"knives": {"name": "連環飛刀", "icon": "swords", "cost": "a", "sp": 1, "weapon": true, "range": 12.0, "hits": 2, "desc": "對同一目標連擲兩刀，算遠程武器攻擊。"},
	# ---- 遊俠 ----
	"snipe": {"name": "精準射擊", "icon": "target", "cost": "a", "sp": 1, "weapon": true, "aim": 5, "xn": 1, "desc": "命中 +5，並多擲一顆武器傷害骰。"},
	"volley": {"name": "箭雨", "icon": "arrows", "cost": "a", "sp": 2, "tgt": "ground", "rng": 16.0, "r": 3.0, "kind": "save", "n": 3, "d": 8, "desc": "箭雨覆蓋一片區域，敵我都會受傷。"},
	"snare": {"name": "纏繞箭", "icon": "chain", "cost": "a", "sp": 1, "weapon": true, "fx": ["rooted", 1], "ai": 3.0, "desc": "武器攻擊，命中後目標下回合無法移動。"},
	"mark": {"name": "獵人印記", "icon": "eye", "cost": "b", "sp": 1, "tgt": "foe", "rng": 18.0, "kind": "auto", "fx": ["mark", 3], "ai": 4.0, "desc": "3 回合內，它每次被命中多受 1d6 傷害。"},
	"wolfcall": {"name": "召喚座狼", "icon": "paw", "cost": "a", "sp": 2, "tgt": "self", "kind": "auto", "summon": ["packwolf", 1], "ai": 9.0, "desc": "召喚一頭座狼並肩作戰，由你操控。"},
	"packhunt": {"name": "獸群號令", "icon": "roar", "cost": "b", "sp": 1, "tgt": "self", "r": 7.0, "kind": "auto", "allies": true, "fx": ["bless", 2], "temp": 5, "ai": 2.0, "desc": "周圍隊友命中與豁免 +2，並獲得護盾值。"},
	"pierce": {"name": "穿雲箭", "icon": "pierce", "cost": "a", "sp": 1, "tgt": "ground", "rng": 16.0, "line": 1.1, "kind": "save", "n": 3, "d": 8, "desc": "貫穿直線上的所有單位，敵我都會受傷。"},
	"blastarrow": {"name": "爆裂箭", "icon": "blast", "cost": "a", "sp": 2, "tgt": "ground", "rng": 16.0, "r": 2.5, "kind": "save", "n": 3, "d": 6, "elem": "fire", "surf": ["fire", 2], "desc": "爆炸並留下火焰。"},
	"oilshot": {"name": "油罐箭", "icon": "drop", "cost": "b", "sp": 1, "tgt": "ground", "rng": 14.0, "r": 2.8, "kind": "auto", "foes": true, "fx": ["slow", 1], "surf": ["oil", 3], "ai": 2.5, "desc": "潑出一片油漬並使敵人緩速。油碰到火會燒起來。"},
	"rapid": {"name": "連珠箭", "icon": "missile", "cost": "a", "sp": 2, "weapon": true, "hits": 3, "flat": 0.4, "desc": "對同一目標連射三箭。每箭固定傷害較低，但都會觸發印記與附魔。"},
	# ---- 法師 ----
	"fireball": {"name": "火球術", "icon": "fire", "cost": "a", "sp": 2, "tgt": "ground", "rng": 18.0, "r": 3.5, "kind": "save", "n": 4, "d": 6, "elem": "fire", "desc": "大範圍爆炸，敵我都會受傷。會點燃油漬與火藥桶。"},
	"missile": {"name": "魔法飛彈", "icon": "missile", "cost": "a", "sp": 1, "tgt": "foe", "rng": 18.0, "kind": "auto", "n": 1, "d": 6, "hits": 3, "elem": "bolt", "desc": "連續發射必定命中的飛彈。"},
	"wave": {"name": "雷鳴波", "icon": "bolt", "cost": "a", "sp": 1, "tgt": "self", "r": 3.2, "kind": "save", "n": 2, "d": 8, "push": 4.0, "foes": true, "elem": "bolt", "desc": "震傷並推開身邊的敵人。"},
	"misty": {"name": "迷蹤步", "icon": "moon", "cost": "b", "sp": 1, "tgt": "ground", "rng": 10.0, "kind": "auto", "tp": true, "elem": "bolt", "desc": "瞬間移動到看得見的位置，不觸發藉機攻擊。"},
	"firewall": {"name": "烈焰領域", "icon": "flames", "cost": "b", "sp": 2, "tgt": "ground", "rng": 14.0, "r": 2.8, "kind": "save", "n": 1, "d": 6, "elem": "fire", "surf": ["fire", 3], "ai": 3.0, "desc": "點燃一片地面，持續 3 回合。"},
	"meteor": {"name": "隕石術", "icon": "meteor", "cost": "a", "sp": 4, "tgt": "ground", "rng": 18.0, "r": 4.5, "kind": "save", "n": 7, "d": 6, "elem": "fire", "surf": ["fire", 2], "desc": "從天而降的毀滅一擊，範圍極大，敵我都會受傷。"},
	"icelance": {"name": "冰錐術", "icon": "snow", "cost": "a", "sp": 1, "tgt": "ground", "rng": 14.0, "line": 1.1, "kind": "save", "n": 3, "d": 6, "elem": "cold", "fx": ["slow", 2], "ai": 1.5, "desc": "貫穿直線，使命中的單位緩速。"},
	"blizzard": {"name": "暴風雪", "icon": "blizzard", "cost": "a", "sp": 3, "tgt": "ground", "rng": 16.0, "r": 4.0, "kind": "save", "n": 3, "d": 6, "elem": "cold", "fx": ["rooted", 1], "surf": ["ice", 3], "ai": 3.0, "desc": "凍住範圍內的單位，並留下冰面。"},
	"barrier": {"name": "奧術屏障", "icon": "dome", "cost": "b", "sp": 1, "tgt": "ally", "rng": 12.0, "kind": "auto", "temp": 8, "elem": "bolt", "ai": 3.0, "desc": "給一名隊友護盾值。"},
	"thunder": {"name": "落雷術", "icon": "surge", "cost": "a", "sp": 2, "tgt": "foe", "rng": 16.0, "kind": "save", "n": 4, "d": 8, "elem": "bolt", "desc": "一道落雷劈中敵人。"},
	# ---- 牧師 ----
	"cure": {"name": "治療術", "icon": "heart", "cost": "a", "sp": 1, "tgt": "ally", "rng": 4.0, "kind": "auto", "heal": true, "n": 3, "d": 8, "elem": "holy", "desc": "大量治療附近隊友，也能救起倒下的人。"},
	"word": {"name": "治療真言", "icon": "cross", "cost": "b", "sp": 1, "tgt": "ally", "rng": 14.0, "kind": "auto", "heal": true, "n": 1, "d": 8, "elem": "holy", "desc": "遠距離少量治療，也能救起倒下的人。"},
	"bless": {"name": "祝福術", "icon": "bless", "cost": "a", "sp": 1, "tgt": "self", "r": 6.0, "kind": "auto", "allies": true, "fx": ["bless", 3], "elem": "holy", "ai": 2.0, "desc": "周圍隊友 3 回合內命中與豁免 +2。"},
	"guard": {"name": "信仰護盾", "icon": "shield", "cost": "b", "sp": 1, "tgt": "ally", "rng": 12.0, "kind": "auto", "fx": ["guard", 3], "elem": "holy", "ai": 3.0, "desc": "目標 3 回合內防禦 +3。"},
	"sanctum": {"name": "聖域", "icon": "dome", "cost": "a", "sp": 2, "tgt": "ground", "rng": 10.0, "r": 3.5, "kind": "auto", "allies": true, "heal": true, "n": 2, "d": 8, "elem": "holy", "surf": ["holy", 3], "desc": "治療範圍內隊友，並留下持續治療的聖域。"},
	"dawn": {"name": "破曉之光", "icon": "sun", "cost": "a", "sp": 2, "tgt": "ground", "rng": 15.0, "line": 1.4, "kind": "save", "n": 3, "d": 8, "foes": true, "elem": "holy", "desc": "貫穿直線的光束，只傷害敵人。"},
	"smite": {"name": "神聖懲擊", "icon": "smite", "cost": "a", "sp": 1, "weapon": true, "xn": 1, "elem": "holy", "fx": ["stun", 1], "ai": 4.0, "desc": "武器攻擊，命中後使目標暈眩一回合。"},
	"crusade": {"name": "聖戰號令", "icon": "banner", "cost": "b", "sp": 2, "tgt": "ally", "rng": 10.0, "kind": "auto", "fx": ["haste", 2], "elem": "holy", "ai": 7.0, "desc": "一名隊友 2 回合內每回合多一個動作。"},
	"hymn": {"name": "守護頌歌", "icon": "star", "cost": "b", "sp": 1, "tgt": "self", "r": 6.0, "kind": "auto", "allies": true, "temp": 5, "elem": "holy", "ai": 2.0, "desc": "自己與周圍隊友獲得護盾值。"},
	"bash": {"name": "聖盾猛擊", "icon": "launch", "cost": "a", "sp": 1, "weapon": true, "elem": "holy", "push": 3.0, "temp": 6, "ai": 2.0, "desc": "武器攻擊，命中後推開目標，自己獲得護盾值。"},
	# ---- 邪術師 ----
	"hex": {"name": "厄咒", "icon": "eye", "cost": "b", "sp": 1, "tgt": "foe", "rng": 16.0, "kind": "auto", "fx": ["hex", 3], "elem": "dark", "ai": 4.0, "desc": "3 回合內目標豁免 -3，受到的傷害增加兩成。"},
	"drain": {"name": "汲取生命", "icon": "drain", "cost": "a", "sp": 1, "tgt": "foe", "rng": 12.0, "kind": "save", "n": 3, "d": 6, "elem": "dark", "drain": true, "desc": "造成傷害，並恢復等量一半的生命。"},
	"grasp": {"name": "深淵之手", "icon": "grasp", "cost": "a", "sp": 1, "tgt": "ground", "rng": 14.0, "r": 3.2, "kind": "save", "n": 2, "d": 6, "foes": true, "elem": "dark", "push": -3.0, "pull": true, "ai": 1.0, "desc": "把範圍內的敵人拉向中心。適合接範圍攻擊。"},
	"dread": {"name": "恐懼術", "icon": "skull", "cost": "b", "sp": 1, "tgt": "foe", "rng": 12.0, "kind": "save", "fx": ["fear", 3], "elem": "dark", "ai": 3.0, "desc": "使一名敵人陷入恐懼 3 回合。"},
	"imp": {"name": "召喚小惡魔", "icon": "horns", "cost": "a", "sp": 2, "tgt": "self", "kind": "auto", "summon": ["imp", 1], "elem": "dark", "ai": 9.0, "desc": "召喚會丟火球的小惡魔，由你操控。"},
	"soulburst": {"name": "靈魂爆破", "icon": "burst", "cost": "a", "sp": 2, "tgt": "ground", "rng": 14.0, "r": 3.0, "kind": "save", "n": 3, "d": 8, "foes": true, "elem": "dark", "combo": ["hex", 2], "desc": "只傷害敵人。被詛咒的目標多 2 顆傷害骰。"},
	"voidray": {"name": "虛空射線", "icon": "bolt", "cost": "a", "sp": 2, "tgt": "ground", "rng": 16.0, "line": 1.2, "kind": "save", "n": 4, "d": 8, "elem": "dark", "desc": "貫穿直線上的所有單位，敵我都會受傷。"},
	"pact": {"name": "鮮血契約", "icon": "pact", "cost": "", "hp_cost": 0.2, "tgt": "self", "kind": "auto", "gain": 2, "once": true, "elem": "dark", "desc": "消耗兩成生命，換取 2 點能量。每場一次。"},
	"crush": {"name": "深淵碾壓", "icon": "quake", "cost": "a", "sp": 2, "tgt": "ground", "rng": 14.0, "r": 2.5, "kind": "save", "n": 3, "d": 6, "foes": true, "elem": "dark", "combo": ["slow", 2], "desc": "只傷害敵人。緩速的目標多 2 顆傷害骰。"},
	"mindblast": {"name": "心靈震爆", "icon": "swirl", "cost": "a", "sp": 1, "tgt": "foe", "rng": 12.0, "kind": "save", "n": 2, "d": 8, "elem": "dark", "combo": ["fear", 3], "desc": "恐懼的目標多 3 顆傷害骰。"},
	# ---- 武僧 ----
	"flurry": {"name": "疾風連打", "icon": "fists", "cost": "b", "sp": 1, "weapon": true, "hits": 2, "desc": "用附贈動作攻擊同一目標兩次。"},
	"stunfist": {"name": "震懾拳", "icon": "star", "cost": "a", "sp": 1, "weapon": true, "fx": ["stun", 1], "ai": 6.0, "desc": "武器攻擊，命中後使目標暈眩一回合。"},
	"windstep": {"name": "御風步", "icon": "wind", "cost": "b", "sp": 0, "tgt": "self", "kind": "auto", "dash": true, "fx": ["disengage", 1], "desc": "免費疾走，並且不會被藉機攻擊。"},
	"palm": {"name": "崩山掌", "icon": "hand", "cost": "a", "sp": 1, "weapon": true, "xn": 1, "push": 7.0, "ai": 2.0, "desc": "武器攻擊，把目標打飛 7 公尺。"},
	"spiritline": {"name": "氣功波", "icon": "beam", "cost": "a", "sp": 2, "tgt": "ground", "rng": 12.0, "line": 1.4, "kind": "save", "n": 4, "d": 6, "foes": true, "elem": "bolt", "push": 3.0, "desc": "貫穿直線並推開敵人，不傷隊友。"},
	"meditate": {"name": "調息", "icon": "heart", "cost": "b", "sp": 1, "tgt": "self", "kind": "auto", "heal": true, "n": 2, "d": 6, "cleanse": true, "desc": "恢復生命並清除自己的負面狀態。"},
	"cyclone": {"name": "旋風腿", "icon": "swirl", "cost": "a", "sp": 1, "tgt": "self", "r": 2.8, "kind": "save", "n": 2, "d": 8, "foes": true, "push": 3.0, "desc": "踢開身邊所有敵人。"},
	"shadowkick": {"name": "千里踢", "icon": "arrow", "cost": "a", "sp": 1, "weapon": true, "range": 11.0, "strike": true, "fx": ["prone", 1], "ai": 2.0, "desc": "飛身踢向 11 公尺內的敵人，使其倒地。"},
	# ---- 傳奇裝備附的技能 ----
	"mirage": {"name": "無面", "icon": "mask", "cost": "", "tgt": "self", "kind": "auto", "fx": ["hidden", 2], "once": true, "ai": 4.0, "desc": "立刻隱身，不花動作。每場一次。"},
	"starfall": {"name": "墜星", "icon": "comet", "cost": "a", "tgt": "ground", "rng": 16.0, "r": 3.0, "kind": "save", "n": 4, "d": 6, "elem": "fire", "once": true, "desc": "召下一顆流星，敵我都會受傷。每場一次。"},
	"rewind": {"name": "倒轉", "icon": "sands", "cost": "", "tgt": "self", "kind": "auto", "surge": true, "once": true, "desc": "本回合多一個動作。每場一次。"},
	"passage": {"name": "穿影", "icon": "portal", "cost": "b", "tgt": "ground", "rng": 8.0, "kind": "auto", "tp": true, "elem": "dark", "desc": "瞬間移動到看得見的位置，不花能量。"},
	"dragon": {"name": "遊龍擊", "icon": "surge", "cost": "a", "sp": 1, "weapon": true, "range": 8.0, "strike": true, "hits": 2, "desc": "衝到 8 公尺內的敵人面前，連續攻擊兩次。"},
	"legsweep": {"name": "掃腿", "icon": "down", "cost": "b", "sp": 1, "weapon": true, "fx": ["prone", 1], "ai": 3.0, "desc": "用附贈動作攻擊，命中後目標倒地。"},
	# ---- 敵人與召喚物 ----
	"bite": {"name": "撲咬", "icon": "fang", "cost": "a", "weapon": true, "fx": ["prone", 1], "ai": 1.0, "desc": "命中後使目標倒地。"},
	"web": {"name": "蛛網", "icon": "chain", "cost": "a", "sp": 1, "tgt": "foe", "rng": 12.0, "kind": "save", "n": 1, "d": 6, "elem": "poison", "fx": ["rooted", 1], "ai": 4.0, "desc": "定住目標。"},
	"mend": {"name": "骨咒治療", "icon": "heart", "cost": "a", "sp": 1, "tgt": "ally", "rng": 12.0, "kind": "auto", "heal": true, "n": 2, "d": 8, "desc": "治療同伴。"},
	"slam": {"name": "巨力橫掃", "icon": "swirl", "cost": "a", "sp": 1, "tgt": "self", "r": 3.2, "kind": "save", "n": 2, "d": 8, "push": 4.0, "foes": true, "desc": "掃開身邊的人。"},
	"hellfire": {"name": "地獄火", "icon": "fire", "cost": "a", "sp": 1, "tgt": "ground", "rng": 16.0, "r": 2.6, "kind": "save", "n": 2, "d": 6, "foes": true, "elem": "fire", "surf": ["fire", 2], "desc": "爆炸並留下火焰。"},
	"raise": {"name": "死者復甦", "icon": "skull", "cost": "a", "sp": 1, "tgt": "self", "kind": "auto", "summon": ["skeleton", 2], "elem": "dark", "ai": 14.0, "desc": "召喚兩具骷髏。"},
	"shadowbolt": {"name": "暗影箭", "icon": "bolt", "cost": "a", "sp": 1, "tgt": "foe", "rng": 14.0, "kind": "save", "n": 2, "d": 8, "elem": "dark", "fx": ["hex", 2], "ai": 2.0, "desc": "傷害並詛咒目標。"},
	"lob": {"name": "丟油瓶", "icon": "drop", "cost": "b", "sp": 1, "tgt": "ground", "rng": 11.0, "r": 2.6, "kind": "auto", "foes": true, "surf": ["oil", 4], "fx": ["slow", 1], "ai": 2.5, "desc": "潑出一片油漬。"},
	"torch": {"name": "擲火把", "icon": "fire", "cost": "a", "tgt": "ground", "rng": 11.0, "r": 1.6, "kind": "save", "n": 1, "d": 8, "foes": true, "elem": "fire", "surf": ["fire", 2], "desc": "點燃一小片地面。"},
	"lunge": {"name": "暗影突刺", "icon": "daggers", "cost": "a", "sp": 1, "weapon": true, "range": 11.0, "strike": true, "elem": "dark", "ai": 2.0, "desc": "閃到目標身邊攻擊。"},
	"frostbreath": {"name": "霜息", "icon": "snow", "cost": "a", "sp": 1, "tgt": "ground", "rng": 10.0, "line": 2.2, "kind": "save", "n": 3, "d": 6, "foes": true, "elem": "cold", "fx": ["slow", 2], "surf": ["ice", 2], "ai": 2.0, "desc": "噴出直線寒氣，留下冰面。"},
	"goring": {"name": "蠻牛衝撞", "icon": "horns", "cost": "a", "sp": 1, "weapon": true, "range": 12.0, "strike": true, "push": 5.0, "ai": 4.0, "desc": "衝向目標並撞飛。"},
	"warcry": {"name": "戰吼", "icon": "roar", "cost": "b", "sp": 1, "tgt": "self", "r": 7.0, "kind": "auto", "allies": true, "fx": ["bless", 2], "ai": 2.0, "desc": "鼓舞同伴。"},
	"firebolt": {"name": "小火球", "icon": "fire", "cost": "a", "tgt": "foe", "rng": 12.0, "kind": "hit", "n": 1, "d": 10, "elem": "fire", "fx": ["burn", 2], "ai": 2.0, "desc": "火焰攻擊，命中後使目標燃燒。"},
}

## perks 是被動效果。天賦盤（Talents）的流派被動與大型天賦也放在這裡
const PERKS := {
	"sentinel": {"name": "守望", "icon": "shield", "desc": "藉機攻擊命中時，直接讓對方停下腳步。"},
	"keen": {"name": "銳利", "icon": "sword", "desc": "擲出 19 或 20 都算重擊。"},
	"bloodied": {"name": "浴血", "icon": "bloodcut", "desc": "生命低於一半時，武器傷害 +5。"},
	"crusher": {"name": "撞擊", "icon": "quake", "desc": "推開的敵人撞到障礙或其他人時，額外受到 2d6 傷害。"},
	"opener": {"name": "先手", "icon": "ambush", "desc": "攻擊滿血的目標多 2d6 傷害。"},
	"toxic": {"name": "淬毒", "icon": "venom", "desc": "武器命中時使目標中毒 2 回合。"},
	"pack": {"name": "獸群", "icon": "paw", "desc": "目標身旁有你的隊友時，傷害 +4。"},
	"longshot": {"name": "遠射", "icon": "target", "desc": "8 公尺外的攻擊傷害 +4，並無視掩體。"},
	"pyro": {"name": "焚身", "icon": "flames", "desc": "你的火焰傷害會使目標燃燒 2 回合。"},
	"chill": {"name": "刺骨", "icon": "snow", "desc": "你的傷害會使目標緩速，並對緩速的目標多 1d8 傷害。"},
	"grace": {"name": "恩典", "icon": "sun", "desc": "你的治療額外給予目標 6 點護盾值。"},
	"zeal": {"name": "神聖打擊", "icon": "smite", "desc": "武器命中多 1d8 神聖傷害。"},
	"soulfeast": {"name": "噬魂", "icon": "skull", "desc": "有敵人倒下時，恢復 1 點能量。"},
	"doom": {"name": "厄運", "icon": "moon", "desc": "對被詛咒的目標多 1d10 傷害。"},
	"flow": {"name": "行雲", "icon": "wind", "desc": "每回合移動 +3。武器命中恢復 2 生命。"},
	"ironbody": {"name": "金身", "icon": "fist", "desc": "受到的所有傷害 -2。"},
	# 天賦盤：新流派的被動
	"veteran": {"name": "老兵呼吸", "icon": "wind", "desc": "使用回氣或動作激增時，獲得護盾值。"},
	"stomp": {"name": "踩住不放", "icon": "boot", "desc": "對倒地的敵人，武器傷害 +4。"},
	"shieldspin": {"name": "以戰為盾", "icon": "shield", "desc": "範圍與直線招式每打中一名敵人，獲得 3 點護盾值。"},
	"scent": {"name": "聞到恐懼", "icon": "fang", "desc": "攻擊恐懼中的敵人，傷害 +3。"},
	"shadowblade": {"name": "影中出刀", "icon": "moon", "desc": "使用暗影步後，本回合下一次武器攻擊有優勢。"},
	"forged": {"name": "淬鍊飛刀", "icon": "daggers", "desc": "飛刀扇中豁免失敗的敵人也算被武器命中，會觸發淬毒與武器附魔。"},
	"snared": {"name": "落網獵物", "icon": "chain", "desc": "攻擊定身或緩速的敵人，傷害 +3。"},
	"suppress": {"name": "壓制射擊", "icon": "arrows", "desc": "範圍與直線招式中，豁免失敗的敵人緩速 1 回合。"},
	"homing": {"name": "追跡飛彈", "icon": "missile", "desc": "魔法飛彈擊倒目標後，剩下的飛彈自動飛向最近的敵人。"},
	"numb": {"name": "麻痺", "icon": "bolt", "desc": "受到你雷電傷害的敵人，到它下次行動前不能藉機攻擊。"},
	"clarity": {"name": "滌淨", "icon": "drop", "desc": "治療或祝福隊友時，移除他一個負面狀態。"},
	"backlash": {"name": "聖光反噬", "icon": "sun", "desc": "受你信仰護盾保護的人被近戰命中時，攻擊者受到 4＋等級的神聖傷害。"},
	"sticky": {"name": "黏稠黑暗", "icon": "grasp", "desc": "被深淵之手拉動的敵人緩速 1 回合。"},
	"nightmare": {"name": "夢魘", "icon": "eye", "desc": "恐懼中的敵人對你的招式豁免 -2。"},
	"tailwind": {"name": "借風", "icon": "wind", "desc": "使用御風步後，本回合下一次武器攻擊傷害 +4。"},
	"pressure": {"name": "打穴", "icon": "hand", "desc": "攻擊暈眩或倒地的敵人，多 1d8 傷害。"},
	# 天賦盤：大型天賦
	"ironwall": {"name": "鐵壁反擊", "icon": "swords", "desc": "身上有護盾值或護盾術時，近戰攻擊你的敵人會立刻挨你一次普通攻擊，每輪最多 2 次。"},
	"allout": {"name": "全力以赴", "icon": "surge", "desc": "動作激增也會多給一個附贈動作；每場第一次使用不耗能量。"},
	"headsman": {"name": "連環處決", "icon": "skull", "desc": "用處決擊倒敵人時，返還這次的動作與能量，每回合最多 2 次。"},
	"upheaval": {"name": "天翻地覆", "icon": "quake", "desc": "絆摔改成攻擊身邊所有敵人，每個被命中的都倒地。"},
	"drinkblood": {"name": "飲血", "icon": "drain", "desc": "生命低於一半時，血怒斬不再扣生命，並恢復所造成傷害的三成。"},
	"endlessspin": {"name": "不停旋轉", "icon": "swirl", "desc": "狂怒期間，旋風斬改花附贈動作。"},
	"pinball": {"name": "連環碰撞", "icon": "burst", "desc": "被你推開的敵人撞上另一名敵人時，兩人都受到撞擊傷害並倒地。"},
	"panicroar": {"name": "嚇破膽", "icon": "roar", "desc": "震懾怒吼也會讓豁免失敗的敵人潰逃 1 回合。首領只會恐懼。"},
	"vanish": {"name": "無聲退場", "icon": "eye", "desc": "用武器擊倒敵人後立刻隱身，每回合一次。"},
	"hitrun": {"name": "打完就走", "icon": "back", "desc": "偷襲命中後，本回合的下一次暗影步不花附贈動作與能量。"},
	"plague": {"name": "瘟疫", "icon": "venom", "desc": "劇毒引爆會把中毒傳給目標 4 公尺內的所有敵人，持續 2 回合。"},
	"thousand": {"name": "千刃齊發", "icon": "fan", "desc": "飛刀扇對身上有任何負面狀態的敵人多 2 顆傷害骰。"},
	"wolfpack": {"name": "狼群", "icon": "paw", "desc": "召喚座狼一次來兩頭，每頭生命少三成。"},
	"quicksand": {"name": "陷阱地", "icon": "swirl", "desc": "纏繞箭命中後，目標腳下出現半徑 2.5 公尺的流沙，持續 2 回合。隊友踩到也會受影響。"},
	"precision": {"name": "精準覆蓋", "icon": "target", "desc": "箭雨不再傷到隊友，對有獵人印記的敵人多 2 顆傷害骰。"},
	"combust": {"name": "引爆", "icon": "burst", "desc": "範圍火焰招式打中燃燒的敵人時，燃燒會炸開，對它和 2 公尺內的其他敵人造成 2d6＋等級的傷害。燃燒會用掉。"},
	"phase": {"name": "相位施法", "icon": "moon", "desc": "使用迷蹤步後，本回合下一個傷害法術能量 -1，而且不會傷到隊友。"},
	"absolute": {"name": "絕對零度", "icon": "snow", "desc": "對緩速的敵人造成冰霜傷害時，使它定身 1 回合。同一名敵人每場最多 2 次，首領無效。"},
	"chainbolt": {"name": "連鎖閃電", "icon": "bolt", "desc": "雷電招式每次施放，會從第一個目標跳向 7 公尺內另一名敵人，造成一半傷害。"},
	"holyland": {"name": "神聖領地", "icon": "dome", "desc": "敵人踏入你的聖域，或在裡面開始回合時，受到 1d6＋等級的神聖傷害。"},
	"intercede": {"name": "代禱", "icon": "bless", "desc": "受你祝福術影響的隊友將要倒下時，改為剩下 1 點生命並失去祝福，每人每場一次。"},
	"holywar": {"name": "以戰養信", "icon": "heart", "desc": "武器命中時，治療 8 公尺內生命比例最低的隊友，治療量是傷害的三成。"},
	"bulwark": {"name": "信仰壁壘", "icon": "shield", "desc": "信仰護盾也會套用到目標 3 公尺內的所有隊友。"},
	"sacrifice": {"name": "獻祭", "icon": "bomb", "desc": "小惡魔倒下時爆炸，對 3 公尺內的敵人造成 3d6＋等級的傷害，你恢復 1 點能量。不傷隊友。"},
	"gravity": {"name": "重力井", "icon": "ether", "desc": "深淵之手把人拉到一起後才算傷害；目標身邊每有一名其他敵人就多 1 顆傷害骰，最多 3 顆。"},
	"contagion": {"name": "詛咒蔓延", "icon": "eye", "desc": "帶著詛咒的敵人倒下時，詛咒傳給 6 公尺內最近的兩名敵人，持續 2 回合。"},
	"panicspread": {"name": "恐慌傳染", "icon": "skull", "desc": "恐懼術生效時，目標 4 公尺內的其他敵人也要擲豁免，失敗就一起恐懼。"},
	"cloudstep": {"name": "踏雲連舞", "icon": "cloud", "desc": "同一回合用武器命中第二名不同的敵人時，多一個動作，每回合一次。"},
	"traceless": {"name": "無影", "icon": "wind", "desc": "御風步不再花附贈動作，每回合限用一次。"},
	"redirect": {"name": "借力打力", "icon": "swirl", "desc": "近戰攻擊你卻沒命中的敵人會倒地，每輪最多 2 次。"},
	"through": {"name": "隔山打牛", "icon": "launch", "desc": "崩山掌也會打到目標身後 4 公尺直線上的敵人，造成一半傷害。"},
	# 傳奇裝備
	"unmoved": {"name": "不動如山", "desc": "藉機攻擊不限次數。"},
	"duel": {"name": "單挑", "desc": "目標 3 公尺內沒有其他敵人時，重擊範圍多 2 點。"},
	"debt": {"name": "血債", "desc": "每少一成生命，武器傷害 +1；受到的治療減半。"},
	"landslide": {"name": "山崩", "desc": "被你推開的敵人落地時，震傷旁邊的敵人 2d6。"},
	"silent": {"name": "無聲", "desc": "隱身時出手擊倒敵人，會繼續隱身。"},
	"epidemic": {"name": "疫病", "desc": "中毒的敵人倒下時，毒會傳給 5 公尺內的敵人。"},
	"alpha": {"name": "狼王", "desc": "召喚技能一次多叫一隻，上限也多一隻。"},
	"farshot": {"name": "千里眼", "desc": "遠程傷害隨距離提高，每 4 公尺 +2；目標在 6 公尺內時傷害減半。"},
	"inferno": {"name": "焚世", "desc": "燃燒的敵人倒下時爆炸，留下火焰，敵我都會受傷。"},
	"shatter": {"name": "永凍", "desc": "傷害已經緩速的敵人時，使其定身 1 回合。對首領無效。"},
	"overflow": {"name": "滿溢", "desc": "超出上限的治療變成護盾值，最多 20；滿血的隊友也能治療。"},
	"judgement": {"name": "審判", "desc": "武器命中時，5 公尺內傷勢最重的隊友恢復傷害的三分之一。"},
	"soulchain": {"name": "靈魂鎖鏈", "desc": "召喚物在場時，替你承受一半傷害。"},
	"whisper": {"name": "低語", "desc": "被詛咒的敵人倒下時，詛咒跳到最近的敵人，你恢復 1 點能量。"},
	"skywalk": {"name": "踏雲", "desc": "每回合每走 4 公尺，下一次武器傷害多 1d8，最多 3 顆。"},
	"riposte": {"name": "還擊", "desc": "近戰武器沒打中你時，立刻反擊一次。和藉機攻擊共用次數。"},
	"titan": {"name": "巨人", "desc": "不會被推開或倒地。"},
	"glass": {"name": "玻璃", "desc": "造成的傷害多五成，受到的傷害也多五成。"},
	"miser": {"name": "守財奴", "desc": "每場獎金多兩成五。"},
	"martyr": {"name": "殉道", "desc": "被敵人打傷時，三分之一的傷害反彈給對方。"},
	"twin": {"name": "雙子", "desc": "每回合多一個附贈動作。"},
	"bandolier": {"name": "快手", "desc": "每回合第一個道具不花動作。"},
	"firebrand": {"name": "盜火", "desc": "物理武器攻擊變成火焰傷害，命中時點燃目標腳下。"},
	"drilled": {"name": "百戰", "desc": "使用回氣或動作激增後，本回合武器傷害 +5。"},
	"trample": {"name": "碾骨", "desc": "被你弄倒地的敵人受到 2d6＋等級的傷害。"},
	"maelstrom": {"name": "風暴眼", "desc": "範圍與直線招式在同一回合打中第三名敵人時，恢復 1 點能量，並多一個附贈動作。"},
	"dreadful": {"name": "駭面", "desc": "你擊倒敵人時，5 公尺內的其他敵人要擲豁免，失敗就恐懼 2 回合。"},
	"dusk": {"name": "暮色", "desc": "每回合第一次使用暗影步後立刻隱身。"},
	"exploit": {"name": "千瘡百孔", "desc": "目標身上每有一種負面狀態，你對牠的傷害 +2，最多 +6。"},
	"netmaster": {"name": "連網", "desc": "你使敵人定身時，3 公尺內另一名敵人也會定身 1 回合。首領除外。"},
	"quiver": {"name": "餘箭", "desc": "每回合第一次使用範圍或直線招式後，再對最近的敵人射出一次普通攻擊。"},
	"loop": {"name": "迴環", "desc": "使用迷蹤步或奧術屏障後，下一個傷害法術的傷害多四成。"},
	"conductor": {"name": "導電", "desc": "目標 3 公尺內每有一名其他敵人，你的雷電傷害 +3，最多 +9。"},
	"anthem": {"name": "戰歌", "desc": "受你祝福術影響的隊友，武器傷害 +3。"},
	"oathplate": {"name": "守誓", "desc": "受你信仰護盾保護的人，受到的所有傷害 -3。"},
	"maw": {"name": "深喉", "desc": "你把敵人拉近時，每拉 1 公尺造成 3 點黑暗傷害。"},
	"veil": {"name": "惡夢纏身", "desc": "因你而恐懼的敵人，回合開始時受到 1d8＋等級的黑暗傷害。"},
	"dragonstep": {"name": "龍步", "desc": "武器命中時恢復 3 公尺移動；離開敵人身邊不會挨藉機攻擊。"},
	"shockfist": {"name": "震波", "desc": "用武器打中暈眩或倒地的敵人時，牠 3 公尺內的其他敵人受到一半傷害。"},
	# 詛咒裝的缺點
	"frail": {"name": "脆弱", "desc": "受到的所有傷害 +2。"},
	"hunger": {"name": "飢渴", "desc": "自己回合開始時失去半成生命，不會因此倒下。"},
	"clumsy": {"name": "笨重", "desc": "每場第一回合沒有附贈動作。"},
	"barren": {"name": "枯竭", "desc": "戰鬥中恢復的生命減半。"},
	"dull": {"name": "沉鈍", "desc": "打不出重擊。"},
	# 裝備的特效詞條
	"coat_fire": {"name": "耐火", "desc": "受到的火焰傷害減半。"},
	"coat_cold": {"name": "耐寒", "desc": "受到的冰霜傷害減半。"},
	"coat_poison": {"name": "抗毒", "desc": "受到的毒素傷害減半。"},
	"coat_dark": {"name": "驅邪", "desc": "受到的黑暗傷害減半。"},
	"phoenix": {"name": "浴火重生", "desc": "每場第一次倒下時，以四成生命站起來。"},
	"thorns": {"name": "荊棘", "desc": "被近戰命中時，攻擊者受到 5 點傷害。"},
	"ember": {"name": "火焰附魔", "desc": "武器命中使目標燃燒 2 回合。"},
	"frost": {"name": "冰霜附魔", "desc": "武器命中使目標緩速 1 回合。"},
	"reaper": {"name": "收割", "desc": "擊倒敵人時，本回合多一個動作。每回合一次。"},
	"alchemist": {"name": "藥師", "desc": "使用道具的治療與傷害加倍。"},
	"giantbane": {"name": "屠巨", "desc": "對首領與精英的傷害增加三成。"},
	"firstmover": {"name": "先發", "desc": "每場第一回合多一個動作。"},
	# 祝福
	"focus": {"name": "戰前冥想", "desc": "全隊每場開打時恢復 1 點能量。"},
	"laststand": {"name": "背水一戰", "desc": "生命不到三分之一時，造成的傷害 +6。"},
	"vanguard": {"name": "搶先一步", "desc": "第一回合移動 +4、傷害 +4。"},
	"ward": {"name": "先祖庇護", "desc": "全隊每場開打時都有護盾值，隨等級提高。"},
	"avenger": {"name": "復仇誓言", "desc": "有隊友倒下時，其他人傷害 +5。"},
	"storm": {"name": "雷神之怒", "desc": "全隊擲出重擊時，閃電跳向附近另一個敵人。"},
	"hunter": {"name": "獵首令", "desc": "全隊對生命低於四成的敵人傷害 +4。"},
	"tide": {"name": "生命之潮", "desc": "每擊倒一個敵人，全隊站著的人各恢復一成生命。"},
	# 敵人
	"aura": {"name": "護衛", "desc": "身旁的同伴防禦 +2。"},
	"volatile": {"name": "自爆", "desc": "倒下時爆炸，波及周圍所有人。"},
	"regrow": {"name": "再生", "desc": "每回合恢復生命；受到火焰傷害的那回合無效。"},
	"undead": {"name": "不死", "desc": "免疫毒素與恐懼。"},
	"flying": {"name": "飛行", "desc": "不受地面效果影響。"},
	"steadfast": {"name": "不動", "desc": "不會暈眩、倒地，也推不動。"},
	"unbound": {"name": "無咒", "desc": "免疫詛咒、印記、恐懼與挑釁。"},
	"frenzy": {"name": "激怒", "desc": "每三回合加速一次，那回合多一個動作。"},
	"firetrail": {"name": "火痕", "desc": "離開的地方會燒起來。"},
	"icetrail": {"name": "冰痕", "desc": "離開的地方會結冰。"},
	"nova": {"name": "放電", "desc": "自己回合開始時，電擊 3 公尺內的對手。"},
	"warbanner": {"name": "領軍", "desc": "5 公尺內的同伴傷害 +2。"},
	"shelter": {"name": "庇護", "desc": "自己回合開始時，給 5 公尺內的同伴護盾值。"},
	"blight": {"name": "凋零", "desc": "5 公尺內的對手恢復的生命減半。"},
	"ethereal": {"name": "縹緲", "desc": "來自 4 公尺外的傷害減半。"},
	"manaburn": {"name": "吸能", "desc": "武器命中時，吸走 1 點能量。"},
	"split": {"name": "分裂箭", "icon": "arrows", "desc": "遠程武器命中時，波及目標 5 公尺內另一人，造成一半傷害。"},
	"thief": {"name": "扒竊", "icon": "coin", "desc": "武器命中時偷走 4 枚金幣，一場最多偷 12。打倒他就全數奪回，還多拿 4。"},
	"mitosis": {"name": "裂體", "icon": "drop", "desc": "倒下時裂成兩團小軟泥。"},
	"brood": {"name": "凋落", "desc": "倒下時爬出一具骷髏。"},
}

## skills 是起手技能；alt 是解鎖後可以改選的另一套起手。
## paths 依序是圓盤的上、右、下、左：perk 被動、skills 兩招、big 大型天賦、small 四個小型天賦（數值代號或「技能:精通」）
## links 是相鄰支線之間的連接天賦：上右、右下、下左、左上。走法與規則在 Talents
const CLASSES := {
	"fighter": {"name": "戰士", "role": "前排．穩定輸出", "hp": 32, "ac": 16, "hit": 5, "dmg": 3, "init": 1, "save": 2, "speed": 9.0, "sp": 4,
		"atk": [1, 10, MELEE], "skills": ["double", "wind"], "alt": ["surge", "trip"], "color": Color("b8402f"), "weapon": "sword",
		"links": ["hp", "init", "hit", "ac"],
		"paths": {"guardian": {"name": "衛士", "perk": "sentinel", "skills": ["taunt", "wall"], "big": "ironwall", "small": ["hp", "taunt:linger", "ac", "wall:reach"]},
			"veteran": {"name": "老兵", "perk": "veteran", "skills": ["surge", "expose"], "big": "allout", "small": ["sp", "wind:power", "surge:thrift", "expose:power"]},
			"duelist": {"name": "決鬥家", "perk": "keen", "skills": ["execute", "charge"], "big": "headsman", "small": ["hit", "execute:power", "dmg", "charge:reach"]},
			"suppressor": {"name": "鎮壓者", "perk": "stomp", "skills": ["trip", "nail"], "big": "upheaval", "small": ["dmg", "trip:power", "double:power", "nail:power"]}}},
	"barbarian": {"name": "野蠻人", "role": "前排．扛傷與擊飛", "hp": 38, "ac": 14, "hit": 5, "dmg": 3, "init": 2, "save": 2, "speed": 10.0, "sp": 4,
		"atk": [1, 12, MELEE], "skills": ["rage", "launch"], "alt": ["whirl", "roar"], "color": Color("c4752a"), "weapon": "axe",
		"links": ["dmg", "hp", "save", "hit"],
		"paths": {"berserker": {"name": "狂戰士", "perk": "bloodied", "skills": ["bloodcut", "undying"], "big": "drinkblood", "small": ["dmg", "bloodcut:power", "hp", "undying:thrift"]},
			"whirler": {"name": "旋斧手", "perk": "shieldspin", "skills": ["whirl", "hatchet"], "big": "endlessspin", "small": ["hp", "whirl:reach", "sp", "hatchet:reach"]},
			"earthshaker": {"name": "撼地者", "perk": "crusher", "skills": ["quake", "leap"], "big": "pinball", "small": ["hp", "quake:reach", "launch:force", "leap:force"]},
			"terror": {"name": "威嚇者", "perk": "scent", "skills": ["roar", "breaker"], "big": "panicroar", "small": ["save", "roar:linger", "hit", "breaker:power"]}}},
	"rogue": {"name": "盜賊", "role": "突襲．單體爆發", "hp": 25, "ac": 15, "hit": 6, "dmg": 4, "init": 5, "save": 3, "speed": 11.0, "sp": 4, "sneak": 2,
		"atk": [1, 6, MELEE], "skills": ["hide", "venom"], "alt": ["blink", "fan"], "color": Color("6a4fa8"), "weapon": "dagger",
		"links": ["speed", "sp", "dmg", "hit"],
		"paths": {"assassin": {"name": "刺客", "perk": "opener", "skills": ["ambush", "throat"], "big": "vanish", "small": ["hit", "ambush:reach", "init", "throat:thrift"]},
			"shadowdancer": {"name": "影舞者", "perk": "shadowblade", "skills": ["blink", "bind"], "big": "hitrun", "small": ["speed", "blink:reach", "sp", "bind:reach"]},
			"poisoner": {"name": "毒師", "perk": "toxic", "skills": ["smog", "rupture"], "big": "plague", "small": ["dmg", "smog:reach", "venom:linger", "rupture:power"]},
			"bladestorm": {"name": "千刃手", "perk": "forged", "skills": ["fan", "knives"], "big": "thousand", "small": ["dmg", "fan:reach", "hit", "knives:power"]}}},
	"ranger": {"name": "遊俠", "role": "遠程．控制與狙擊", "hp": 26, "ac": 14, "hit": 6, "dmg": 3, "init": 4, "save": 2, "speed": 10.0, "sp": 4,
		"atk": [1, 8, 16.0], "skills": ["snipe", "mark"], "alt": ["volley", "snare"], "color": Color("3f8a4a"), "weapon": "bow",
		"links": ["speed", "hit", "dmg", "sp"],
		"paths": {"beastmaster": {"name": "獸王", "perk": "pack", "skills": ["wolfcall", "packhunt"], "big": "wolfpack", "small": ["hp", "wolfcall:thrift", "sp", "packhunt:linger"]},
			"trapper": {"name": "陷阱師", "perk": "snared", "skills": ["snare", "oilshot"], "big": "quicksand", "small": ["speed", "snare:power", "mark:linger", "oilshot:reach"]},
			"sharpshooter": {"name": "神射手", "perk": "longshot", "skills": ["pierce", "blastarrow"], "big": "split", "small": ["hit", "pierce:reach", "snipe:power", "blastarrow:thrift"]},
			"warbow": {"name": "戰弓手", "perk": "suppress", "skills": ["volley", "rapid"], "big": "precision", "small": ["dmg", "volley:thrift", "sp", "rapid:thrift"]}}},
	"wizard": {"name": "法師", "role": "遠程．範圍傷害", "hp": 21, "ac": 13, "hit": 5, "dmg": 2, "init": 2, "save": 2, "speed": 9.0, "sp": 6,
		"atk": [1, 10, 16.0], "elem": "bolt", "skills": ["fireball", "missile"], "alt": ["missile", "wave"], "color": Color("2f68b8"), "weapon": "staff",
		"links": ["sp", "hit", "save", "dmg"],
		"paths": {"pyromancer": {"name": "炎術士", "perk": "pyro", "skills": ["firewall", "meteor"], "big": "combust", "small": ["dmg", "firewall:linger", "fireball:reach", "meteor:thrift"]},
			"arcanist": {"name": "奧術師", "perk": "homing", "skills": ["misty", "barrier"], "big": "phase", "small": ["speed", "misty:reach", "missile:power", "barrier:reach"]},
			"cryomancer": {"name": "霜術士", "perk": "chill", "skills": ["icelance", "blizzard"], "big": "absolute", "small": ["hit", "icelance:reach", "sp", "blizzard:thrift"]},
			"stormcaller": {"name": "雷術士", "perk": "numb", "skills": ["wave", "thunder"], "big": "chainbolt", "small": ["hp", "wave:force", "ac", "thunder:thrift"]}}},
	"cleric": {"name": "牧師", "role": "支援．治療與強化", "hp": 29, "ac": 16, "hit": 5, "dmg": 3, "init": 0, "save": 3, "speed": 9.0, "sp": 6,
		"atk": [1, 8, MELEE], "skills": ["cure", "word"], "alt": ["word", "bless"], "color": Color("d8cfae"), "weapon": "mace",
		"links": ["sp", "hit", "hp", "ac"],
		"paths": {"light": {"name": "光輝祭司", "perk": "grace", "skills": ["sanctum", "dawn"], "big": "holyland", "small": ["sp", "sanctum:linger", "cure:power", "dawn:thrift"]},
			"cantor": {"name": "聖詠者", "perk": "clarity", "skills": ["bless", "hymn"], "big": "intercede", "small": ["save", "bless:linger", "word:power", "hymn:reach"]},
			"war": {"name": "戰爭祭司", "perk": "zeal", "skills": ["smite", "crusade"], "big": "holywar", "small": ["dmg", "smite:power", "hit", "crusade:linger"]},
			"templar": {"name": "護教者", "perk": "backlash", "skills": ["guard", "bash"], "big": "bulwark", "small": ["ac", "guard:linger", "hp", "bash:force"]}}},
	"warlock": {"name": "邪術師", "role": "遠程．詛咒與聚怪", "hp": 24, "ac": 13, "hit": 5, "dmg": 3, "init": 2, "save": 2, "speed": 9.0, "sp": 5,
		"atk": [1, 10, 15.0], "elem": "dark", "skills": ["hex", "drain"], "alt": ["grasp", "dread"], "color": Color("7a2f86"), "weapon": "tome",
		"links": ["sp", "dmg", "hit", "hp"],
		"paths": {"summoner": {"name": "契約師", "perk": "soulfeast", "skills": ["imp", "pact"], "big": "sacrifice", "small": ["hp", "imp:thrift", "sp", "hp"]},
			"abyssal": {"name": "深淵使", "perk": "sticky", "skills": ["grasp", "crush"], "big": "gravity", "small": ["hit", "grasp:reach", "drain:power", "crush:thrift"]},
			"voidcaller": {"name": "虛空使", "perk": "doom", "skills": ["soulburst", "voidray"], "big": "contagion", "small": ["dmg", "soulburst:reach", "hex:linger", "voidray:thrift"]},
			"dreamer": {"name": "夢魘師", "perk": "nightmare", "skills": ["dread", "mindblast"], "big": "panicspread", "small": ["save", "dread:reach", "speed", "mindblast:power"]}}},
	"monk": {"name": "武僧", "role": "機動．連打與暈眩", "hp": 28, "ac": 15, "hit": 6, "dmg": 3, "init": 4, "save": 3, "speed": 12.0, "sp": 5,
		"atk": [1, 8, MELEE], "skills": ["flurry", "stunfist"], "alt": ["windstep", "palm"], "color": Color("d08a2e"), "weapon": "",
		"links": ["speed", "ac", "hp", "dmg"],
		"paths": {"windwalker": {"name": "御風者", "perk": "flow", "skills": ["shadowkick", "cyclone"], "big": "cloudstep", "small": ["speed", "shadowkick:reach", "hit", "cyclone:reach"]},
			"skydragon": {"name": "遊龍", "perk": "tailwind", "skills": ["windstep", "dragon"], "big": "traceless", "small": ["init", "flurry:power", "speed", "dragon:reach"]},
			"ironmonk": {"name": "金剛", "perk": "ironbody", "skills": ["meditate", "spiritline"], "big": "redirect", "small": ["hp", "meditate:power", "ac", "spiritline:thrift"]},
			"fistmaster": {"name": "拳宗", "perk": "pressure", "skills": ["palm", "legsweep"], "big": "through", "small": ["dmg", "palm:force", "stunfist:power", "legsweep:power"]}}},
}

## 寶石放出來的東西：不排進行動順序，也不算隊友
const PROPS := {
	"totem": {"name": "圖騰", "hp": 14, "ac": 10, "hit": 0, "dmg": 0, "init": 0, "save": 0, "speed": 0.0, "sp": 0, "atk": [0, 1, 0.0], "skills": [], "color": Color("d8b25c"), "weapon": "", "model": "props/lamp", "look": "barrel"},
	"decoy": {"name": "分身", "hp": 12, "ac": 12, "hit": 0, "dmg": 0, "init": 0, "save": 0, "speed": 0.0, "sp": 0, "atk": [0, 1, 0.0], "skills": [], "color": Color("6a4fa8"), "weapon": ""},
}

## cost 出場點數；from 最早場次；res 屬性倍率（小於 1 抗性、大於 1 弱點）；look 決定模型
const ENEMIES := {
	"goblin": {"name": "哥布林", "cost": 1.0, "from": 1, "hp": 13, "ac": 13, "hit": 4, "dmg": 2, "init": 3, "save": 1, "speed": 9.0, "sp": 0,
		"atk": [1, 6, MELEE], "skills": [], "color": Color("6f8f3a"), "weapon": "dagger", "size": 0.8, "look": "goblin"},
	"archer": {"name": "哥布林弓手", "cost": 1.2, "from": 1, "hp": 11, "ac": 12, "hit": 4, "dmg": 2, "init": 3, "save": 1, "speed": 9.0, "sp": 0,
		"atk": [1, 6, 14.0], "skills": [], "color": Color("9aa63c"), "weapon": "bow", "size": 0.8, "look": "goblin"},
	"wolf": {"name": "座狼", "wits": 1, "cost": 1.4, "from": 2, "hp": 16, "ac": 12, "hit": 4, "dmg": 2, "init": 4, "save": 1, "speed": 13.0, "sp": 0,
		"atk": [1, 6, MELEE], "skills": ["bite"], "color": Color("6b6f7a"), "weapon": "", "size": 0.9, "look": "wolf"},
	"orc": {"name": "獸人", "cost": 2.0, "from": 2, "hp": 26, "ac": 13, "hit": 5, "dmg": 3, "init": 1, "save": 2, "speed": 9.0, "sp": 0,
		"atk": [1, 10, MELEE], "skills": [], "color": Color("4c6e4a"), "weapon": "axe", "size": 1.1, "look": "orc"},
	"bomber": {"name": "火藥哥布林", "cost": 1.6, "from": 3, "hp": 14, "ac": 12, "hit": 4, "dmg": 2, "init": 2, "save": 1, "speed": 9.0, "sp": 2,
		"atk": [1, 6, MELEE], "skills": ["lob", "torch"], "perks": ["volatile"], "color": Color("a8642c"), "weapon": "", "size": 0.8, "look": "goblin"},
	"skeleton": {"name": "骷髏兵", "wits": 1, "cost": 1.2, "from": 4, "hp": 14, "ac": 13, "hit": 5, "dmg": 2, "init": 1, "save": 1, "speed": 9.0, "sp": 0,
		"atk": [1, 8, MELEE], "skills": [], "perks": ["undead"], "res": {"holy": 1.5, "poison": 0.0, "cold": 0.5}, "color": Color("d8d2bc"), "weapon": "sword", "size": 0.95, "look": "skeleton"},
	"shaman": {"name": "薩滿", "wits": 3, "style": "careful", "cost": 2.0, "from": 4, "hp": 18, "ac": 12, "hit": 5, "dmg": 2, "init": 2, "save": 3, "speed": 9.0, "sp": 3,
		"atk": [1, 8, 12.0], "elem": "bolt", "skills": ["mend", "warcry"], "color": Color("8a4f7d"), "weapon": "staff", "size": 0.95, "look": "goblin"},
	"spider": {"name": "巨蛛", "wits": 1, "cost": 2.0, "from": 5, "hp": 22, "ac": 13, "hit": 5, "dmg": 3, "init": 3, "save": 1, "speed": 11.0, "sp": 2,
		"atk": [1, 8, MELEE], "elem": "poison", "skills": ["web"], "res": {"poison": 0.5, "fire": 1.5}, "color": Color("3d3547"), "weapon": "", "size": 1.0, "look": "spider"},
	"warden": {"name": "獸人盾衛", "wits": 3, "style": "bold", "cost": 2.2, "from": 5, "hp": 30, "ac": 15, "hit": 5, "dmg": 2, "init": 0, "save": 3, "speed": 8.0, "sp": 1,
		"atk": [1, 8, MELEE], "skills": ["warcry"], "perks": ["aura", "sentinel"], "color": Color("5b6470"), "weapon": "shield", "size": 1.15, "look": "orc"},
	"necromancer": {"name": "死靈法師", "wits": 3, "style": "cold", "cost": 3.0, "from": 7, "hp": 22, "ac": 12, "hit": 6, "dmg": 2, "init": 2, "save": 3, "speed": 9.0, "sp": 3,
		"atk": [1, 8, 13.0], "elem": "dark", "skills": ["raise", "shadowbolt"], "res": {"dark": 0.5, "holy": 1.5}, "color": Color("3c2c52"), "weapon": "staff", "size": 1.0, "look": "robe"},
	"stalker": {"name": "暗影刺客", "cost": 2.4, "from": 7, "hp": 22, "ac": 15, "hit": 7, "dmg": 4, "init": 6, "save": 2, "speed": 11.0, "sp": 2, "sneak": 1,
		"atk": [1, 6, MELEE], "skills": ["lunge", "hide"], "color": Color("2c2a38"), "weapon": "dagger", "size": 1.0, "look": "hood"},
	"salamander": {"name": "火蜥蜴", "wits": 1, "panic": "rage", "cost": 2.4, "from": 8, "hp": 28, "ac": 13, "hit": 6, "dmg": 3, "init": 2, "save": 2, "speed": 10.0, "sp": 2,
		"atk": [1, 8, MELEE], "elem": "fire", "skills": ["hellfire"], "perks": ["ember"], "res": {"fire": 0.0, "cold": 1.5}, "color": Color("d2461c"), "weapon": "", "size": 1.0, "look": "lizard"},
	"wraith": {"name": "霜魂", "cost": 2.6, "from": 9, "hp": 24, "ac": 14, "hit": 6, "dmg": 3, "init": 4, "save": 3, "speed": 11.0, "sp": 2,
		"atk": [1, 8, MELEE], "elem": "cold", "skills": ["frostbreath"], "perks": ["undead", "flying", "frost"], "res": {"phys": 0.6, "cold": 0.0, "poison": 0.0, "holy": 1.5, "fire": 1.25}, "color": Color("9fd6ea"), "weapon": "", "size": 1.05, "look": "ghost"},
	"troll": {"name": "巨魔", "wits": 1, "panic": "rage", "cost": 3.2, "from": 10, "hp": 48, "ac": 13, "hit": 6, "dmg": 4, "init": 1, "save": 3, "speed": 10.0, "sp": 1,
		"atk": [1, 12, 2.2], "skills": ["slam"], "perks": ["regrow"], "res": {"fire": 1.5}, "color": Color("4f7f78"), "weapon": "", "size": 1.35, "look": "brute"},
	"cutpurse": {"name": "哥布林扒手", "cost": 1.3, "from": 3, "hp": 14, "ac": 14, "hit": 5, "dmg": 1, "init": 5, "save": 2, "speed": 11.0, "sp": 1,
		"atk": [1, 6, MELEE], "skills": [], "perks": ["thief"], "color": Color("c0a24a"), "weapon": "dagger", "size": 0.8, "look": "goblin"},
	"slime": {"name": "軟泥怪", "wits": 1, "panic": "rage", "cost": 1.8, "from": 4, "hp": 24, "ac": 10, "hit": 4, "dmg": 2, "init": 0, "save": 1, "speed": 7.0, "sp": 0,
		"atk": [1, 6, MELEE], "elem": "poison", "skills": [], "perks": ["mitosis"], "res": {"phys": 0.75, "poison": 0.0, "fire": 1.5, "cold": 1.25}, "color": Color("5fae3a"), "weapon": "", "size": 1.1, "look": "slime"},
	"hound": {"name": "地獄犬", "wits": 1, "cost": 1.9, "from": 6, "hp": 21, "ac": 13, "hit": 5, "dmg": 3, "init": 5, "save": 2, "speed": 13.0, "sp": 0,
		"atk": [1, 8, MELEE], "elem": "fire", "skills": ["bite"], "perks": ["ember"], "res": {"fire": 0.0, "cold": 1.5}, "color": Color("6e2418"), "weapon": "", "size": 1.0, "look": "wolf"},
	"crossbow": {"name": "獸人弩手", "cost": 2.2, "from": 6, "hp": 24, "ac": 13, "hit": 6, "dmg": 3, "init": 2, "save": 2, "speed": 8.0, "sp": 1,
		"atk": [1, 10, 15.0], "skills": [], "perks": ["longshot"], "color": Color("7a6a3a"), "weapon": "bow", "size": 1.08, "look": "orc"},
	"priest": {"name": "黑袍祭司", "wits": 3, "style": "careful", "cost": 2.6, "from": 8, "hp": 24, "ac": 13, "hit": 6, "dmg": 2, "init": 2, "save": 4, "speed": 9.0, "sp": 4,
		"atk": [1, 8, 12.0], "elem": "dark", "skills": ["mend", "hex"], "perks": ["shelter"], "res": {"dark": 0.5, "holy": 1.25}, "color": Color("5a2f38"), "weapon": "tome", "size": 1.0, "look": "robe"},
	"gargoyle": {"name": "石像鬼", "cost": 2.7, "from": 10, "hp": 32, "ac": 15, "hit": 6, "dmg": 3, "init": 3, "save": 3, "speed": 11.0, "sp": 2,
		"atk": [1, 10, MELEE], "skills": ["leap"], "perks": ["flying", "steadfast"], "res": {"phys": 0.75, "poison": 0.0, "bolt": 1.5}, "color": Color("7c8088"), "weapon": "", "size": 1.1, "look": "demon"},
	"golem": {"name": "石魔像", "wits": 1, "panic": "rage", "cost": 3.4, "from": 12, "hp": 54, "ac": 14, "hit": 6, "dmg": 4, "init": -1, "save": 2, "speed": 7.0, "sp": 1,
		"atk": [1, 12, 2.2], "skills": ["slam"], "perks": ["steadfast", "ironbody"], "res": {"poison": 0.0, "bolt": 1.5, "cold": 1.25}, "color": Color("857a68"), "weapon": "", "size": 1.4, "look": "brute"},
	"banshee": {"name": "女妖", "cost": 2.7, "from": 12, "hp": 24, "ac": 14, "hit": 7, "dmg": 3, "init": 4, "save": 4, "speed": 10.0, "sp": 3,
		"atk": [1, 8, 10.0], "elem": "dark", "skills": ["dread", "mindblast"], "perks": ["undead", "flying"], "res": {"phys": 0.6, "dark": 0.0, "poison": 0.0, "holy": 1.5}, "color": Color("b79ae0"), "weapon": "", "size": 1.0, "look": "ghost"},
	"bloodknight": {"name": "血騎士", "cost": 3.2, "from": 13, "hp": 38, "ac": 16, "hit": 7, "dmg": 4, "init": 3, "save": 3, "speed": 9.0, "sp": 3, "leech": 6,
		"atk": [1, 10, MELEE], "skills": ["charge", "execute"], "res": {"dark": 0.5, "holy": 1.5}, "color": Color("8c1c26"), "weapon": "sword", "size": 1.1, "look": "fighter"},
	# 首領：半血後狂暴
	"ogre": {"name": "食人魔酋長", "cost": 4.0, "boss": true, "from": 3, "hp": 62, "ac": 12, "hit": 6, "dmg": 4, "init": 0, "save": 3, "speed": 9.0, "sp": 3,
		"atk": [2, 8, 2.4], "skills": ["slam"], "color": Color("a8794f"), "weapon": "mace", "size": 1.55, "look": "brute"},
	"demon": {"name": "炎魔", "wits": 3, "style": "bold", "cost": 4.0, "boss": true, "from": 6, "hp": 42, "ac": 13, "hit": 6, "dmg": 3, "init": 3, "save": 4, "speed": 10.0, "sp": 3,
		"atk": [2, 6, 2.4], "elem": "fire", "skills": ["hellfire"], "res": {"fire": 0.0, "cold": 1.5, "holy": 1.25}, "color": Color("a8201a"), "weapon": "sword", "size": 1.5, "look": "demon"},
	"lich": {"name": "巫妖", "wits": 3, "style": "cold", "cost": 4.0, "boss": true, "from": 9, "hp": 50, "ac": 14, "hit": 7, "dmg": 3, "init": 4, "save": 5, "speed": 9.0, "sp": 6,
		"atk": [2, 6, 15.0], "elem": "dark", "skills": ["raise", "shadowbolt", "misty"], "perks": ["undead"], "res": {"dark": 0.0, "poison": 0.0, "cold": 0.5, "holy": 1.5}, "color": Color("4b2f73"), "weapon": "staff", "size": 1.35, "look": "lich"},
	"minotaur": {"name": "牛頭人", "cost": 4.0, "boss": true, "from": 12, "hp": 74, "ac": 13, "hit": 7, "dmg": 5, "init": 2, "save": 3, "speed": 11.0, "sp": 4,
		"atk": [2, 8, 2.4], "skills": ["goring", "slam"], "perks": ["crusher"], "color": Color("6e3f2a"), "weapon": "axe", "size": 1.6, "look": "bull"},
	"drake": {"name": "霜翼飛龍", "wits": 3, "style": "bold", "cost": 4.0, "boss": true, "from": 12, "hp": 78, "ac": 15, "hit": 7, "dmg": 5, "init": 3, "save": 4, "speed": 12.0, "sp": 5,
		"atk": [2, 8, 2.6], "elem": "cold", "skills": ["frostbreath"], "perks": ["flying"], "res": {"cold": 0.0, "fire": 1.5}, "color": Color("4e8fb5"), "weapon": "", "size": 1.5, "look": "drake"},
	"matron": {"name": "蛛后", "wits": 1, "cost": 4.0, "boss": true, "from": 3, "hp": 56, "ac": 12, "hit": 6, "dmg": 3, "init": 3, "save": 3, "speed": 10.0, "sp": 4,
		"atk": [2, 6, 2.4], "elem": "poison", "skills": ["web"], "res": {"poison": 0.0, "fire": 1.5}, "color": Color("5a2440"), "weapon": "", "size": 1.6, "look": "spider"},
	"warlord": {"name": "獸人督軍", "wits": 3, "style": "bold", "cost": 4.0, "boss": true, "from": 6, "hp": 50, "ac": 13, "hit": 6, "dmg": 4, "init": 2, "save": 3, "speed": 9.0, "sp": 4,
		"atk": [2, 6, 2.4], "skills": ["charge", "warcry"], "perks": ["warbanner"], "color": Color("8a3a24"), "weapon": "axe", "size": 1.45, "look": "orc"},
	"archmage": {"name": "墮落大法師", "wits": 3, "style": "cold", "cost": 4.0, "boss": true, "from": 9, "hp": 54, "ac": 14, "hit": 7, "dmg": 3, "init": 5, "save": 5, "speed": 9.0, "sp": 7,
		"atk": [2, 6, 15.0], "elem": "bolt", "skills": ["missile", "icelance", "misty"], "res": {"bolt": 0.0, "fire": 0.5, "cold": 0.5}, "color": Color("4a2668"), "weapon": "staff", "size": 1.3, "look": "wizard"},
	"reaper": {"name": "死神", "wits": 3, "style": "cold", "cost": 4.0, "boss": true, "from": 12, "hp": 64, "ac": 15, "hit": 8, "dmg": 5, "init": 6, "save": 4, "speed": 11.0, "sp": 5,
		"atk": [2, 8, 2.6], "elem": "dark", "skills": ["execute", "dread"], "perks": ["undead", "flying"], "res": {"phys": 0.8, "dark": 0.0, "poison": 0.0, "holy": 1.5}, "color": Color("23262e"), "weapon": "scythe", "size": 1.5, "look": "robe"},
	"champion": {"name": "不敗冠軍", "wits": 3, "style": "bold", "cost": 4.0, "boss": true, "from": 15, "hp": 82, "ac": 16, "hit": 8, "dmg": 5, "init": 4, "save": 5, "speed": 10.0, "sp": 7,
		"atk": [2, 8, 2.4], "skills": ["double", "charge", "taunt"], "color": Color("b8862c"), "weapon": "sword", "size": 1.4, "look": "fighter"},
	# 不會自然出場
	"packwolf": {"name": "夥伴座狼", "cost": 99.0, "from": 999, "hp": 18, "ac": 13, "hit": 5, "dmg": 3, "init": 4, "save": 2, "speed": 13.0, "sp": 0,
		"atk": [1, 8, MELEE], "skills": ["bite"], "color": Color("9a8f80"), "weapon": "", "size": 0.9, "look": "wolf"},
	"imp": {"name": "小惡魔", "cost": 99.0, "from": 999, "hp": 14, "ac": 14, "hit": 5, "dmg": 2, "init": 4, "save": 2, "speed": 11.0, "sp": 0,
		"atk": [1, 6, MELEE], "elem": "fire", "skills": ["firebolt"], "perks": ["flying"], "res": {"fire": 0.0}, "color": Color("b5342f"), "weapon": "", "size": 0.65, "look": "demon"},
	"slimelet": {"name": "小軟泥", "wits": 1, "cost": 99.0, "from": 999, "hp": 8, "ac": 11, "hit": 4, "dmg": 0, "init": 1, "save": 1, "speed": 8.0, "sp": 0,
		"atk": [1, 4, MELEE], "elem": "poison", "skills": [], "res": {"phys": 0.75, "poison": 0.0, "fire": 1.5, "cold": 1.25}, "color": Color("7cc850"), "weapon": "", "size": 0.65, "look": "slime"},
	"spiderling": {"name": "幼蛛", "wits": 1, "cost": 99.0, "from": 999, "hp": 9, "ac": 12, "hit": 4, "dmg": 1, "init": 4, "save": 1, "speed": 11.0, "sp": 0,
		"atk": [1, 6, MELEE], "elem": "poison", "skills": [], "res": {"poison": 0.5, "fire": 1.5}, "color": Color("6a4258"), "weapon": "", "size": 0.6, "look": "spider"},
	"phantom": {"name": "鏡影", "wits": 2, "cost": 99.0, "from": 999, "hp": 9, "ac": 13, "hit": 5, "dmg": 1, "init": 4, "save": 2, "speed": 9.0, "sp": 0,
		"atk": [1, 8, 14.0], "elem": "bolt", "skills": [], "perks": ["ethereal"], "color": Color("6f8fd8"), "weapon": "staff", "size": 1.1, "look": "wizard"},
	"barrel": {"name": "火藥桶", "cost": 99.0, "from": 999, "hp": 6, "ac": 6, "hit": 0, "dmg": 0, "init": 0, "save": 0, "speed": 0.0, "sp": 0,
		"atk": [1, 1, 0.0], "skills": [], "perks": ["volatile"], "color": Color("8a5a34"), "weapon": "", "size": 0.9, "look": "barrel"},
}
## 首領半血後，在下一個回合交替時爆發一次
## 敵人的智力，沒寫 wits 的是 2。3 會對比自己笨的同伴下命令
const WITS := {
	1: {"name": "憑本能", "desc": "撲向近的目標，命令只聽懂一半。"},
	2: {"name": "懂戰術", "desc": "會挑位置、先鋪墊再出手、把人推下高台，遠程打完會躲開。"},
	3: {"name": "會指揮", "desc": "會對較笨的同伴下命令。暈眩或倒下時命令失效。"},
}

## 指揮官的個性（敵人資料的 style），決定愛下哪種命令
const STYLES := {
	"careful": {"name": "謹慎", "desc": "先叫弓手搶高台，有人受傷就叫回身邊。"},
	"bold": {"name": "好戰", "desc": "只會叫人全力壓上，從不求救。"},
	"cold": {"name": "冷血", "desc": "有人靠近就叫手下來擋，炸到手下也不在乎。"},
}

## 固定搭配的敵隊。plan 是最合拍的戰術
const SQUADS := {
	"gang": {"name": "哥布林幫", "desc": "兩把匕首掩護兩把弓。", "foes": ["goblin", "goblin", "archer", "archer"], "plan": "kite"},
	"raid": {"name": "獸人突擊隊", "desc": "座狼先撲，獸人隨後就到。", "foes": ["orc", "orc", "wolf"], "plan": "rush"},
	"sappers": {"name": "爆破隊", "desc": "先潑油，再點火。", "foes": ["bomber", "bomber", "archer"], "plan": "lure"},
	"phalanx": {"name": "盾牆弓陣", "desc": "盾衛擋在前面，弓手在後面射。", "foes": ["warden", "archer", "archer"], "plan": "kite"},
	"nest": {"name": "蛛巢", "desc": "蛛網定住你，薩滿在後面撐著。", "foes": ["spider", "spider", "shaman"], "plan": "hold"},
	"graves": {"name": "亡者行列", "desc": "骷髏擋路，死靈法師越召越多。", "foes": ["necromancer", "skeleton", "skeleton"], "plan": "hold"},
	"blades": {"name": "暗殺小隊", "desc": "刺客直接閃到後排身邊。", "foes": ["stalker", "stalker", "archer"], "plan": "hunt"},
	"beasts": {"name": "馴獸隊", "desc": "薩滿趕著巨魔上，治好了再來。", "foes": ["troll", "shaman"], "plan": "rush"},
	"thieves": {"name": "扒手幫", "desc": "摸走你的金幣，弓手在後面掩護。", "foes": ["cutpurse", "cutpurse", "archer"], "plan": "hunt"},
	"ooze": {"name": "沼澤來客", "desc": "軟泥越砍越多，火藥哥布林趁亂丟火。", "foes": ["slime", "slime", "bomber"], "plan": "lure"},
	"pyre": {"name": "獵火隊", "desc": "地獄犬咬住你，弩手在遠處補箭。", "foes": ["hound", "hound", "crossbow"], "plan": "rush"},
	"cult": {"name": "黑袍教團", "desc": "祭司詛咒你、治好手下，骷髏擋在前面。", "foes": ["priest", "skeleton", "stalker"], "plan": "hold"},
	"statues": {"name": "石衛", "desc": "推不動的石像鬼與魔像慢慢壓上來。", "foes": ["golem", "gargoyle"], "plan": "hold"},
	"crimson": {"name": "血誓騎士團", "desc": "血騎士越打越有精神，祭司替他擋傷害。", "foes": ["bloodknight", "priest"], "plan": "rush"},
	"haunt": {"name": "亡魂合唱", "desc": "女妖嚇散隊伍，霜魂再逐一凍住。", "foes": ["banshee", "wraith"], "plan": "hunt"},
}
const SQUAD_ODDS := 0.6

## 敵隊這場的打法，寫在合約卡上。憑本能的敵人不照做；tip 是玩家的破法
const TACTICS := {
	"hold": {"name": "死守", "icon": "shield", "desc": "占住高台等你過去。", "tip": "把他們推下高台，或用火和毒逼出來。拖過五回合，或在遠處打痛他們，就會衝出來。"},
	"hunt": {"name": "獵殺後排", "icon": "target", "desc": "繞過前排，直撲遠程和治療者。", "tip": "把後排圍在中間，他們硬闖時會挨藉機攻擊。"},
	"kite": {"name": "消耗", "icon": "arrows", "desc": "遠程邊打邊退，近戰擋在前面。", "tip": "用突進、定身抓住遠程，或躲到柱子後面斷視線。"},
	"rush": {"name": "速攻", "icon": "boot", "desc": "開場全力壓上，第一回合移動 +2。", "tip": "先架好防線，用地面效果擋路，讓他們分批到。"},
	"lure": {"name": "誘敵", "icon": "bomb", "desc": "多擺火藥桶，躲在後面引你靠近。", "tip": "從遠處先引爆，或等他們忍不住衝出來。"},
}

const PHASES := {
	"ogre": {"name": "召集部下", "desc": "叫來兩名哥布林，並震開身邊的人"},
	"demon": {"name": "烈焰噴發", "desc": "四周地面燃起大火"},
	"lich": {"name": "死者甦醒", "desc": "召喚兩具骷髏，並得到護盾"},
	"minotaur": {"name": "裂地踐踏", "desc": "震倒 6 公尺內豁免失敗的人"},
	"drake": {"name": "暴風雪", "desc": "你們腳邊的地面結成冰"},
	"matron": {"name": "孵化", "desc": "卵囊裂開，爬出三隻幼蛛"},
	"warlord": {"name": "血性戰吼", "desc": "所有手下多一個動作並狂怒"},
	"archmage": {"name": "鏡影分身", "desc": "造出兩個會施法的鏡影，自己得到護盾"},
	"reaper": {"name": "收割時刻", "desc": "生命不到一半的人受到重創"},
	"champion": {"name": "冠軍的意志", "desc": "甩掉所有負面狀態，恢復兩成生命"},
}
## 第 3、6、9、12 場各從一組裡抽一個，第 15 場固定是冠軍戰，之後全部都可能
const BOSS_ORDER := [["ogre", "matron"], ["demon", "warlord"], ["lich", "archmage"], ["minotaur", "reaper", "drake"], ["champion"]]

## 敵人升到這一級就學會：技能（同時能量 +2）或被動。首領出場時等級已經不低，所以 4、6 級才學
const RANKS := {
	"goblin": {2: "venom", 4: "pack"}, "archer": {2: "snare", 4: "snipe"}, "wolf": {2: "pack", 4: "packhunt"},
	"orc": {2: "charge", 4: "rage"}, "bomber": {2: "smog", 4: "hellfire"}, "skeleton": {2: "trip", 4: "execute"},
	"shaman": {2: "hex", 4: "dread"}, "spider": {2: "toxic", 4: "leap"}, "warden": {2: "taunt", 4: "wall"},
	"necromancer": {2: "drain", 4: "grasp"}, "stalker": {2: "opener", 4: "throat"}, "salamander": {2: "pyro", 4: "whirl"},
	"wraith": {2: "chill", 4: "dread"}, "troll": {2: "bloodied", 4: "quake"},
	"ogre": {4: "roar", 6: "quake"}, "demon": {4: "firewall", 6: "leap"}, "lich": {4: "drain", 6: "grasp"},
	"minotaur": {4: "roar", 6: "quake"}, "drake": {4: "icelance", 6: "roar"},
	"cutpurse": {2: "opener", 4: "lunge"}, "slime": {2: "toxic", 4: "steadfast"}, "hound": {2: "pack", 4: "firetrail"},
	"crossbow": {3: "pierce", 5: "snipe"}, "priest": {4: "shadowbolt", 6: "dread"}, "gargoyle": {5: "trip", 7: "roar"},
	"golem": {5: "quake", 7: "crusher"}, "banshee": {5: "hex", 7: "roar"}, "bloodknight": {6: "bloodcut", 8: "keen"},
	"matron": {4: "leap", 6: "toxic"}, "warlord": {4: "roar", 6: "whirl"}, "archmage": {4: "fireball", 6: "blizzard"},
	"reaper": {5: "drain", 7: "grasp"}, "champion": {6: "execute", 8: "whirl"},
}

## 精英詞綴。一個精英可以疊很多個（`affix_count`），生命加成相加、不相乘
## perk、skill 是附帶的被動與技能；shield 開場護盾占生命幾成；res 改抗性；need 限近戰或遠程；mob 表示首領不會有
const AFFIXES := {
	"giant": {"name": "巨大的", "hp": 1.5, "dmg": 2, "size": 1.2, "mob": true, "desc": "生命多五成，傷害 +2。"},
	"swift": {"name": "迅捷的", "hp": 1.15, "speed": 4.0, "init": 6, "ac": 1, "desc": "移動 +4、先攻 +6、防禦 +1。"},
	"vampiric": {"name": "嗜血的", "hp": 1.25, "leech": 6, "dmg": 1, "desc": "武器命中時恢復 6 生命，傷害 +1。"},
	"armored": {"name": "重甲的", "hp": 1.2, "ac": 3, "desc": "防禦 +3。"},
	"explosive": {"name": "爆裂的", "hp": 1.2, "perk": "volatile", "dmg": 1},
	"thorny": {"name": "帶刺的", "hp": 1.3, "perk": "thorns"},
	"brutal": {"name": "殘暴的", "hp": 1.1, "dmg": 3, "desc": "傷害 +3。"},
	"precise": {"name": "精確的", "hp": 1.1, "hit": 3, "desc": "命中 +3，技能也更難豁免。"},
	"deadly": {"name": "致命的", "hp": 1.1, "perk": "keen"},
	"burning": {"name": "引火的", "hp": 1.1, "perk": "ember"},
	"chilling": {"name": "凍傷的", "hp": 1.1, "perk": "frost"},
	"venomous": {"name": "猛毒的", "hp": 1.1, "perk": "toxic"},
	"shielded": {"name": "緩衝的", "shield": 0.35, "desc": "開場就有生命三成五的護盾值。"},
	"prismatic": {"name": "稜彩的", "hp": 1.1, "res": {"fire": 0.6, "cold": 0.6, "bolt": 0.6, "poison": 0.6, "holy": 0.6, "dark": 0.6}, "desc": "物理以外的傷害減四成。"},
	"hydra": {"name": "再生的", "hp": 1.1, "perk": "regrow"},
	"stony": {"name": "石皮的", "hp": 1.15, "perk": "steadfast"},
	"unbound": {"name": "無咒的", "hp": 1.15, "perk": "unbound"},
	"reborn": {"name": "不滅的", "perk": "phoenix", "mob": true},
	"frenzied": {"name": "激怒的", "hp": 1.1, "perk": "frenzy", "mob": true},
	"blazing": {"name": "火痕的", "hp": 1.1, "perk": "firetrail", "res": {"fire": 0.0}},
	"frozen": {"name": "冰痕的", "hp": 1.1, "perk": "icetrail"},
	"lurking": {"name": "閃現的", "hp": 1.1, "skill": "lunge", "need": "near", "mob": true},
	"charged": {"name": "電極的", "hp": 1.15, "perk": "nova", "need": "near"},
	"leading": {"name": "領軍的", "hp": 1.15, "perk": "warbanner"},
	"sheltering": {"name": "庇護的", "hp": 1.15, "perk": "shelter"},
	"blighted": {"name": "凋零的", "hp": 1.15, "perk": "blight"},
	"ethereal": {"name": "縹緲的", "hp": 1.1, "perk": "ethereal", "mob": true},
	"draining": {"name": "吸能的", "hp": 1.1, "perk": "manaburn"},
	"splitting": {"name": "分裂的", "hp": 1.1, "perk": "split", "need": "far"},
	"withered": {"name": "凋落的", "perk": "brood", "mob": true},
}

const ITEMS := {
	"heal": {"name": "治療藥水", "icon": "potion", "price": 50, "cost": "b", "rng": 10.0, "tgt": "ally", "kind": "auto", "heal": true, "n": 6, "d": 6, "elem": "holy", "desc": "大量恢復生命，可以丟給遠處的隊友，也能救起倒下的人。"},
	"ether": {"name": "能量藥水", "icon": "ether", "price": 50, "cost": "b", "tgt": "self", "kind": "auto", "gain": 4, "elem": "cold", "desc": "恢復自己 4 點能量。"},
	"bomb": {"name": "火焰瓶", "icon": "bomb", "price": 50, "cost": "b", "rng": 12.0, "tgt": "ground", "r": 3.0, "kind": "save", "n": 5, "d": 6, "elem": "fire", "surf": ["fire", 2], "desc": "大爆炸並留下火焰，敵我都會受傷。丟完還能攻擊。"},
	"oil": {"name": "油罐", "icon": "jug", "price": 25, "cost": "b", "rng": 12.0, "tgt": "ground", "r": 4.0, "kind": "auto", "foes": true, "fx": ["slow", 2], "surf": ["oil", 4], "ai": 1.0, "desc": "潑出油漬，使敵人緩速。碰到火會整片燒起來。"},
	"haste": {"name": "加速藥水", "icon": "hourglass", "price": 80, "cost": "b", "rng": 10.0, "tgt": "ally", "kind": "auto", "fx": ["haste", 3], "elem": "bolt", "ai": 5.0, "desc": "3 回合內每回合多一個動作，可以丟給遠處的隊友。"},
	"scroll": {"name": "護盾卷軸", "icon": "scroll", "price": 60, "cost": "b", "tgt": "self", "r": 8.0, "kind": "auto", "allies": true, "temp": 18, "elem": "holy", "ai": 2.0, "desc": "周圍所有隊友獲得 18 點以上的護盾值，等級越高越多。"},
	"antidote": {"name": "聖水", "icon": "vial", "price": 30, "cost": "b", "tgt": "self", "r": 8.0, "kind": "auto", "allies": true, "purge": true, "temp": 5, "elem": "holy", "ai": 1.0, "desc": "清除周圍所有隊友的負面狀態，並給少量護盾值。"},
	"flash": {"name": "閃光彈", "icon": "flash", "price": 75, "cost": "b", "rng": 11.0, "tgt": "ground", "r": 3.0, "kind": "save", "foes": true, "fx": ["stun", 1], "elem": "bolt", "ai": 6.0, "need": "sober", "desc": "範圍內豁免失敗的敵人暈眩一回合。對首領無效。"},
	"smoke": {"name": "煙霧彈", "icon": "smoke", "price": 60, "cost": "b", "tgt": "self", "r": 3.5, "kind": "auto", "allies": true, "fx": ["hidden", 2], "ai": 2.0, "need": "waves", "desc": "自己與身邊隊友隱身，敵人無法指定，直到出手。"},
}

## 裝備種類。worn 是身上的欄位順序，戒指有兩格；stats 是可能出現的數值詞條，perks 是稀有裝的特效詞條
const WORN := {"head": "頭盔", "chest": "胸甲", "belt": "腰帶", "feet": "鞋子", "hands": "手套", "weapon": "武器", "ring1": "戒指", "ring2": "戒指", "neck": "項鍊"}
const SLOTS := {
	"head": {"name": "頭盔", "icon": "helm", "stats": ["max_hp", "save", "hit", "init", "max_sp"], "perks": ["soulfeast", "coat_dark", "firstmover"]},
	"chest": {"name": "胸甲", "icon": "plate", "stats": ["ac", "max_hp", "start_temp", "save"], "perks": ["thorns", "coat_fire", "coat_cold", "ironbody"]},
	"belt": {"name": "腰帶", "icon": "belt", "stats": ["max_hp", "shove_far", "start_temp", "dmg"], "perks": ["alchemist", "coat_poison", "crusher"]},
	"feet": {"name": "戰靴", "icon": "boot", "stats": ["speed", "init", "ac"], "perks": ["flow", "coat_fire", "coat_cold"]},
	"hands": {"name": "手套", "icon": "glove", "stats": ["hit", "crit", "leech", "shove_far", "dmg"], "perks": ["ember", "frost", "toxic", "keen"]},
	"weapon": {"name": "武器", "icon": "sword", "stats": ["dmg", "hit", "crit", "leech"], "perks": ["ember", "frost", "toxic", "keen", "giantbane"]},
	"ring": {"name": "戒指", "icon": "ring", "stats": ["hit", "dmg", "ac", "save", "max_sp", "leech", "crit"], "perks": ["reaper", "giantbane", "bloodied", "opener"]},
	"neck": {"name": "項鍊", "icon": "amulet", "stats": ["max_sp", "cure", "area", "save", "max_hp"], "perks": ["phoenix", "soulfeast", "opener"]},
}
const WEAPON_NAME := {"fighter": "長劍", "barbarian": "戰斧", "rogue": "匕首", "ranger": "長弓", "wizard": "法杖", "cleric": "戰錘", "warlock": "魔典", "monk": "拳套"}

## 數值詞條：t 由 T1（最強）排到最弱，每級是數值範圍，級與級不能重疊，因為級別是由數值反查的
const STATS := {
	"dmg": {"name": "傷害", "word": "鋒利", "t": [[4, 4], [3, 3], [2, 2], [1, 1]]},
	"hit": {"name": "命中", "word": "精準", "t": [[3, 3], [2, 2], [1, 1]]},
	"ac": {"name": "防禦", "word": "堅固", "t": [[3, 3], [2, 2], [1, 1]]},
	"max_hp": {"name": "最大生命", "word": "強健", "t": [[17, 20], [13, 16], [9, 12], [6, 8], [3, 5]]},
	"max_sp": {"name": "最大能量", "word": "奧祕", "t": [[3, 3], [2, 2], [1, 1]]},
	"save": {"name": "豁免", "word": "虔誠", "t": [[4, 4], [3, 3], [2, 2], [1, 1]]},
	"init": {"name": "先攻", "word": "迅捷", "t": [[6, 7], [4, 5], [2, 3]]},
	"speed": {"name": "移動", "word": "輕盈", "t": [[3, 3], [2, 2], [1, 1]]},
	"leech": {"name": "命中吸血", "word": "嗜血", "t": [[3, 3], [2, 2], [1, 1]]},
	"crit": {"name": "重擊傷害", "word": "致命", "t": [[15, 18], [12, 14], [9, 11], [6, 8], [3, 5]]},
	"start_temp": {"name": "開場護盾", "word": "守護", "t": [[15, 18], [12, 14], [9, 11], [6, 8], [3, 5]]},
	"shove_far": {"name": "推開距離", "word": "沉重", "t": [[3, 3], [2, 2], [1, 1]]},
	"cure": {"name": "治療量", "word": "慈悲", "t": [[10, 12], [8, 9], [6, 7], [4, 5], [2, 3]]},
	"area": {"name": "技能半徑", "word": "遼闊", "t": [[0.8, 1.0], [0.6, 0.7], [0.4, 0.5], [0.2, 0.3]]},
	"reach": {"name": "遠程射程", "word": "遠望", "t": [[5, 6], [3, 4], [1, 2]]},
}
const T1_ROUND := 12 # 打贏幾場後才會出 T1；中間各級平均分布在這之前
const RARES := [
	{"name": "普通", "color": Color("c9c2b4"), "price": 30, "stats": 1},
	{"name": "魔法", "color": Color("6fb7f0"), "price": 60, "stats": 2},
	{"name": "稀有", "color": Color("f2d04e"), "price": 110, "stats": 2}, # 再加一條特效
	{"name": "傳奇", "color": Color("ff9440"), "price": 150, "stats": 1}, # 再加獨特效果
]
## 這些特效詞條要先解鎖才會出現
const GATED := {"toxic": {"need": "venom"}, "crusher": {"need": "ram"}, "ironbody": {"need": "iron"}}

## 傳奇裝備：改變打法，數值不一定贏過稀有。perk 或 skill 二選一（套裝都沒有）；cls 限定職業，path 是它配合的流派；mods 是固定附帶的數值
const LEGENDS := {
	"bulwark": {"name": "不動壁壘", "slot": "chest", "cls": "fighter", "path": "guardian", "perk": "unmoved"},
	"duel": {"name": "決鬥者之約", "slot": "weapon", "cls": "fighter", "path": "duelist", "perk": "duel"},
	"debt": {"name": "血債", "slot": "weapon", "cls": "barbarian", "path": "berserker", "perk": "debt"},
	"landslide": {"name": "山崩戰靴", "slot": "feet", "cls": "barbarian", "path": "earthshaker", "perk": "landslide", "mods": {"shove_far": 2}},
	"silent": {"name": "無聲", "slot": "weapon", "cls": "rogue", "path": "assassin", "perk": "silent"},
	"plague": {"name": "疫病之手", "slot": "hands", "cls": "rogue", "path": "poisoner", "perk": "epidemic"},
	"alpha": {"name": "狼王項圈", "slot": "neck", "cls": "ranger", "path": "beastmaster", "perk": "alpha"},
	"farshot": {"name": "千里眼", "slot": "weapon", "cls": "ranger", "path": "sharpshooter", "perk": "farshot", "mods": {"reach": 4}},
	"inferno": {"name": "焚世", "slot": "weapon", "cls": "wizard", "path": "pyromancer", "perk": "inferno"},
	"shatter": {"name": "永凍之冠", "slot": "head", "cls": "wizard", "path": "cryomancer", "perk": "shatter"},
	"overflow": {"name": "聖者之淚", "slot": "neck", "cls": "cleric", "path": "light", "perk": "overflow"},
	"judgement": {"name": "審判之槌", "slot": "weapon", "cls": "cleric", "path": "war", "perk": "judgement"},
	"soulchain": {"name": "靈魂鎖鏈", "slot": "belt", "cls": "warlock", "path": "summoner", "perk": "soulchain"},
	"whisper": {"name": "低語之書", "slot": "weapon", "cls": "warlock", "path": "voidcaller", "perk": "whisper"},
	"cloudstep": {"name": "踏雲履", "slot": "feet", "cls": "monk", "path": "windwalker", "perk": "skywalk"},
	"riposte": {"name": "金剛拳套", "slot": "weapon", "cls": "monk", "path": "ironmonk", "perk": "riposte"},
	"mask": {"name": "無面者", "slot": "head", "skill": "mirage"},
	"martyr": {"name": "殉道者胸甲", "slot": "chest", "perk": "martyr", "mods": {"ac": -1}},
	"titan": {"name": "巨人腰帶", "slot": "belt", "perk": "titan", "mods": {"max_hp": 16, "speed": -3}},
	"bandolier": {"name": "煉金師掛帶", "slot": "belt", "perk": "bandolier"},
	"passage": {"name": "穿影靴", "slot": "feet", "skill": "passage", "mods": {"speed": -2}},
	"firebrand": {"name": "盜火者", "slot": "hands", "perk": "firebrand"},
	"comet": {"name": "墜星指環", "slot": "ring", "skill": "starfall"},
	"glass": {"name": "玻璃指環", "slot": "ring", "perk": "glass"},
	"miser": {"name": "守財奴之戒", "slot": "ring", "perk": "miser", "mods": {"max_hp": -5}},
	"twin": {"name": "雙子指環", "slot": "ring", "perk": "twin", "mods": {"max_sp": -2}},
	"rewind": {"name": "時之沙", "slot": "neck", "skill": "rewind"},
	"drilled": {"name": "老兵勳章", "slot": "neck", "cls": "fighter", "path": "veteran", "perk": "drilled"},
	"trample": {"name": "碾骨戰靴", "slot": "feet", "cls": "fighter", "path": "suppressor", "perk": "trample"},
	"maelstrom": {"name": "風暴腰帶", "slot": "belt", "cls": "barbarian", "path": "whirler", "perk": "maelstrom"},
	"dreadful": {"name": "駭面戰盔", "slot": "head", "cls": "barbarian", "path": "terror", "perk": "dreadful"},
	"dusk": {"name": "暮色皮衣", "slot": "chest", "cls": "rogue", "path": "shadowdancer", "perk": "dusk"},
	"exploit": {"name": "百刃護腕", "slot": "hands", "cls": "rogue", "path": "bladestorm", "perk": "exploit"},
	"netmaster": {"name": "獵網手套", "slot": "hands", "cls": "ranger", "path": "trapper", "perk": "netmaster"},
	"quiver": {"name": "雨燕箭袋", "slot": "belt", "cls": "ranger", "path": "warbow", "perk": "quiver"},
	"loop": {"name": "奧術迴環", "slot": "ring", "cls": "wizard", "path": "arcanist", "perk": "loop"},
	"conductor": {"name": "雷神之握", "slot": "hands", "cls": "wizard", "path": "stormcaller", "perk": "conductor"},
	"anthem": {"name": "戰歌聖徽", "slot": "neck", "cls": "cleric", "path": "cantor", "perk": "anthem"},
	"oathplate": {"name": "守誓者胸甲", "slot": "chest", "cls": "cleric", "path": "templar", "perk": "oathplate"},
	"maw": {"name": "深淵之喉", "slot": "weapon", "cls": "warlock", "path": "abyssal", "perk": "maw"},
	"veil": {"name": "夢魘面紗", "slot": "head", "cls": "warlock", "path": "dreamer", "perk": "veil"},
	"dragonstep": {"name": "龍鱗綁腿", "slot": "feet", "cls": "monk", "path": "skydragon", "perk": "dragonstep"},
	"shockfist": {"name": "震天護手", "slot": "hands", "cls": "monk", "path": "fistmaster", "perk": "shockfist"},
	# 套裝：同一個人湊滿兩件、三件才有效果，見 SETS
	"wolf_head": {"name": "狼首兜帽", "slot": "head", "set": "wolf", "mods": {"hit": 1, "init": 2}},
	"wolf_hands": {"name": "狼爪手套", "slot": "hands", "set": "wolf", "mods": {"dmg": 1}},
	"wolf_feet": {"name": "狼行皮靴", "slot": "feet", "set": "wolf", "mods": {"speed": 2}},
	"saint_neck": {"name": "聖徒念珠", "slot": "neck", "set": "saint", "mods": {"cure": 4}},
	"saint_chest": {"name": "聖徒法衣", "slot": "chest", "set": "saint", "mods": {"max_hp": 6}},
	"saint_belt": {"name": "聖徒繩帶", "slot": "belt", "set": "saint", "mods": {"start_temp": 5}},
	"storm_head": {"name": "雷王之冠", "slot": "head", "set": "storm", "mods": {"max_sp": 1}},
	"storm_ring": {"name": "雷王印戒", "slot": "ring", "set": "storm", "mods": {"crit": 5}},
	"storm_belt": {"name": "雷王腰鎖", "slot": "belt", "set": "storm", "mods": {"dmg": 1}},
	"blood_ring": {"name": "血宴指環", "slot": "ring", "set": "blood", "mods": {"leech": 1}},
	"blood_hands": {"name": "血宴之爪", "slot": "hands", "set": "blood", "mods": {"leech": 1}},
	"blood_chest": {"name": "血宴胸甲", "slot": "chest", "set": "blood", "mods": {"max_hp": 6}},
	"wall_chest": {"name": "不破胸甲", "slot": "chest", "set": "bastion", "mods": {"ac": 1}},
	"wall_feet": {"name": "不破鐵靴", "slot": "feet", "set": "bastion", "mods": {"ac": 1}},
	"wall_belt": {"name": "不破腰封", "slot": "belt", "set": "bastion", "mods": {"max_hp": 6}},
}

## 套裝：two 是兩件的數值，three 是三件的特效
const SETS := {
	"wolf": {"name": "狼群獵裝", "two": {"speed": 2, "hit": 1}, "three": "pack"},
	"saint": {"name": "聖徒遺物", "two": {"cure": 6, "save": 2}, "three": "phoenix"},
	"storm": {"name": "雷王寶器", "two": {"max_sp": 1, "crit": 6}, "three": "storm"},
	"blood": {"name": "血宴", "two": {"leech": 3}, "three": "reaper"},
	"bastion": {"name": "不破城", "two": {"ac": 1, "max_hp": 8}, "three": "ironbody"},
}

## 詛咒裝（g.curse）：多一條詞條，而且每條都是當時開放的最高級，代價是一個缺點
const CURSES := ["frail", "hunger", "clumsy", "barren", "dull"]
const CURSE_ODDS := 0.12

## 改版前的飾品對應到哪種裝備，只有讀舊存檔時用
const OLD_TRINKETS := {
	"boots": ["feet", "speed", 3.0], "belt": ["belt", "dmg", 2], "ring": ["ring", "ac", 1], "eye": ["neck", "hit", 2], "fang": ["ring", "leech", 3],
	"horn": ["head", "init", 5], "heart": ["neck", "max_hp", 14], "orb": ["neck", "max_sp", 2],
	"emberblade": ["hands", "ember"], "frostblade": ["hands", "frost"], "thornmail": ["chest", "thorns"], "satchel": ["belt", "alchemist"],
	"banner": ["head", "firstmover"], "slayer": ["ring", "giantbane"], "soulgem": ["neck", "soulfeast"], "scythe": ["ring", "reaper"],
	"feather": ["neck", "phoenix"], "razor": ["hands", "keen"], "venomsac": ["hands", "toxic"], "ram": ["belt", "crusher"], "ironskin": ["chest", "ironbody"],
}

## 打贏首領後三選一，全隊生效。有 stat 的可以重複拿；都沒有的在 Run.win 生效
## 觀眾喜歡看的打法，每場各算一次。gold 是占該場獎金的比例
const FEATS := {
	"chain": {"name": "連斬", "icon": "swords", "gold": 0.2, "desc": "同一招擊倒兩名以上敵人"},
	"trick": {"name": "借刀殺人", "icon": "bomb", "gold": 0.15, "desc": "用場地、火藥桶、撞擊或摔落解決敵人"},
	"finish": {"name": "致命一擊", "icon": "skull", "gold": 0.1, "desc": "用重擊擊倒敵人"},
	"swift": {"name": "速戰速決", "icon": "hourglass", "gold": 0.2, "desc": "兩回合內獲勝"},
	"clean": {"name": "全員屹立", "icon": "shield", "gold": 0.1, "desc": "整場沒有隊友倒下"},
	"brink": {"name": "絕處逢生", "icon": "heart", "gold": 0.3, "desc": "只剩一人站著仍然獲勝"},
}

const BOONS := {
	"might": {"name": "戰神之力", "icon": "fist", "stat": "dmg", "v": 1, "desc": "全隊傷害 +1"},
	"vitality": {"name": "巨人之血", "icon": "heart", "stat": "max_hp", "v": 7, "desc": "全隊最大生命 +7"},
	"insight": {"name": "奧術洞察", "icon": "star", "stat": "max_sp", "v": 1, "desc": "全隊最大能量 +1"},
	"grace_wind": {"name": "疾風之靴", "icon": "wind", "stat": "speed", "v": 2.0, "desc": "全隊移動 +2 公尺"},
	"ward": {"name": "先祖庇護", "icon": "shield", "perk": "ward"},
	"avenger": {"name": "復仇誓言", "icon": "swords", "perk": "avenger"},
	"storm": {"name": "雷神之怒", "icon": "bolt", "perk": "storm"},
	"hunter": {"name": "獵首令", "icon": "target", "perk": "hunter"},
	"tide": {"name": "生命之潮", "icon": "drop", "perk": "tide"},
	"vigor": {"name": "不竭之火", "icon": "fire", "desc": "場間休息改為恢復五成生命，並恢復 1 點能量。"},
	"fame": {"name": "聲名遠播", "icon": "coin", "desc": "每場獲得的金幣多三成。"},
	"bloodfeast": {"name": "嗜血盛宴", "icon": "fang", "stat": "leech", "v": 2, "desc": "全隊武器命中時恢復 2 生命", "need": "blood"},
	"precision": {"name": "鷹眼", "icon": "eye", "stat": "hit", "v": 1, "desc": "全隊命中 +1，技能也更難豁免"},
	"guarded": {"name": "鐵壁意志", "icon": "plate", "stat": "ac", "v": 1, "desc": "全隊防禦 +1"},
	"resolve": {"name": "不屈之心", "icon": "helm", "stat": "save", "v": 2, "desc": "全隊豁免 +2"},
	"focus": {"name": "戰前冥想", "icon": "ether", "perk": "focus"},
	"laststand": {"name": "背水一戰", "icon": "rage", "perk": "laststand"},
	"scavenger": {"name": "拾荒者", "icon": "hand", "desc": "每打贏一場多得 1 顆寶石。"},
	"supplies": {"name": "軍需補給", "icon": "potion", "desc": "每次進營地免費得到兩份隨機道具。"},
	"vanguard": {"name": "搶先一步", "icon": "surge", "perk": "vanguard", "need": "swift"},
	"hexed": {"name": "以咒養力", "icon": "moon", "desc": "身上每件詛咒裝讓傷害 +2、防禦 +1。", "need": "hexed"},
	"interest": {"name": "利滾利", "icon": "coin", "desc": "每次進營地，手上的金幣多兩成，最多 80。", "need": "coin"},
	"ashwalk": {"name": "踏火而行", "icon": "flames", "perk": "coat_fire", "need": "ring"},
	"collector": {"name": "收藏家", "icon": "crown", "desc": "傳奇裝備出現的機會加倍。", "need": "set"},
}

## 局外解鎖：達成一次就永久開放，只給新選項，不加數值。條件在 Run.goals，內容靠上面各表的 need 對應。
const UNLOCKS := {
	"start": {"name": "初嘗勝果", "icon": "crown", "goal": "打贏一場首領戰", "gift": "選隊伍時，每名鬥士可以改用另一套起手技能"},
	"venom": {"name": "滿場喝采", "icon": "coin", "goal": "同一場拿到四種觀眾打賞", "gift": "裝備詞條「淬毒」：武器命中使目標中毒"},
	"ram": {"name": "就地取材", "icon": "bomb", "goal": "在首領戰拿到「借刀殺人」打賞", "gift": "裝備詞條「撞擊」：推人撞上障礙會造成傷害"},
	"blood": {"name": "以血還血", "icon": "fang", "goal": "隊伍裡沒有牧師，打贏一場首領戰", "gift": "祝福「嗜血盛宴」：全隊武器命中恢復生命"},
	"iron": {"name": "百戰不倒", "icon": "shield", "goal": "打贏第 9 場或更後面的首領戰", "gift": "裝備詞條「金身」：受到的所有傷害 -2"},
	"champion": {"name": "新的冠軍", "icon": "crown", "goal": "在第 15 場擊敗不敗冠軍", "gift": "難度「煉獄」"},
	"swift": {"name": "分秒必爭", "icon": "hourglass", "goal": "在限時賽的時限內打贏", "gift": "祝福「搶先一步」：第一回合移動與傷害提高"},
	"hexed": {"name": "與咒共生", "icon": "moon", "goal": "全隊身上共穿著兩件詛咒裝，打贏一場首領戰", "gift": "祝福「以咒養力」：詛咒裝加傷害與防禦"},
	"coin": {"name": "家財萬貫", "icon": "coin", "goal": "手上有 300 金幣時打贏一場", "gift": "祝福「利滾利」：每次進營地金幣變多"},
	"ring": {"name": "浴火而出", "icon": "flames", "goal": "打贏一場火圈賽", "gift": "祝福「踏火而行」：全隊受到的火焰傷害減少"},
	"set": {"name": "一整套", "icon": "plate", "goal": "一名鬥士穿著同一套套裝的三件，打贏一場", "gift": "祝福「收藏家」：更常掉傳奇裝備"},
	"sober": {"name": "滴酒不沾", "icon": "potion", "goal": "打贏一場禁藥賽", "gift": "道具「閃光彈」：讓範圍內的敵人暈眩"},
	"waves": {"name": "車輪不倒", "icon": "portal", "goal": "打贏一場車輪賽", "gift": "道具「煙霧彈」：讓身邊隊友隱身"},
}

const MODS := {
	"none": {"name": "標準賽", "icon": "swords", "desc": "沒有特殊規則。", "gold": 1.0},
	"powder": {"name": "火藥場", "icon": "bomb", "desc": "場上散落更多火藥桶與油漬。", "gold": 1.15},
	"winter": {"name": "寒冬賽", "icon": "snow", "desc": "場上有大片冰面。", "gold": 1.15},
	"swamp": {"name": "毒沼賽", "icon": "cloud", "desc": "場上飄著毒霧，每兩回合再生。", "gold": 1.25},
	"fog": {"name": "濃霧賽", "icon": "swirl", "desc": "所有遠程射程上限 9 公尺。", "gold": 1.15},
	"bloodmoon": {"name": "血月賽", "icon": "moon", "desc": "敵人傷害 +2、生命多兩成。", "gold": 1.5},
	"elite": {"name": "精英賽", "icon": "crown", "desc": "出現兩名精英敵人，打贏多得一件裝備。", "gold": 1.2, "prize": true},
	"horde": {"name": "蜂擁賽", "icon": "skull", "desc": "敵人更多，但每個生命較少。", "gold": 1.35},
	"sprint": {"name": "限時賽", "icon": "hourglass", "desc": "4 回合內打贏，多得一件裝備。", "gold": 1.05},
	"sober": {"name": "禁藥賽", "icon": "potion", "desc": "整場不能使用道具。", "gold": 1.2},
	"rigged": {"name": "殉爆賽", "icon": "burst", "desc": "每個敵人倒下時都會爆炸，也會炸到他自己的同伴。", "gold": 1.2},
	"waves": {"name": "車輪賽", "icon": "portal", "desc": "第二批敵人在第 3 回合進場，提早清完就提早來。", "gold": 1.4},
	"feud": {"name": "血仇賽", "icon": "rage", "desc": "每倒下一個敵人，其他敵人傷害 +1。", "gold": 1.3},
	"ring": {"name": "火圈賽", "icon": "flames", "desc": "火圈每兩回合縮小一次，在圈外開始回合會被燒傷。", "gold": 1.25},
	"boss": {"name": "首領戰", "icon": "horns", "desc": "首領半血後會狂暴，每回合多一個動作。", "gold": 1.6},
}

## land 地形：hill 中央大高台、platforms 小高台數量範圍、halls 高牆、pillars 石柱、walls 矮牆
## ground 整場都在的地面：n 處數範圍、r 半徑範圍、len 每處連成幾段；rule 是給玩家看的說明
const THEMES := {
	"sand": {"name": "烈日沙場", "style": 0, "rule": "流沙會拖慢腳步",
		"land": {"platforms": [2, 3], "pillars": 4, "walls": 7}, "ground": {"id": "mire", "n": [2, 4], "r": [2.0, 2.8], "len": 1},
		"flags": ["8a1f1b", "a87e2a"], "floor": Color("b09468"), "stone": Color("8b7d69"), "dark": Color("5e5042"), "sky": Color("2a2433"), "sun": Color("ffe9cc"), "energy": 1.0, "ambient": Color("8a93bd"), "fog": Color("6b5540"), "mote": Color("ffd9a0")},
	"night": {"name": "月下鬥場", "style": 1, "rule": "搶下中央的大高台",
		"land": {"hill": Vector2(7, 6), "platforms": [0, 2], "pillars": 6, "walls": 6},
		"flags": ["2a3f86", "8d93a8"], "floor": Color("74747f"), "stone": Color("6f7389"), "dark": Color("40435a"), "sky": Color("0c1020"), "sun": Color("ccd6ee"), "energy": 0.85, "ambient": Color("6c7288"), "fog": Color("26335c"), "mote": Color("a9c4ff")},
	"ember": {"name": "熔岩深坑", "style": 2, "rule": "地縫噴火，別被推進去",
		"land": {"platforms": [1, 3], "pillars": 5, "walls": 4}, "ground": {"id": "fire", "n": [2, 3], "r": [1.15, 1.15], "len": 5},
		"flags": ["2a1a1c", "b8481a"], "floor": Color("5a4a46"), "stone": Color("6a5c5a"), "dark": Color("332a2c"), "sky": Color("1a0b0a"), "sun": Color("ffd2b4"), "energy": 1.25, "ambient": Color("80686c"), "fog": Color("70230f"), "mote": Color("ff7a2a")},
	"snow": {"name": "霜雪擂台", "style": 3, "rule": "大片冰面容易滑倒",
		"land": {"platforms": [1, 2], "pillars": 3, "walls": 6}, "ground": {"id": "ice", "n": [2, 3], "r": [2.8, 3.8], "len": 1},
		"flags": ["2f6a94", "c4d2de"], "floor": Color("a9b9c9"), "stone": Color("8fa3b5"), "dark": Color("5a6b7d"), "sky": Color("1c2836"), "sun": Color("e6edfb"), "energy": 0.7, "ambient": Color("8c9fbc"), "fog": Color("7f9ab5"), "mote": Color("ffffff")},
	"crypt": {"name": "翠光墓窖", "style": 4, "rule": "高牆擋住視線，轉角近身戰",
		"land": {"platforms": [0, 1], "halls": 7, "pillars": 6, "walls": 3},
		"flags": ["1f5a3e", "4a2c66"], "floor": Color("6a7468"), "stone": Color("67736a"), "dark": Color("39443f"), "sky": Color("07110e"), "sun": Color("e2f0e6"), "energy": 0.95, "ambient": Color("6a7d78"), "fog": Color("1c4a3a"), "mote": Color("7dffc0"), "torch": Color("4dffa0")},
	"jungle": {"name": "藤蔓遺跡", "style": 5, "rule": "沼氣有毒，遇火會爆燃",
		"land": {"platforms": [2, 3], "pillars": 7, "walls": 5}, "ground": {"id": "poison", "n": [2, 3], "r": [1.8, 2.4], "len": 2},
		"flags": ["2f6a3a", "b8862c"], "floor": Color("6b6a48"), "stone": Color("7c7a62"), "dark": Color("454a38"), "sky": Color("12201c"), "sun": Color("fff0c4"), "energy": 1.05, "ambient": Color("7c9484"), "fog": Color("3c5a40"), "mote": Color("d8ff8a")},
	"storm": {"name": "雷鳴崖頂", "style": 6, "rule": "地上的雷印，下回合結束時落雷", "bolts": 2,
		"land": {"platforms": [2, 3], "pillars": 4, "walls": 5},
		"flags": ["4a3a86", "c9b45a"], "floor": Color("565c6c"), "stone": Color("656c80"), "dark": Color("353a4a"), "sky": Color("141626"), "sun": Color("d4dcff"), "energy": 0.8, "ambient": Color("7880a4"), "fog": Color("3a3f66"), "mote": Color("bfc8ff")},
}

const DIFFICULTY := {
	"easy": {"name": "見習", "desc": "敵人較弱，適合熟悉規則。", "hp": 0.8, "hit": -1, "dmg": -1},
	"normal": {"name": "鬥士", "desc": "標準難度。", "hp": 1.0, "hit": 0, "dmg": 0},
	"hard": {"name": "傳奇", "desc": "敵人更硬、更準、更痛。", "hp": 1.25, "hit": 1, "dmg": 2},
	"hell": {"name": "煉獄", "desc": "給拿過冠軍的隊伍。", "hp": 1.5, "hit": 2, "dmg": 4, "need": "champion"},
}


static func attack(u: Unit) -> Dictionary:
	return {"name": "攻擊", "icon": {"bow": "arrow", "staff": "star", "tome": "star", "dagger": "daggers", "axe": "axe", "mace": "hammer"}.get(u.weapon, "sword" if u.weapon else "fist"),
		"cost": "a", "weapon": true, "desc": "用武器攻擊一個敵人。"}


## 武器類技能沿用該單位自己的武器骰、射程與屬性；其餘欄位補預設值。
## 順序：基本值 → 精通 → 大型天賦 → 寶石。bare 不算寶石，用來判斷標籤。
## pow 威力加減（寶石相加）、scale 威力倍率、cd 冷卻、g 裝著的寶石、add 命中後附加狀態、again 額外釋放的威力，見 Gems
static func resolve(u: Unit, raw: Dictionary, id := "", bare := false) -> Dictionary:
	var s := {"pow": 0.0, "scale": 1.0, "cd": 0, "g": {}, "id": id, "sp": 0, "rng": 0.0, "tgt": "foe", "kind": "hit", "n": 0, "d": 0, "r": 0.0, "push": 0.0, "hits": 1, "ai": 0.0, "hp_cost": 0.0, "elem": "phys", "icon": "sword"}
	if raw.has("weapon"):
		s.elem = u.elem
	s.merge(raw, true)
	if s.has("weapon"):
		s.n = u.atk[0] + s.get("xn", 0)
		s.d = u.atk[1]
		s.rng = maxf(s.get("range", 0.0), u.atk[2])
		if s.has("grow"): # 法術會隨等級多骰，這招改成多揮幾刀
			s.hits += u.lvl / s.grow
	elif s.n > 0 and not s.has("raw"):
		s.n += u.lvl / 2
	if u.mastery.has(id):
		_master(s, u.mastery[id])
	if s.has("weapon") and s.elem == "phys" and u.perk("firebrand"):
		s.elem = "fire"
	if s.push > 0:
		s.push += u.shove_far
	if s.r > 0:
		s.r += u.area
	if s.rng > 2.5:
		s.rng += u.reach
	_talent(u, s, id)
	if not bare and u.sockets.has(id):
		Gems.apply(u, s)
	return s


## 會改到招式本身的大型天賦
static func _talent(u: Unit, s: Dictionary, id: String) -> void:
	match id:
		"surge":
			if u.perk("allout") and not u.used.has("battle_allout"):
				s.sp = 0
		"trip":
			if u.perk("upheaval"):
				s.merge({"tgt": "self", "r": 2.6, "foes": true}, true)
		"bloodcut":
			if u.perk("drinkblood") and u.hp * 2 < u.max_hp:
				s.hp_cost = 0.0
		"whirl":
			if u.perk("endlessspin") and u.has("rage"):
				s.cost = "b"
		"blink":
			if u.used.has("hitrun"):
				s.merge({"cost": "", "sp": 0}, true)
		"wolfcall":
			if u.perk("wolfpack"):
				s.summon = [s.summon[0], 2]
		"volley":
			if u.perk("precision"):
				s.merge({"foes": true, "combo": ["mark", 2]}, true)
		"windstep":
			if u.perk("traceless"):
				s.merge({"cost": "", "daily": true}, true)
	if u.used.has("phase") and s.n > 0 and not s.has("weapon") and not s.has("heal") and not s.has("item"):
		s.sp = maxi(0, s.sp - 1)
		s.foes = true


# ---------- 技能精通：每招可以選一條路線強化一次 ----------

const LASTING := ["slow", "poison", "burn", "fear", "mark", "hex", "taunt", "bless", "guard", "haste", "undying"] # 延長也不會讓對手整場動不了的狀態

## 這招有哪些精通路線：代號 -> 效果短句
static func masteries(id: String) -> Dictionary:
	var s: Dictionary = SKILLS[id]
	var out := {}
	if s.get("hits", 1) > 1:
		out.power = "多打 1 下、能量 +1"
	elif s.has("weapon") or s.get("n", 0) > 0:
		out.power = "%s多 1 顆骰" % ("治療" if s.has("heal") else "傷害")
	if s.get("sp", 0) > 1:
		out.thrift = "能量消耗 -1"
	if s.has("line"):
		out.reach = "射程 +3、加寬"
	elif s.has("r"):
		out.reach = "半徑 +0.7 公尺"
	elif s.has("range") or s.get("rng", 0.0) > MELEE:
		out.reach = "射程 +4 公尺"
	if s.has("surf") or s.has("fx") and LASTING.has(s.fx[0]):
		out.linger = "效果多 1 回合"
	if s.get("push", 0.0) > 0:
		out.force = "推遠 3 公尺"
	return out


static func _master(s: Dictionary, kind: String) -> void:
	match kind:
		"power":
			if s.hits > 1:
				s.hits += 1
				s.sp += 1
			else:
				s.n += 1
		"thrift": s.sp -= 1
		"reach":
			if s.has("line"):
				s.rng += 3.0
				s.line += 0.4
			elif s.r > 0:
				s.r += 0.7
			else:
				s.rng += 4.0
		"linger": # 原本的陣列是常數，要換新的
			if s.has("surf"):
				s.surf = [s.surf[0], s.surf[1] + 1]
			if s.has("fx") and LASTING.has(s.fx[0]):
				s.fx = [s.fx[0], s.fx[1] + 1]
		"force": s.push += 3.0
	s.mastery = masteries(s.id)[kind]


static func affix_desc(id: String) -> String:
	var a: Dictionary = AFFIXES[id]
	return a.get("desc", PERKS[a.perk].desc if a.has("perk") else SKILLS[a.skill].desc if a.has("skill") else "")


## 每名精英疊幾個詞綴：第 5 場 1 個，之後每兩場多 1 個，第 15 場起 6 個以上。首領從第 12 場開始有
static func affix_count(round_no: int, boss := false) -> int:
	return clampi(round_no / 3 - 3 if boss else (round_no - 3) / 2, 0 if boss else 1, 8)


static func perk_text(id: String) -> String:
	return "%s：%s" % [PERKS[id].name, PERKS[id].desc]


static func boon_desc(id: String) -> String:
	var b: Dictionary = BOONS[id]
	return PERKS[b.perk].desc if b.has("perk") else b.desc


## 一件裝備：{slot, rare, mods 數值詞條, perk 特效, legend 傳奇代號, cls 限定職業}，沒有的欄位是空字串
static func gear_name(g: Dictionary) -> String:
	if g.legend:
		return LEGENDS[g.legend].name
	return ("詛咒的" if g.get("curse") else "") + "%s%s%s" % [STATS[g.mods.keys()[0]].word if g.rare > 0 and g.mods else "", PERKS[g.perk].name if g.perk else "", WEAPON_NAME[g.cls] if g.slot == "weapon" else SLOTS[g.slot].name]


static func gear_icon(g: Dictionary) -> String:
	return {"fighter": "sword", "barbarian": "axe", "rogue": "daggers", "ranger": "arrow", "wizard": "star", "cleric": "hammer", "warlock": "book", "monk": "fist"}[g.cls] if g.slot == "weapon" else SLOTS[g.slot].icon


## 這條詞條是第幾級，1 最強；傳奇自帶的固定數值不分級，回傳 0
static func tier(g: Dictionary, k: String) -> int:
	if g.legend and LEGENDS[g.legend].get("mods", {}).has(k):
		return 0
	var t: Array = STATS[k].t
	for i in t.size():
		if g.mods[k] >= t[i][0] - 0.001:
			return i + 1
	return t.size()


## 這個場次每一級的出現權重：最弱的一開始就有，越強越晚開放也越少見
static func tier_odds(k: String, round_no: int) -> Array:
	return range(STATS[k].t.size()).map(func(i): return i + 1 if round_no >= tier_round(k, i + 1) else 0)


## 打贏幾場後才開放這一級
static func tier_round(k: String, t: int) -> int:
	var n: int = STATS[k].t.size()
	return ceili(float(T1_ROUND * (n - t)) / (n - 1))


static func mods_text(g: Dictionary, only := []) -> String:
	return "、".join((only if only else g.mods.keys()).map(func(k):
		var t := tier(g, k)
		return "%s%s %s%s" % ["T%d " % t if t else "", STATS[k].name, "+" if g.mods[k] > 0 else "", str(g.mods[k])]))


## 特效或附帶技能的說明，沒有就是空字串
static func gear_effect(g: Dictionary) -> String:
	if g.legend and LEGENDS[g.legend].has("skill"):
		var s: Dictionary = SKILLS[LEGENDS[g.legend].skill]
		return "附帶技能「%s」：%s" % [s.name, s.desc]
	if g.legend and LEGENDS[g.legend].has("set"):
		var t: Dictionary = SETS[LEGENDS[g.legend].set]
		return "套裝「%s」　兩件：%s　三件：%s" % [t.name, "、".join(t.two.keys().map(func(k): return "%s +%s" % [STATS[k].name, t.two[k]])), perk_text(t.three)]
	return "\n".join([g.perk, g.get("curse", "")].filter(func(k): return k != "").map(perk_text))


static func gear_price(g: Dictionary) -> int:
	return RARES[g.rare].price


## 存檔裡的裝備是不是這一版認得的
static func gear_ok(g) -> bool:
	return g is Dictionary and g.has_all(["slot", "rare", "mods", "perk", "legend", "cls"]) and SLOTS.has(g.slot) \
		and g.rare in [0, 1, 2, 3] and g.mods is Dictionary and STATS.has_all(g.mods.keys()) and (g.perk == "" or PERKS.has(g.perk)) and g.get("curse", "") in [""] + CURSES \
		and (g.legend == "" or LEGENDS.has(g.legend)) and (g.cls == "" or CLASSES.has(g.cls)) and (g.slot != "weapon" or g.cls != "")


## 合約卡與戰報上的賽制名稱；第 15 場的首領戰是冠軍戰
static func match_name(c: Dictionary) -> String:
	return "冠軍戰" if c.get("title", false) else MODS[c.mod].name


static func gold_for(round_no: int) -> int:
	return 45 + 12 * round_no


static func is_boss_round(round_no: int) -> bool:
	return round_no % 3 == 0


## 每場的敵人名單：第 3、6、9… 場有首領；點數增加到人數上限後只靠數值變強。
## 名單裡湊得齊哪一支固定搭配；沒有就是空字串
static func squad_in(foes: Array) -> String:
	for k in SQUADS:
		if SQUADS[k].foes.all(func(f): return foes.count(f) >= SQUADS[k].foes.count(f)):
			return k
	return ""


static func wave(round_no: int, rng: RandomNumberGenerator, mod := "none") -> Array:
	var out := []
	var budget := 3.6 + round_no * 0.55
	if mod == "horde":
		budget *= 1.45
	elif mod == "waves": # 一批的量，會抽兩批
		budget *= 0.7
	if is_boss_round(round_no):
		var slot := round_no / 3 - 1
		var who: Array = BOSS_ORDER[slot] if slot < BOSS_ORDER.size() else BOSS_ORDER.reduce(func(all, x): return all + x, [])
		out.append(who[rng.randi() % who.size()])
		budget -= ENEMIES[out[0]].cost
	var pool := ENEMIES.keys().filter(func(k): return not ENEMIES[k].has("boss") and ENEMIES[k].from <= round_no)
	# 後期少出最弱的雜兵，讓名單跟著變
	if round_no > 9:
		pool = pool.filter(func(k): return ENEMIES[k].cost >= 1.2)
	var price := func(k): return SQUADS[k].foes.reduce(func(sum, f): return sum + ENEMIES[f].cost, 0.0)
	var teams := SQUADS.keys().filter(func(k): return price.call(k) <= budget and SQUADS[k].foes.all(func(f): return pool.has(f)))
	if teams and rng.randf() < SQUAD_ODDS:
		var team: String = teams[rng.randi() % teams.size()]
		out.append_array(SQUADS[team].foes)
		budget -= price.call(team)
	while budget >= 1.0 and out.size() < (10 if mod == "horde" else 8):
		var fits := pool.filter(func(k): return ENEMIES[k].cost <= budget)
		if fits.is_empty():
			break
		var k: String = fits[rng.randi() % fits.size()]
		out.append(k)
		budget -= ENEMIES[k].cost
	return out
