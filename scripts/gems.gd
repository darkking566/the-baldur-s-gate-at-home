class_name Gems
## 輔助寶石：裝進技能插槽，改變那一招怎麼運作。規則與設計理由見 寶石設計.md。
##
## fit 可裝條件，每個元素是一組標籤（全部符合才算），符合任一組就能裝；skill 是流派專屬，只能裝那一招
## pow 威力加減（%）、cd 冷卻、sp 能量增減；good／bad 是給玩家看的效果與代價
## 只改數值的在 apply 處理，看情況的在 more 處理，會改變施放流程的由 Battle 看 s.g 裡有沒有這顆

const KINDS := {
	"cast": {"name": "施放", "color": Color("ffb347"), "one": true}, "shape": {"name": "形態", "color": Color("6fd0ff"), "one": true},
	"elem": {"name": "元素", "color": Color("ff7a5a"), "one": true}, "state": {"name": "狀態", "color": Color("b98cff")},
	"timing": {"name": "時機", "color": Color("ffe27a")}, "source": {"name": "資源", "color": Color("6f9cff")},
	"field": {"name": "戰場", "color": Color("c79a6a")}, "help": {"name": "支援", "color": Color("7fe6a0")},
	"summon": {"name": "召喚", "color": Color("9bd05a")}, "edge": {"name": "雙刃", "color": Color("ff5a78")},
	"myth": {"name": "傳奇", "color": Color("ffd24a"), "one": true}, "path": {"name": "專屬", "color": Color("f0f0ff")},
}
const COOL_MAX := 4
const FLOOR := 0.3 # 威力最低剩三成
const PRICE := 60
const MYTH_PRICE := 150
const HOLE_PRICE := 60

const GEMS := {
	# ---- 施放 ----
	"echo": {"name": "迴響", "kind": "cast", "icon": "roar", "fit": ["傷害", "治療"], "cd": 2, "good": "立刻再放一次，總共兩次"},
	"after": {"name": "餘音", "kind": "cast", "icon": "hourglass", "fit": ["傷害", "治療", "護盾"], "cd": 1, "good": "下回合開始時，在原地自動再放一次，威力六成"},
	"triple": {"name": "三重奏", "kind": "cast", "icon": "missile", "fit": ["傷害"], "cd": 2, "sp": 1, "good": "連放三次，每次威力五成"},
	"charge": {"name": "蓄力", "kind": "cast", "icon": "surge", "fit": ["傷害"], "pow": 100, "good": "下回合開始時才放出", "bad": "中途暈眩就落空"},
	"quick": {"name": "速發", "kind": "cast", "icon": "wind", "fit": ["主動作"], "pow": -30, "cd": 1, "good": "改花附贈動作"},
	"instant": {"name": "瞬發", "kind": "cast", "icon": "star", "fit": ["任何"], "good": "每場第一次使用不花動作", "bad": "之後每次冷卻 1"},
	"riposte": {"name": "以牙還牙", "kind": "cast", "icon": "fang", "fit": ["傷害＋單體", "傷害＋自身＋範圍"], "auto": "被近戰命中時自動放出", "good": "被近戰命中時自動對攻擊者放出，每輪一次，能量照付", "bad": "不能再手動使用"},
	"chase": {"name": "乘勝追擊", "kind": "cast", "icon": "arrow", "fit": ["傷害＋單體"], "pow": -15, "good": "用這招擊倒敵人時，免費對打得到的最近敵人再放一次，每回合一次"},
	"critcast": {"name": "會心引動", "kind": "cast", "icon": "burst", "fit": ["傷害＋單體"], "auto": "打出重擊時自動放出", "good": "你用別招打出重擊時，自動對同一目標免費放出，每回合一次", "bad": "不能再手動使用"},
	"opening": {"name": "開場詠唱", "kind": "cast", "icon": "scroll", "fit": ["增益", "護盾", "召喚"], "good": "開打時自動放一次，不花動作", "bad": "能量照付，不足就不放"},
	"brink": {"name": "絕境反應", "kind": "cast", "icon": "cross", "fit": ["治療", "護盾", "增益"], "pow": -15, "good": "每場第一次生命低於三成時，自動免費放出"},
	"relay": {"name": "借位", "kind": "cast", "icon": "hand", "fit": ["遠程"], "no": "位移", "pow": -10, "good": "可以從任一隊友的位置放出"},
	"totem": {"name": "圖騰", "kind": "cast", "icon": "banner", "fit": ["傷害", "治療"], "no": "位移", "cd": 3, "good": "在身旁立圖騰，接下來 3 回合每回合自動放一次，威力四成", "bad": "圖騰可以被打壞"},
	# ---- 形態 ----
	"chain": {"name": "連鎖", "kind": "shape", "icon": "chain", "fit": ["傷害＋單體＋遠程"], "pow": -20, "good": "依序跳向 5 公尺內另外 2 名敵人，每跳一次威力再少三成"},
	"fork": {"name": "分裂", "kind": "shape", "icon": "fan", "fit": ["傷害＋單體＋遠程"], "pow": -10, "good": "打中後，目標身邊最近的 2 名敵人同時受五成傷害"},
	"thru": {"name": "貫穿", "kind": "shape", "icon": "pierce", "fit": ["傷害＋單體＋遠程"], "pow": -10, "good": "穿過目標，身後直線上的敵人受六成傷害"},
	"spray": {"name": "齊射", "kind": "shape", "icon": "arrows", "fit": ["傷害＋單體＋遠程"], "pow": -40, "good": "同時攻擊最多 3 名不同的敵人"},
	"comeback": {"name": "迴旋", "kind": "shape", "icon": "swirl", "fit": ["傷害＋遠程＋單體", "傷害＋遠程＋直線"], "cd": 1, "good": "飛出去再飛回來，回程再打一次，威力五成"},
	"widen": {"name": "擴散", "kind": "shape", "icon": "sun", "fit": ["範圍"], "pow": -20, "good": "半徑 +40%"},
	"narrow": {"name": "凝聚", "kind": "shape", "icon": "target", "fit": ["傷害＋範圍"], "pow": 50, "good": "把力量集中到一點", "bad": "半徑減半"},
	"ring": {"name": "空心環", "kind": "shape", "icon": "moon", "fit": ["傷害＋範圍＋遠程"], "pow": 60, "good": "只打外圈", "bad": "內圈一半完全不受影響"},
	"toline": {"name": "化線", "kind": "shape", "icon": "beam", "fit": ["傷害＋範圍＋遠程"], "no": "位移", "good": "圓形改成從自己射出的直線", "bad": "不能再打到線外"},
	"rain": {"name": "碎雨", "kind": "shape", "icon": "meteor", "fit": ["傷害＋範圍＋遠程"], "no": "位移", "good": "改成最多 3 個爆點，各找一名敵人落下", "bad": "半徑減半，每個威力六成"},
	"seeker": {"name": "追蹤", "kind": "shape", "icon": "eye", "fit": ["武器＋單體＋遠程"], "pow": -10, "good": "無視掩體，被貼身也沒有劣勢"},
	"overwall": {"name": "越牆", "kind": "shape", "icon": "lift", "fit": ["遠程"], "good": "不需要看得見目標，可以越過高牆", "bad": "射程 -3 公尺"},
	"cleave": {"name": "橫掃", "kind": "shape", "icon": "axe", "fit": ["武器＋近戰＋單體"], "pow": -10, "good": "身邊其他敵人受五成傷害；本來就會橫掃的改成全額"},
	"polearm": {"name": "長柄", "kind": "shape", "icon": "sword", "fit": ["武器＋近戰＋單體"], "good": "攻擊距離 +2 公尺", "bad": "貼身目標威力 -15%"},
	"hurl": {"name": "遠投", "kind": "shape", "icon": "daggers", "fit": ["武器＋近戰＋單體"], "pow": -25, "good": "變成射程 10 公尺的遠程攻擊"},
	"orbit": {"name": "隨身領域", "kind": "shape", "icon": "dome", "fit": ["傷害＋範圍"], "no": "位移", "cd": 3, "good": "改成圍繞自己，立刻一次，接下來 3 回合開始時各一次，每次威力四成，不傷隊友"},
	# ---- 元素 ----
	"tofire": {"name": "火種", "kind": "elem", "icon": "fire", "fit": ["傷害"], "pow": -10, "good": "改成火焰傷害，目標燃燒 2 回合"},
	"tocold": {"name": "寒霜", "kind": "elem", "icon": "snow", "fit": ["傷害"], "pow": -10, "good": "改成冰霜傷害，目標緩速 1 回合"},
	"tobolt": {"name": "雷引", "kind": "elem", "icon": "bolt", "fit": ["傷害"], "pow": -10, "good": "改成雷電傷害，電到目標旁一名敵人，造成三成傷害"},
	"topoison": {"name": "毒蝕", "kind": "elem", "icon": "venom", "fit": ["傷害"], "pow": -10, "good": "改成毒素傷害，目標中毒 2 回合"},
	"toholy": {"name": "聖焰", "kind": "elem", "icon": "smite", "fit": ["傷害"], "pow": -10, "good": "改成神聖傷害，附近生命最低的隊友恢復傷害的一成五"},
	"todark": {"name": "暗噬", "kind": "elem", "icon": "skull", "fit": ["傷害"], "pow": -10, "good": "改成黑暗傷害，對詛咒或恐懼的目標威力 +30%"},
	"pure": {"name": "純粹", "kind": "elem", "icon": "drop", "fit": ["傷害"], "good": "無視目標的屬性抗性", "bad": "也不再吃弱點加成"},
	"bane": {"name": "剋制", "kind": "elem", "icon": "book", "fit": ["傷害"], "pow": -20, "good": "自動改成目標最怕的屬性"},
	"seesaw": {"name": "冰火交替", "kind": "elem", "icon": "flames", "fit": ["傷害"], "pow": -5, "good": "單數次使用是火焰並燃燒，雙數次是冰霜並緩速"},
	"react": {"name": "反應", "kind": "elem", "icon": "ether", "fit": ["傷害"], "good": "用掉目標的燃燒、緩速或中毒，每用掉一種多 2 顆傷害骰", "bad": "狀態會消失"},
	"refract": {"name": "折射", "kind": "elem", "icon": "crown", "fit": ["傷害"], "good": "屬性和你上一招不同時，威力 +30%", "bad": "相同時威力 -10%"},
	"brand": {"name": "烙印", "kind": "elem", "icon": "launch", "fit": ["傷害"], "pow": -10, "good": "目標下次受到同屬性傷害時，多受五成，隊友也能觸發"},
	# ---- 狀態 ----
	"topple": {"name": "絆足", "kind": "state", "icon": "down", "fit": ["傷害＋單體"], "pow": -15, "cd": 1, "good": "命中後目標倒地"},
	"daze": {"name": "震暈", "kind": "state", "icon": "star", "fit": ["武器"], "pow": -5, "good": "擲出重擊時，目標暈眩 1 回合"},
	"pin": {"name": "釘牢", "kind": "state", "icon": "chain", "fit": ["傷害＋單體"], "pow": -15, "cd": 1, "good": "命中後目標定身 1 回合"},
	"scare": {"name": "恐嚇", "kind": "state", "icon": "skull", "fit": ["傷害"], "pow": -15, "good": "命中後目標恐懼 1 回合"},
	"tag": {"name": "標記", "kind": "state", "icon": "target", "fit": ["傷害"], "pow": -15, "good": "命中後目標帶印記 2 回合"},
	"curse": {"name": "下咒", "kind": "state", "icon": "eye", "fit": ["傷害"], "pow": -20, "good": "命中後目標被詛咒 2 回合"},
	"provoke": {"name": "激怒目標", "kind": "state", "icon": "roar", "fit": ["傷害＋近戰"], "pow": -5, "good": "命中後目標被你挑釁 1 回合"},
	"extend": {"name": "延長", "kind": "state", "icon": "hourglass", "fit": ["持續"], "cd": 1, "good": "招式附加的狀態多 1 回合"},
	"spread": {"name": "傳染", "kind": "state", "icon": "cloud", "fit": ["減益"], "cd": 1, "good": "狀態也傳給目標 3 公尺內的一名敵人"},
	"deepen": {"name": "深化", "kind": "state", "icon": "drain", "fit": ["減益＋持續"], "cd": 1, "good": "目標已有同一狀態時升級：緩速變定身、恐懼變潰逃、中毒傷害加倍，其他改成回合數相加"},
	"strip": {"name": "剝除", "kind": "state", "icon": "hand", "fit": ["傷害"], "pow": -15, "good": "打掉目標全部護盾值和一個增益"},
	"sap": {"name": "封能", "kind": "state", "icon": "ether", "fit": ["傷害"], "pow": -10, "good": "命中後目標能量 -1"},
	"crack": {"name": "裂甲", "kind": "state", "icon": "shield", "fit": ["傷害"], "pow": -10, "good": "命中後目標防禦 -2，持續 2 回合"},
	# ---- 時機 ----
	"finisher": {"name": "補刀", "kind": "timing", "icon": "skull", "fit": ["傷害"], "good": "目標生命低於三成五時，威力 +50%", "bad": "目標滿血時威力 -20%"},
	"firstcut": {"name": "先聲奪人", "kind": "timing", "icon": "ambush", "fit": ["傷害"], "good": "目標滿血時，威力 +40%"},
	"lone": {"name": "獨行", "kind": "timing", "icon": "moon", "fit": ["傷害"], "good": "5 公尺內沒有隊友時，威力 +30%", "bad": "有隊友時威力 -10%"},
	"gang": {"name": "合圍", "kind": "timing", "icon": "swords", "fit": ["傷害＋單體"], "good": "目標身旁每有一名你的隊友，威力 +10%，最多 +30%"},
	"afar": {"name": "遠距", "kind": "timing", "icon": "arrow", "fit": ["傷害＋遠程"], "good": "8 公尺外威力 +30%", "bad": "4 公尺內威力 -30%"},
	"pointblank": {"name": "抵近射擊", "kind": "timing", "icon": "blast", "fit": ["傷害＋遠程"], "good": "被貼身沒有劣勢，對 3 公尺內目標威力 +30%", "bad": "射程 -4 公尺"},
	"height": {"name": "居高臨下", "kind": "timing", "icon": "lift", "fit": ["傷害"], "good": "站在比目標高的地方時，威力 +35%"},
	"desperate": {"name": "背水", "kind": "timing", "icon": "bloodcut", "fit": ["傷害"], "good": "自己生命低於一半時，威力 +40%"},
	"brace": {"name": "蓄勢", "kind": "timing", "icon": "fist", "fit": ["傷害"], "good": "本回合還沒移動時，威力 +30%", "bad": "用完後本回合不能移動"},
	"momentum": {"name": "衝勢", "kind": "timing", "icon": "boot", "fit": ["傷害"], "good": "本回合每移動 3 公尺，威力 +10%，最多 +40%", "bad": "沒移動時威力 -10%"},
	"combo": {"name": "連段", "kind": "timing", "icon": "fists", "fit": ["傷害"], "good": "本回合先前每用過一招，威力 +20%", "bad": "本回合第一招時威力 -10%"},
	"slayer": {"name": "屠魔", "kind": "timing", "icon": "horns", "fit": ["傷害"], "good": "對首領與精英威力 +25%", "bad": "對其他敵人威力 -10%"},
	"weakspot": {"name": "弱點追擊", "kind": "timing", "icon": "venom", "fit": ["傷害"], "good": "目標每有一種負面狀態，威力 +12%，最多 +48%", "bad": "沒有負面狀態時威力 -10%"},
	"precise": {"name": "精準", "kind": "timing", "icon": "eye", "fit": ["武器"], "pow": -10, "good": "命中 +3"},
	"deadly": {"name": "會心", "kind": "timing", "icon": "dice", "fit": ["武器"], "good": "重擊範圍多 2 點，例如 20 變成 18～20", "bad": "非重擊時威力 -10%"},
	"graze": {"name": "擦傷", "kind": "timing", "icon": "fang", "fit": ["武器"], "good": "沒命中也造成四成傷害", "bad": "擦傷不會觸發命中後效果"},
	"avenge": {"name": "復仇", "kind": "timing", "icon": "rage", "fit": ["傷害"], "good": "上回合之後有隊友受傷，威力 +25%；有隊友倒下，改為 +60%"},
	# ---- 資源 ----
	"thrifty": {"name": "節能", "kind": "source", "icon": "coin", "fit": ["耗能"], "pow": -20, "cd": 1, "sp": -1, "good": "省下 1 點能量"},
	"bloodprice": {"name": "血祭", "kind": "source", "icon": "pact", "fit": ["耗能"], "good": "不花能量", "bad": "每點能量改付 8% 最大生命，生命不足就不能用"},
	"refund": {"name": "回能", "kind": "source", "icon": "ether", "fit": ["傷害"], "pow": -10, "good": "用這招擊倒敵人時，恢復 1 點能量，每回合一次"},
	"leech": {"name": "吸血", "kind": "source", "icon": "drain", "fit": ["傷害"], "pow": -10, "good": "恢復傷害的兩成生命"},
	"plate": {"name": "護體", "kind": "source", "icon": "shield", "fit": ["傷害"], "pow": -10, "good": "獲得傷害兩成的護盾值"},
	"pour": {"name": "聚能", "kind": "source", "icon": "star", "fit": ["傷害＋耗能"], "good": "花光剩下的能量，每多花 1 點威力 +30%", "bad": "沒有多的能量就沒效果"},
	"cycle": {"name": "輪轉", "kind": "source", "icon": "swirl", "fit": ["任何"], "cd": 1, "good": "使用後，自己其他招式的冷卻 -1"},
	"calm": {"name": "冷靜", "kind": "source", "icon": "snow", "fit": ["任何"], "good": "其他寶石造成的冷卻 -1"},
	"bounty": {"name": "淘金", "kind": "source", "icon": "coin", "fit": ["傷害"], "pow": -10, "good": "用這招擊倒敵人得到 3 金幣，每場最多 15"},
	"endure": {"name": "堅忍", "kind": "source", "icon": "dome", "fit": ["任何"], "cd": 1, "good": "使用後到下回合開始，受到的傷害 -20%"},
	"cleanse": {"name": "淨身", "kind": "source", "icon": "drop", "fit": ["任何"], "cd": 1, "good": "使用時移除自己一個負面狀態"},
	"renew": {"name": "生息", "kind": "source", "icon": "heart", "fit": ["任何"], "cd": 1, "good": "使用後得到再生 2 回合"},
	"swan": {"name": "絕唱", "kind": "source", "icon": "crown", "fit": ["傷害", "治療", "護盾"], "pow": 100, "good": "傾盡全力的一擊", "bad": "每場只能用一次"},
	"warmup": {"name": "熱身", "kind": "source", "icon": "fire", "fit": ["耗能"], "good": "每場第一次使用不花能量", "bad": "之後每次冷卻 1"},
	# ---- 戰場 ----
	"hop": {"name": "後躍", "kind": "field", "icon": "back", "fit": ["傷害＋遠程"], "no": "位移", "pow": -10, "good": "出手後往後跳 4 公尺，不觸發藉機攻擊"},
	"rushin": {"name": "衝鋒", "kind": "field", "icon": "arrow", "fit": ["武器＋近戰＋單體"], "pow": -10, "good": "可先衝到 6 公尺內的目標身邊；本來就會衝的射程 +4"},
	"swap": {"name": "換位", "kind": "field", "icon": "hand", "fit": ["單體"], "cd": 1, "good": "命中後和目標交換位置，對首領無效"},
	"tug": {"name": "牽引", "kind": "field", "icon": "grasp", "fit": ["傷害＋單體"], "pow": -10, "good": "命中後把目標拉近 4 公尺"},
	"knock": {"name": "震退", "kind": "field", "icon": "push", "fit": ["傷害"], "pow": -10, "good": "命中後推開 3 公尺；拉人的招式則多拉 3 公尺"},
	"flip": {"name": "反轉", "kind": "field", "icon": "swirl", "fit": ["推拉"], "good": "推變成拉，拉變成推"},
	"ram": {"name": "重撞", "kind": "field", "icon": "hammer", "fit": ["推拉"], "good": "目標撞到障礙或別人時，多受 2d6 傷害並倒地", "bad": "推拉距離不能再靠其他寶石增加"},
	"firepath": {"name": "火徑", "kind": "field", "icon": "flames", "fit": ["位移"], "cd": 1, "good": "經過的路線燒起來，持續 2 回合"},
	"icepath": {"name": "冰徑", "kind": "field", "icon": "snow", "fit": ["位移"], "cd": 1, "good": "經過的路線結冰，持續 2 回合"},
	"blastoff": {"name": "殘影爆破", "kind": "field", "icon": "burst", "fit": ["位移"], "cd": 1, "good": "出發的位置爆炸，對 2.5 公尺內敵人造成 2d6＋等級傷害"},
	"scorch": {"name": "焦土", "kind": "field", "icon": "fire", "fit": ["傷害＋範圍"], "pow": -20, "good": "留下火焰地面 2 回合"},
	"slick": {"name": "潑油", "kind": "field", "icon": "jug", "fit": ["範圍"], "pow": -10, "good": "留下油漬 2 回合，碰到火會燒起來"},
	"freeze": {"name": "凝冰", "kind": "field", "icon": "blizzard", "fit": ["傷害＋範圍"], "pow": -15, "good": "留下冰面 2 回合"},
	"bog": {"name": "毒沼", "kind": "field", "icon": "cloud", "fit": ["傷害＋範圍"], "pow": -20, "good": "留下毒霧 2 回合，碰到火會爆燃"},
	"hallow": {"name": "聖痕", "kind": "field", "icon": "sun", "fit": ["範圍"], "pow": -20, "good": "留下聖域 2 回合，治療站在上面的隊友"},
	"detonate": {"name": "引爆地面", "kind": "field", "icon": "bomb", "fit": ["傷害＋範圍"], "good": "用掉範圍內的地面效果，每片多 2 顆傷害骰，最多 3 片", "bad": "地面效果會消失"},
	"lasting": {"name": "綿延", "kind": "field", "icon": "hourglass", "fit": ["地面"], "cd": 1, "good": "招式留下的地面效果多 2 回合"},
	# ---- 支援 ----
	"share": {"name": "均霑", "kind": "help", "icon": "bless", "fit": ["治療＋單體隊友", "護盾＋單體隊友", "增益＋單體隊友"], "pow": -10, "good": "目標 3 公尺內的其他隊友得到五成效果，增益則少 1 回合"},
	"bond": {"name": "連心", "kind": "help", "icon": "heart", "fit": ["治療＋單體隊友", "護盾＋單體隊友", "增益＋單體隊友"], "cd": 1, "good": "自己也得到五成效果，增益則少 1 回合"},
	"healchain": {"name": "治療鏈", "kind": "help", "icon": "chain", "fit": ["治療＋單體隊友"], "pow": -20, "good": "跳向 8 公尺內另外 2 名受傷最重的隊友，每跳少三成"},
	"overflow": {"name": "滿溢", "kind": "help", "icon": "jug", "fit": ["治療"], "good": "超過上限的治療變成護盾值，滿血也能使用"},
	"slowheal": {"name": "緩釋", "kind": "help", "icon": "hourglass", "fit": ["治療"], "pow": 50, "good": "改成 3 回合內分次恢復", "bad": "不能救起倒下的人"},
	"triage": {"name": "急救", "kind": "help", "icon": "cross", "fit": ["治療"], "good": "目標倒下或生命低於三成時，威力 +50%", "bad": "其他時候威力 -20%"},
	"purify": {"name": "淨化", "kind": "help", "icon": "drop", "fit": ["治療", "護盾"], "pow": -10, "good": "移除每名目標一個負面狀態"},
	"inspire": {"name": "激勵", "kind": "help", "icon": "banner", "fit": ["隊友"], "cd": 1, "good": "每名目標的下一次攻擊威力 +25%"},
	"hasten": {"name": "提速", "kind": "help", "icon": "wind", "fit": ["隊友"], "good": "每名目標下回合移動 +4 公尺"},
	"thornveil": {"name": "荊棘護罩", "kind": "help", "icon": "fang", "fit": ["護盾", "增益"], "pow": -10, "good": "效果期間，近戰命中受保護者的敵人受到 4＋等級傷害"},
	"shieldburst": {"name": "爆盾", "kind": "help", "icon": "burst", "fit": ["護盾"], "pow": -10, "good": "護盾被打破時爆炸，對 2.5 公尺內敵人造成 2d6＋等級傷害"},
	"standard": {"name": "戰旗", "kind": "help", "icon": "tent", "fit": ["增益＋範圍"], "good": "在原地插旗 3 回合，走進範圍的隊友都有效果", "bad": "走出去就失效"},
	"judge": {"name": "聖罰", "kind": "help", "icon": "smite", "fit": ["治療＋單體隊友"], "pow": -10, "good": "也能對敵人使用，改成造成同樣多的神聖傷害，豁免成功減半"},
	"spoils": {"name": "分享戰果", "kind": "help", "icon": "coin", "fit": ["增益"], "cd": 1, "good": "受你增益的隊友擊倒敵人時，你恢復 1 點能量，每場最多 2 點"},
	# ---- 召喚 ----
	"swarm": {"name": "成群", "kind": "summon", "icon": "paw", "fit": ["召喚"], "good": "多召喚一隻", "bad": "每隻生命與傷害 -35%"},
	"giant": {"name": "巨獸", "kind": "summon", "icon": "horns", "fit": ["召喚"], "sp": 1, "good": "體型變大，生命 +60%、傷害 +40%", "bad": "同時只能有一隻"},
	"feral": {"name": "狂化", "kind": "summon", "icon": "rage", "fit": ["召喚"], "good": "同伴傷害 +40%，移動 +3 公尺", "bad": "每回合失去一成五生命"},
	"bodyguard": {"name": "護主", "kind": "summon", "icon": "shield", "fit": ["召喚"], "good": "同伴在你 4 公尺內時，替你承受三成傷害"},
	"corpse": {"name": "殘骸爆裂", "kind": "summon", "icon": "bomb", "fit": ["召喚"], "good": "同伴倒下時爆炸，對 3 公尺內敵人造成 2d6＋等級傷害", "bad": "生命 -15%"},
	"recall": {"name": "歸還", "kind": "summon", "icon": "ether", "fit": ["召喚"], "good": "同伴倒下時你恢復 1 點能量，每場最多 2 點", "bad": "生命 -15%"},
	"undyingsoul": {"name": "不散之魂", "kind": "summon", "icon": "skull", "fit": ["召喚"], "good": "同伴第一次倒下時，以四成生命站起來", "bad": "傷害 -15%"},
	"callout": {"name": "叫陣", "kind": "summon", "icon": "roar", "fit": ["召喚"], "good": "同伴出場時挑釁 5 公尺內的敵人 2 回合"},
	# ---- 雙刃 ----
	"wild": {"name": "狂亂", "kind": "edge", "icon": "dice", "fit": ["傷害＋單體"], "pow": 60, "good": "力道大增", "bad": "射程內隨機挑敵人，不能指定"},
	"havoc": {"name": "無差別", "kind": "edge", "icon": "blast", "fit": ["傷害＋範圍＋不傷隊友"], "pow": 40, "good": "力道大增", "bad": "必定連隊友一起打"},
	"heavy": {"name": "沉重", "kind": "edge", "icon": "hammer", "fit": ["傷害"], "pow": 50, "good": "力道大增", "bad": "用完不能移動，下回合移動減半"},
	"weary": {"name": "力竭", "kind": "edge", "icon": "down", "fit": ["傷害"], "pow": 50, "good": "力道大增", "bad": "下回合沒有附贈動作"},
	"openguard": {"name": "門戶大開", "kind": "edge", "icon": "ambush", "fit": ["傷害"], "pow": 40, "good": "力道大增", "bad": "到下回合開始，自己防禦 -4"},
	"allin": {"name": "孤注", "kind": "edge", "icon": "bloodcut", "fit": ["傷害"], "pow": 60, "good": "力道大增", "bad": "自己失去所造成傷害兩成的生命，最少剩 1"},
	"gambler": {"name": "賭徒", "kind": "edge", "icon": "coin", "fit": ["傷害"], "good": "每次擲 d20：15 以上威力加倍，8～14 正常", "bad": "7 以下威力減半"},
	"crescendo": {"name": "越戰越狂", "kind": "edge", "icon": "flames", "fit": ["傷害＋耗能"], "good": "本場每用過一次，威力 +25%", "bad": "每用過一次，能量消耗也 +1"},
	# ---- 傳奇 ----
	"endless": {"name": "無盡迴響", "kind": "myth", "icon": "swirl", "fit": ["傷害"], "pow": -15, "good": "每次放完有三成五機率免費再放一次，最多連續 5 次"},
	"duet": {"name": "雙招", "kind": "myth", "icon": "daggers", "fit": ["任何"], "cd": 3, "good": "使用時，同時放出技能列右邊那一招", "bad": "兩招能量都要付"},
	"aura": {"name": "常駐光環", "kind": "myth", "icon": "sun", "fit": ["增益＋自身＋範圍"], "auto": "整場自動生效", "good": "不用施放，整場都對周圍隊友生效；施放時才觸發的寶石不會作用", "bad": "能量上限 -2"},
	"cataclysm": {"name": "天災", "kind": "myth", "icon": "meteor", "fit": ["傷害＋範圍＋遠程"], "no": "位移", "pow": -60, "good": "範圍變成全場", "bad": "敵我不分、每場一次"},
	"reap": {"name": "收命", "kind": "myth", "icon": "skull", "fit": ["傷害＋單體"], "cd": 2, "good": "打完後，生命低於兩成的目標直接倒下，對首領無效"},
	"explode": {"name": "連爆骰", "kind": "myth", "icon": "dice", "fit": ["傷害"], "good": "每顆傷害骰擲出最大值時再多擲一顆，可以連續", "bad": "固定傷害減半"},
	"fate": {"name": "逆命", "kind": "myth", "icon": "eye", "fit": ["傷害"], "cd": 2, "good": "命中擲兩次取高，敵人的豁免擲兩次取低"},
	"souldrink": {"name": "飲魂成長", "kind": "myth", "icon": "drain", "fit": ["傷害"], "good": "這一輪每用它擊倒 4 名敵人，這招永久傷害 +1，最多 +10", "bad": "取下寶石就歸零"},
	"mirror": {"name": "鏡影", "kind": "myth", "icon": "moon", "fit": ["任何"], "cd": 2, "good": "使用後留下鏡影，它會重複你下一招，威力五成"},
	"voidfuel": {"name": "虛空供能", "kind": "myth", "icon": "ether", "fit": ["耗能"], "cd": 3, "good": "不花能量"},
	"unison": {"name": "齊心", "kind": "myth", "icon": "swords", "fit": ["傷害＋單體"], "cd": 2, "good": "命中後，目標旁的隊友各跟著普通攻擊一次，威力五成"},
	"singularity": {"name": "奇點", "kind": "myth", "icon": "grasp", "fit": ["傷害＋範圍"], "cd": 1, "good": "先把附近敵人往中心拉 3 公尺，再造成傷害"},
	"chaos": {"name": "萬象", "kind": "myth", "icon": "crown", "fit": ["傷害"], "good": "每次隨機換一種屬性，並附上該屬性的狀態 2 回合", "bad": "無法預先知道是哪一種"},
	# ---- 流派專屬 ----
	"fort": {"name": "移動堡壘", "kind": "path", "icon": "tent", "skill": "wall", "good": "受保護的隊友受到的範圍與直線傷害減半"},
	"handoff": {"name": "傳令", "kind": "path", "icon": "banner", "skill": "surge", "good": "可以改給 6 公尺內的隊友，他下回合多一個動作"},
	"runthrough": {"name": "穿身斬", "kind": "path", "icon": "pierce", "skill": "charge", "good": "衝過目標停在身後，沿路其他敵人受五成傷害"},
	"followup": {"name": "順勢追打", "kind": "path", "icon": "fists", "skill": "trip", "good": "絆倒目標後，立刻免費普通攻擊它一次"},
	"blooddebt": {"name": "血債", "kind": "path", "icon": "pact", "skill": "bloodcut", "good": "自己每少一成生命，威力 +8%"},
	"stormeye": {"name": "風眼", "kind": "path", "icon": "eye", "skill": "whirl", "good": "轉之前先把 5 公尺內的敵人拉到身邊"},
	"skyfall": {"name": "天降", "kind": "path", "icon": "meteor", "skill": "leap", "good": "從高台起跳時威力加倍"},
	"morale": {"name": "戰意高漲", "kind": "path", "icon": "rage", "skill": "roar", "good": "每嚇到一名敵人，自己武器傷害 +1，持續 3 回合"},
	"coldblood": {"name": "見血封喉", "kind": "path", "icon": "bloodcut", "skill": "throat", "good": "隱身中使出時，傷害骰加倍"},
	"double": {"name": "分身", "kind": "path", "icon": "ambush", "skill": "blink", "good": "在出發處留下分身 2 回合，敵人會把它當成你來打"},
	"livefog": {"name": "活霧", "kind": "path", "icon": "wind", "skill": "smog", "good": "毒霧每回合朝最近的敵人飄 3 公尺"},
	"recover": {"name": "收刀", "kind": "path", "icon": "back", "skill": "knives", "good": "每一刀都命中時，返還這招的能量"},
	"whistle": {"name": "指揮哨", "kind": "path", "icon": "paw", "skill": "packhunt", "good": "你的座狼立刻各攻擊一次"},
	"flint": {"name": "絆發火石", "kind": "path", "icon": "fire", "skill": "oilshot", "good": "第一名走進油漬的敵人會把整片點燃"},
	"sharper": {"name": "越穿越利", "kind": "path", "icon": "arrow", "skill": "pierce", "good": "每穿過一名單位，對下一名的威力 +25%"},
	"reaim": {"name": "轉火", "kind": "path", "icon": "target", "skill": "rapid", "good": "目標倒下後，剩下的箭射向最近的敵人"},
	"wildfire": {"name": "燎原", "kind": "path", "icon": "flames", "skill": "firewall", "good": "火場每回合往外擴大 0.8 公尺"},
	"twostep": {"name": "雙人迷蹤", "kind": "path", "icon": "hand", "skill": "misty", "good": "帶著身旁一名隊友一起移動"},
	"icehall": {"name": "冰封長廊", "kind": "path", "icon": "blizzard", "skill": "icelance", "good": "沿著直線留下冰面 2 回合"},
	"rod": {"name": "避雷針", "kind": "path", "icon": "bolt", "skill": "thunder", "good": "下回合開始時，同一目標再挨一次五成威力的落雷"},
	"walker": {"name": "隨行聖域", "kind": "path", "icon": "boot", "skill": "sanctum", "good": "聖域跟著你移動"},
	"choir": {"name": "合唱", "kind": "path", "icon": "roar", "skill": "hymn", "good": "範圍內每有一名隊友，每人的護盾值再 +2"},
	"verdict": {"name": "審判", "kind": "path", "icon": "hammer", "skill": "smite", "good": "目標已經暈眩或緩速時，多 3 顆傷害骰"},
	"oath": {"name": "替身誓約", "kind": "path", "icon": "heart", "skill": "guard", "good": "目標受到的傷害有一半由你承受"},
	"jinx": {"name": "厄運使魔", "kind": "path", "icon": "eye", "skill": "imp", "good": "小惡魔命中時，目標被詛咒 1 回合"},
	"maw": {"name": "深淵巨口", "kind": "path", "icon": "fang", "skill": "grasp", "good": "被拉到中心的敵人定身 1 回合"},
	"voidsweep": {"name": "虛空橫掃", "kind": "path", "icon": "beam", "skill": "voidray", "pow": -20, "good": "直線改成 60 度扇形"},
	"noescape": {"name": "無處可逃", "kind": "path", "icon": "boot", "skill": "dread", "good": "恐懼期間，目標每移動 3 公尺受到 1d6 黑暗傷害"},
	"tornado": {"name": "龍捲", "kind": "path", "icon": "wind", "skill": "cyclone", "good": "踢完會往敵人最多的地方移動最多 4 公尺，再踢一次，威力五成"},
	"skim": {"name": "蜻蜓點水", "kind": "path", "icon": "cloud", "skill": "dragon", "good": "第二擊會衝向另一名敵人，身邊沒有別人就打原本的目標"},
	"qiguard": {"name": "罡氣護身", "kind": "path", "icon": "dome", "skill": "spiritline", "good": "直線上的隊友獲得 6＋等級的護盾值"},
	"inch": {"name": "寸勁", "kind": "path", "icon": "fist", "skill": "palm", "good": "多 3 顆傷害骰", "bad": "不再推開目標"},
}
## 會亂掉或看使用習慣的，一鍵裝填不會自己選
const ODD := ["riposte", "critcast", "charge", "instant", "hurl", "swap", "flip", "wild", "havoc", "swan", "bloodprice", "pour", "heavy", "weary", "openguard",
	"allin", "crescendo", "cataclysm", "duet", "aura", "orbit", "react", "topple", "pin", "judge", "slowheal", "toline", "ring", "narrow", "overwall",
	"hop", "tug", "knock", "inch", "standard", "voidfuel", "slick", "scorch", "bog", "freeze"]


# ---------- 標籤與可裝條件 ----------

## 招式有哪些標籤，由資料自動判斷。s 是還沒算寶石的招式
static func tags(s: Dictionary) -> Array:
	var out := []
	var put := func(yes: bool, tag: String) -> void:
		if yes and not out.has(tag):
			out.append(tag)
	var heal: bool = s.has("heal")
	var harm: bool = s.n > 0 and not heal
	put.call(s.id != "attack", "任何")
	put.call(harm, "傷害")
	put.call(s.has("weapon"), "武器")
	put.call(heal, "治療")
	put.call(s.has("temp"), "護盾")
	put.call(s.tgt == "foe", "單體")
	put.call(s.r > 0, "範圍")
	put.call(s.has("line"), "直線")
	put.call(Battle.is_ranged(s), "遠程")
	put.call(not Battle.is_ranged(s) and (s.tgt == "foe" or (s.tgt == "self" and harm)), "近戰")
	put.call(s.tgt == "self", "自身")
	put.call(s.tgt == "ally" or s.has("allies"), "隊友")
	put.call(s.tgt == "ally", "單體隊友")
	put.call(s.has("foes"), "不傷隊友")
	if s.has("fx") and s.fx[0] != "disengage":
		put.call(true, "減益" if Data.STATUS[s.fx[0]].has("bad") else "增益")
		put.call(not s.fx[0] in ["stun", "prone", "rooted"], "持續")
	put.call(s.has("tp") or s.has("strike") or s.has("dash"), "位移")
	put.call(s.push != 0.0, "推拉")
	put.call(s.has("surf"), "地面")
	put.call(s.has("summon"), "召喚")
	put.call(s.cost == "a", "主動作")
	put.call(s.sp > 0, "耗能")
	return out


static func raw(u: Unit, skill: String) -> Dictionary:
	return Data.attack(u) if skill == "attack" else Data.SKILLS[skill]


## 這顆裝不裝得進這招（不管插槽滿不滿）
static func fits(id: String, u: Unit, skill: String) -> bool:
	var g: Dictionary = GEMS[id]
	if g.has("skill"):
		return g.skill == skill
	var had: Array = tags(Data.resolve(u, raw(u, skill), skill, true))
	return not had.has(g.get("no", "")) and g.fit.any(func(way): return Array(way.split("＋")).all(func(t): return had.has(t)))


## 現在為什麼不能裝；空字串代表可以
static func blocked(id: String, u: Unit, skill: String) -> String:
	if not fits(id, u, skill):
		return "這招裝不下"
	var have: Array = u.sockets.get(skill, [])
	if have.has(id):
		return "同一招不能裝兩顆一樣的"
	var kind: String = GEMS[id].kind
	if kind == "myth":
		if u.sockets.values().any(func(list): return list.any(func(k): return GEMS[k].kind == "myth")):
			return "每人最多 1 顆傳奇"
	elif KINDS[kind].has("one") and have.any(func(k): return GEMS[k].kind == kind):
		return "每招最多 1 顆「%s」" % KINDS[kind].name
	if have.size() >= slots(u, skill):
		return "插槽滿了"
	return ""


## 這招有幾個插槽：一開始 1 個，打孔 +1，流派大型天賦 +1；普通攻擊固定 1 個
static func slots(u: Unit, skill: String) -> int:
	var path := Talents.path_of(u, skill)
	return 1 if skill == "attack" else 1 + int(u.holes.has(skill)) + int(path != "" and u.talents.has(path + ".big"))


static func where(id: String) -> String:
	var g: Dictionary = GEMS[id]
	return "只能裝「%s」" % Data.SKILLS[g.skill].name if g.has("skill") else "可裝：" + "／".join(g.fit) + ("（%s除外）" % g.no if g.has("no") else "")


static func cost(id: String) -> String:
	var g: Dictionary = GEMS[id]
	var out := []
	if g.get("pow", 0) != 0:
		out.append("威力 %+d%%" % g.pow)
	if g.get("cd", 0) > 0:
		out.append("冷卻 %d" % g.cd)
	if g.get("sp", 0) != 0:
		out.append("能量 %+d" % g.sp)
	if g.has("bad"):
		out.append(g.bad)
	return "、".join(out)


static func desc(id: String) -> String:
	var c := cost(id)
	return GEMS[id].good + ("（%s）" % c if c else "")


static func price(id: String) -> int:
	return MYTH_PRICE if GEMS[id].kind == "myth" else PRICE


# ---------- 改招式 ----------

## 把插槽裡的寶石算進招式。u.used 的 battle_n_<招式> 是本場用過幾次
static func apply(u: Unit, s: Dictionary) -> void:
	var g := {}
	for id in u.sockets[s.id]:
		if GEMS.has(id):
			g[id] = true
	if g.is_empty():
		return
	s.g = g
	for id in g:
		var x: Dictionary = GEMS[id]
		s.pow += x.get("pow", 0) / 100.0
		s.cd += x.get("cd", 0)
		s.sp += x.get("sp", 0)
		if x.has("auto"):
			s.auto = x.auto
	var times: int = u.used.get("battle_n_" + s.id, 0)
	s.add = []
	s.again = []
	_shape(s, g)
	_elem(u, s, g, times)
	for o in [["topple", ["prone", 1]], ["pin", ["rooted", 1]], ["scare", ["fear", 1]], ["tag", ["mark", 2]], ["curse", ["hex", 2]], ["provoke", ["taunt", 1]], ["crack", ["sunder", 2]]]:
		if g.has(o[0]):
			s.add.append(o[1])
	if g.has("extend"):
		s.fx = [s.fx[0], s.fx[1] + 1]
	# 施放
	if g.has("echo"):
		s.again = [1.0]
	if g.has("triple"):
		s.scale *= 0.5
		s.again = [1.0, 1.0]
	if g.has("comeback"):
		s.again.append(0.5)
	if g.has("quick"):
		s.cost = "b"
	if g.has("instant"):
		if times == 0:
			s.cost = ""
		else:
			s.cd += 1
	# 資源
	if g.has("warmup"):
		if times == 0:
			s.sp = 0
		else:
			s.cd += 1
	if g.has("crescendo"):
		s.pow += 0.25 * times
		s.sp += times
	s.sp = maxi(0, s.sp)
	if g.has("voidfuel"):
		s.sp = 0
	if g.has("bloodprice"):
		s.hp_cost += 0.08 * s.sp
		s.sp = 0
	if g.has("pour") and u.sp > s.sp:
		s.pow += 0.3 * (u.sp - s.sp)
		s.sp = u.sp
	if g.has("swan") or g.has("cataclysm"):
		s.once = true
	# 戰場
	if g.has("knock") and not g.has("ram"):
		s.push += 3.0 if s.push >= 0 else -3.0
	if g.has("flip"):
		s.push = -s.push
	if g.has("rushin"):
		s.rng = s.rng + 4.0 if s.has("strike") else maxf(s.rng, 6.0)
		s.strike = true
	for o in [["scorch", "fire"], ["slick", "oil"], ["freeze", "ice"], ["bog", "poison"], ["hallow", "holy"], ["icehall", "ice"]]:
		if g.has(o[0]):
			s.surfs = s.get("surfs", []) + [[o[1], 2]]
	if g.has("lasting"):
		s.surf = [s.surf[0], s.surf[1] + 2]
	if g.has("precise"):
		s.aim = s.get("aim", 0) + 3
	if g.has("havoc"):
		s.erase("foes")
	if g.has("swarm"):
		s.summon = [s.summon[0], s.summon[1] + 1]
	if g.has("giant"):
		s.summon = [s.summon[0], 1]
	if g.has("handoff"):
		s.tgt = "ally"
		s.rng = 6.0
	if g.has("inch"):
		s.push = 0.0
		s.n += 3
	if g.has("calm"):
		s.cd -= 1
	s.cd = clampi(s.cd, 0, COOL_MAX)


static func _shape(s: Dictionary, g: Dictionary) -> void:
	if g.has("widen"):
		s.r *= 1.4
	if g.has("narrow"):
		s.r *= 0.5
	if g.has("toline"):
		s.line = clampf(s.r * 0.4, 1.0, 2.0)
		s.r = 0.0
		s.tgt = "ground"
	if g.has("rain"):
		s.r *= 0.5
		s.scale *= 0.6
	if g.has("overwall"):
		s.rng = maxf(3.0, s.rng - 3.0)
		s.blind = true
	if g.has("pointblank"):
		s.rng = maxf(3.0, s.rng - 4.0)
	if g.has("cleave"):
		s.share = 1.0 if s.has("sweep") else 0.5
		s.sweep = 2.6
	if g.has("polearm"):
		if not s.has("strike"):
			s.near = true # 還是近戰，不吃遠程的劣勢
		s.rng += 2.0
	if g.has("hurl"):
		s.erase("strike")
		s.rng = maxf(s.rng, 10.0)
	if g.has("orbit"):
		s.tgt = "self"
		s.foes = true
		s.scale *= 0.4
	if g.has("cataclysm"):
		s.r = 60.0
		s.blind = true
		s.erase("foes")
	if g.has("voidsweep"):
		s.cone = PI / 6 # 左右各 30 度


const RANDOM := [["fire", "burn"], ["cold", "slow"], ["bolt", "sunder"], ["poison", "poison"], ["holy", "mark"], ["dark", "hex"]]

static func _elem(u: Unit, s: Dictionary, g: Dictionary, times: int) -> void:
	var to := ""
	var state := []
	if g.has("tofire") or (g.has("seesaw") and times % 2 == 0):
		to = "fire"
		state = ["burn", 2]
	elif g.has("tocold") or g.has("seesaw"):
		to = "cold"
		state = ["slow", 1]
	elif g.has("tobolt"):
		to = "bolt"
	elif g.has("topoison"):
		to = "poison"
		state = ["poison", 2]
	elif g.has("toholy"):
		to = "holy"
	elif g.has("todark"):
		to = "dark"
	if to:
		s.elem = to
	if state:
		s.add.append(state)


## 看目標與局面才知道的威力加減
static func more(b: Battle, u: Unit, s: Dictionary, x: Unit, from: Vector3) -> float:
	var v := 0.0
	var gap := Arena.flat(from, x.position)
	for id in s.g:
		match id:
			"todark": v += 0.3 if x.has("hex") or x.has("fear") else 0.0
			"refract":
				var last: String = u.used.get("battle_elem", "")
				v += 0.0 if last == "" else 0.3 if last != s.elem else -0.1
			"finisher": v += 0.5 if x.hp < x.max_hp * 0.35 else -0.2 if x.hp >= x.max_hp else 0.0
			"firstcut": v += 0.4 if x.hp >= x.max_hp else 0.0
			"lone": v += -0.1 if b.mates(u).any(func(y): return y != u and Arena.flat(y.position, from) <= 5.0) else 0.3
			"gang": v += minf(0.3, 0.1 * b.mates(u).filter(func(y): return y != u and Arena.flat(y.position, x.position) <= Data.MELEE + 0.3).size())
			"afar": v += 0.3 if gap > 8.0 else -0.3 if gap < 4.0 else 0.0
			"pointblank": v += 0.3 if gap <= 3.0 else 0.0
			"polearm": v -= 0.15 if gap <= Data.MELEE else 0.0
			"height": v += 0.35 if from.y - x.position.y > 0.4 else 0.0
			"desperate": v += 0.4 if u.hp * 2 < u.max_hp else 0.0
			"brace": v += 0.3 if u.moved < 0.3 and Arena.flat(from, u.position) < 0.3 else 0.0
			"momentum":
				var far := u.moved + Arena.flat(from, u.position)
				v += minf(0.4, 0.1 * int(far / 3.0)) if far >= 0.3 else -0.1
			"combo": v += 0.2 * u.casts if u.casts > 0 else -0.1
			"slayer": v += 0.25 if x.boss or x.affixes else -0.1
			"weakspot":
				var bad := x.ills().size()
				v += minf(0.48, 0.12 * bad) if bad else -0.1
			"deadly": v -= 0.1
			"avenge": v += [0.0, 0.25, 0.6][u.grudge]
			"blooddebt": v += 0.8 * (1.0 - float(u.hp) / u.max_hp)
	return v


## 給 AI 估算：這一招總共會放出幾次的份量
static func casts(s: Dictionary) -> float:
	var n := 1.0
	for k in s.get("again", []):
		n += k
	for o in [["after", 0.45], ["totem", 1.0], ["orbit", 2.0], ["endless", 0.5], ["tornado", 0.4], ["rod", 0.5], ["chain", 0.6], ["spray", 0.8], ["rain", 0.5], ["fork", 0.4], ["thru", 0.2], ["charge", -0.3]]:
		if s.g.has(o[0]):
			n += o[1]
	return n
