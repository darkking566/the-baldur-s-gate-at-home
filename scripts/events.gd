class_name Events
## 奇遇：每次營地後打贏第一場會遇到一件，二到三個選項挑一個。怎麼結算在 Run.choose。
## price 要付的金幣；odds 成功機率（沒寫就是必定成功），失敗走 lose；gain、lose 的鍵見 Run.grant

const TABLE := {
	"peddler": {"name": "流動攤販", "icon": "coin", "text": "攤販掀開布簾：「就這幾樣，不講價。」", "picks": [
		{"name": "買一件裝備", "price": 55, "desc": "稀有以上", "gain": {"gear": 2}},
		{"name": "買一包寶石", "price": 40, "desc": "隨機兩顆", "gain": {"gems": 2}},
		{"name": "看看就好", "desc": "什麼都不買", "gain": {}}]},
	"healer": {"name": "遊方醫者", "icon": "heart", "text": "醫者看了看你們的傷口，伸出手掌。", "picks": [
		{"name": "請他全力醫治", "price": 40, "desc": "全隊生命全滿，恢復 2 點能量", "gain": {"heal": 1.0, "sp": 2}},
		{"name": "只要繃帶", "desc": "全隊恢復兩成五生命", "gain": {"heal": 0.25}}]},
	"gambler": {"name": "場外賭桌", "icon": "dice", "text": "莊家搖著骰盅：「押大押小？」", "picks": [
		{"name": "小賭一把", "price": 30, "odds": 0.55, "desc": "贏了拿回 75 金幣", "gain": {"gold": 75}, "lose": {}},
		{"name": "大賭一把", "price": 80, "odds": 0.45, "desc": "贏了得到一件傳奇裝備", "gain": {"gear": 3}, "lose": {}},
		{"name": "不賭", "desc": "什麼都不發生", "gain": {}}]},
	"altar": {"name": "血祭壇", "icon": "drain", "text": "石槽裡的血還沒乾。壇上放著一顆發光的寶石。", "picks": [
		{"name": "獻血", "desc": "全隊失去三成五生命，得到一顆傳奇或流派寶石", "gain": {"hurt": 0.35, "myth": 1}},
		{"name": "刮下金漆", "desc": "得到 45 金幣", "gain": {"gold": 45}}]},
	"armory": {"name": "廢棄軍械庫", "icon": "swords", "text": "門後堆滿生鏽的兵器，深處有東西在反光。", "picks": [
		{"name": "往深處走", "odds": 0.6, "desc": "得到一件稀有以上的裝備；失敗會觸動機關，全隊失去兩成五生命", "gain": {"gear": 2}, "lose": {"hurt": 0.25}},
		{"name": "拿門邊那件", "desc": "得到一件隨機裝備", "gain": {"gear": 0}}]},
	"veteran": {"name": "退役鬥士", "icon": "helm", "text": "老鬥士敲敲地面：「我教你們兩手。」", "picks": [
		{"name": "付學費", "price": 70, "desc": "全隊每人得到 1 點天賦，下次營地可以用", "gain": {"points": 1}},
		{"name": "請他磨刀", "price": 25, "desc": "武器最差的一人，武器 +1", "gain": {"weapon": 1}},
		{"name": "聽他說故事", "desc": "全隊恢復 1 點能量", "gain": {"sp": 1}}]},
	"fans": {"name": "狂熱觀眾", "icon": "banner", "text": "一群人堵住去路，喊著你們的名字。", "picks": [
		{"name": "當場表演", "desc": "得到 70 金幣，全隊能量 -1", "gain": {"gold": 70, "sp": -1}},
		{"name": "收下禮物", "desc": "得到兩份隨機道具", "gain": {"items": 2}}]},
	"spring": {"name": "能量泉", "icon": "ether", "text": "藍光從石縫裡湧出來，摸起來是溫的。", "picks": [
		{"name": "喝下去", "desc": "全隊恢復 3 點能量", "gain": {"sp": 3}},
		{"name": "泡進去", "desc": "全隊恢復五成生命", "gain": {"heal": 0.5}},
		{"name": "撈池底", "odds": 0.7, "desc": "得到兩顆寶石；失敗會滑倒，全隊失去一成五生命", "gain": {"gems": 2}, "lose": {"hurt": 0.15}}]},
	"coffer": {"name": "封印的箱子", "icon": "chain", "text": "箱子上纏著鐵鍊，刻著「別打開」。", "picks": [
		{"name": "打開", "desc": "得到一件詛咒裝：數值全是目前最高級，但帶著一個缺點", "gain": {"cursed": 1}},
		{"name": "連箱子賣掉", "desc": "得到 50 金幣", "gain": {"gold": 50}}]},
	"smith": {"name": "流浪鐵匠", "icon": "hammer", "text": "爐火燒得正旺，鐵匠看了一眼你們的護甲。", "picks": [
		{"name": "補強護甲", "price": 35, "desc": "護甲最差的一人，護甲 +1", "gain": {"armor": 1}},
		{"name": "整套翻新", "price": 90, "desc": "武器最差的兩人武器 +1，護甲最差的兩人護甲 +1", "gain": {"weapon": 2, "armor": 2}},
		{"name": "幫他拉風箱", "desc": "得到 25 金幣", "gain": {"gold": 25}}]},
	"idol": {"name": "裂開的神像", "icon": "star", "text": "神像只剩半張臉，另一半的眼睛還在發亮。", "picks": [
		{"name": "跪下祈禱", "odds": 0.5, "desc": "得到一個隨機祝福；失敗會被石塊砸中，全隊失去三成生命", "gain": {"boon": 1}, "lose": {"hurt": 0.3}},
		{"name": "擦乾淨就走", "desc": "全隊恢復兩成生命與 1 點能量", "gain": {"heal": 0.2, "sp": 1}}]},
	"smuggler": {"name": "走私客", "icon": "jug", "text": "「急著出清，今晚就走。」他把箱子推過來。", "picks": [
		{"name": "整箱包下", "price": 45, "desc": "得到四份隨機道具", "gain": {"items": 4}},
		{"name": "搶過來", "odds": 0.5, "desc": "得到四份隨機道具；失敗會被砍，全隊失去兩成五生命", "gain": {"items": 4}, "lose": {"hurt": 0.25}},
		{"name": "檢舉他", "desc": "得到 35 金幣", "gain": {"gold": 35}}]},
}
