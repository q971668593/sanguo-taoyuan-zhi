extends RefCounted

const START = [[5,6],[3,8],[5,9],[4,7],[7,6],[9,4],[8,1],[10,2]]
const NAMES = ["阿七","关羽","张飞","刘备","刀客","枪兵","弓手","守将"]
const LIFE = [96,148,158,118,75,82,64,128]
const DEFENSE = [4,9,8,6,5,6,3,8]
# 第五级的初始值与各自的成长，按人物固定，不随武器变化。
const ATTR=["武力","体质","速度","智慧","法术","法力"]
const BASE=[
	[18,18,15,21,12,16],[30,29,11,19,12,16],[28,32,10,10,7,9],[22,23,12,28,26,32],
	[10,14,9,10,6,8],[11,16,8,9,5,7],[9,12,10,14,10,9],[14,25,9,17,12,16]]
const GROWTH=["BBSACB","SABBBB","ASCCDD","BBAASS","BCBCCD","BBCDDD","CCABCC","AABBCB"]
const RATES=[3.0,2.2,1.5,1.0,0.6]
const REACTIONS=["反击","闪避","格挡","以牙还牙"]
const REACT_DESC=["射程内还击，造成四成伤害","正面／侧面有 25%／15% 概率避开","正面／侧面格挡提高 25／15 个百分点","射程内返还实损的一半"]
const COST={"重斩":5,"突击":3,"远射":4,"鼓舞":4,"连偷":5}
const MAGIC={"火计":8,"水弹":6}
const BOOST={"重斩":10,"突击":6}
const TIPS={
	"重斩":"全力劈砍，额外伤害也参与暴击和格挡结算。",
	"突击":"突袭单个敌人，额外伤害也参与暴击和格挡结算。",
	"远射":"越过低处射击，过高的地形会挡住射线。不能贴身使用。",
	"鼓舞":"恢复范围内所有受伤友军的体力，包括自己。无人受伤时不消耗行动。",
	"火计":"以火焰攻击一个敌人。无视格挡和闪避，不暴击，也不触发反击。",
	"水弹":"凝水成球冲击一个敌人。无视格挡和闪避，不暴击，也不触发反击。",
	"偷师":"学会敌人的一项招式，使其本场失去该招。已学会的招式不能再偷。",
	"夺刃":"把敌人的武器收入行囊，使其徒手作战，无法格挡或还击。",
	"连偷":"一次偷师并夺走武器。需已会夺刃，或从这名敌人身上学会夺刃。"
}
const WEAPONS=["银钩短刀","青龙刀","蛇矛","双股剑","破甲刀","铁枪","硬弓","金背刀","长剑"]
const ATK=[16,26,22,16,15,9,12,6,17]
const TYPE=["刀","刀","枪","剑","刀","枪","弓","刀","剑"]
const TRAIT={"刀":"近身 · 暴击 +10%","枪":"直线两格 · 可隔人","弓":"射程 2～4 · 居高多一格","剑":"近身 · 无视 4 防御","拳":"徒手 · 仅近身"}
const TEACH=["突击","重斩","突击","火计","夺刃","突击","远射","重斩","重斩"]
# 备用装备与缴获物使用相同的物品编号，熟练度按人物和武器分别记录。
const GEAR=["木盾","布巾","皮甲","轻靴","玉佩","青骢马","兵法卷"]
const EFFECT=["防御 +2","法防 +3","防御 +4","移动 +1","法术 +4","移动 +2","攻击 +3"]
var bag=[8,5,6,9,10,11,12,13,14,15]
var mastery={}
var last_damage=0
var report=""
const HEADINGS = ["右下","左下","左上","右上"]
const BLOCK = [35,12,0]
const CRIT = [5,15,35]
const SIDES = ["正面","侧面","背面"]
var directions=[0,0,0,0,2,1,1,1]
var xp=[0,0,0,0,0,0,0,0]
var potions=3
var spent=false
var rng=RandomNumberGenerator.new()
var outcome=""
var upgraded=false
const SKILLS = ["偷师","重斩","突击","鼓舞","夺刃","突击","远射","重斩"]
var board
var units=[]
var loot=[]
var actor=0
var moved=false
var origin:Vector2i
var result=""
var turns=0

func _init(map):
	board=map
	for i in range(8):
		units.append({"x":START[i][0],"y":START[i][1],"hp":LIFE[i],"time":120.0/BASE[i][2],"armed":true,"skill":SKILLS[i],"learn":[],"gear":[i,-1,-1,-1,-1,-1,-1,-1],"level":5,"exp":0,"mp":BASE[i][5],"tp":10,"reaction":REACTIONS[[1,0,3,2,0,3,1,2][i]]})
	begin()

func loc(i):
	return Vector2i(units[i].x,units[i].y)

func place(i,c):
	units[i].x=c.x
	units[i].y=c.y

func at(c):
	for i in range(8):
		if units[i].hp>0 and loc(i)==c: return i
	return -1

func distance(a,b):
	var diff=(a-b).abs()
	return diff.x+diff.y

func paths(i):
	var start=loc(i)
	var found={start:[]}
	var queue=[start]
	var limit=move_limit(i)
	while not queue.is_empty():
		var c=queue.pop_front()
		if found[c].size()>=limit: continue
		for dir in board.DIRS:
			var dest=c+dir
			if found.has(dest) or at(dest)>=0 or not board.linked(c,dest,i==0): continue
			found[dest]=found[c]+[dest]
			queue.append(dest)
	return found

func order():
	var times=[]
	for u in units: times.append(u.time if u.hp>0 else INF)
	var list=[]
	for step in range(8):
		var i=times.find(times.min())
		list.append(i)
		times[i]+=120.0/stat(i,2)
	return list

func begin():
	actor=order()[0]
	moved=false
	report=""
	units[actor].tp=mini(10,units[actor].tp+2)
	spent=false
	origin=loc(actor)

func complete_action():
	spent=true
	if actor>=4 or units[actor].hp<=0 or not units.slice(4).any(func(u):return u.hp>0):
		finish()

func heal():
	if actor>=4 or spent or potions<=0: return 0
	var gain=mini(45,life(actor)-units[actor].hp)
	if gain<=0: return 0
	units[actor].hp+=gain
	potions-=1
	complete_action()
	return gain

func finish():
	turns+=1
	units[actor].time+=120.0/stat(actor,2)
	var alive=[0,0]
	for i in range(8):
		if units[i].hp>0: alive[i/4]+=1
	if alive[1]==0: result="胜利"
	elif alive[0]==0: result="败北"
	else: begin()

func stat(i,k,plus=0):
	var grade="SABCD".find(GROWTH[i][k])
	var rate=RATES[grade]
	if k==2: rate*=.5
	if k==5: rate*=1.5
	return BASE[i][k]+roundi((units[i].level-5+plus)*rate)

func life(i):
	return LIFE[i]+4*(stat(i,1)-BASE[i][1])

func defense(i):
	return DEFENSE[i]+(stat(i,1)-BASE[i][1])/3+2*int(units[i].gear[1]>=0)+4*int(units[i].gear[3]>=0)

func resist(i):
	return stat(i,3)/2+3*int(units[i].gear[2]>=0)

func magic(i):
	return stat(i,4)+4*int(units[i].gear[5]>=0)

func reward(i,amount):
	if i>=4 or units[i].hp<=0: return
	var u=units[i]
	u.exp+=amount
	if u.exp>=100:
		var old=life(i)
		var mana=stat(i,5)
		u.exp-=100
		u.level+=1
		u.hp+=life(i)-old
		u.mp+=stat(i,5)-mana
		report+="　%s升至%d级"%[NAMES[i],u.level]

func gear_name(id):
	if id<0: return "未装备"
	return WEAPONS[id] if id<9 else GEAR[id-9]

func slot_for(id):
	return maxi(0,id-8)

func equip(i,slot,id):
	if not preparing(i) or (id>=0 and (id not in bag or slot_for(id)!=slot)): return false
	var u=units[i]
	var old=u.gear[slot]
	if id==old: return false
	if id>=0: bag.erase(id)
	if old>=0: bag.append(old)
	if slot==0:
		if old>=0: mastery[Vector2i(i,old)]=xp[i]
		xp[i]=mastery.get(Vector2i(i,id),0)
		u.armed=id>=0
	u.gear[slot]=id
	return true

func preparing(i):
	return i==actor and i<4 and not moved and not spent and result==""

func weapon(i):
	return units[i].gear[0] if units[i].armed else -1

func style(i):
	return TYPE[weapon(i)] if weapon(i)>=0 else "拳"

func knows(i,key):
	var u=units[i]
	if i>=4: return key!="" and key==u.skill
	return key==u.skill or key in u.learn or (i==3 and key=="水弹") or (weapon(i)>=0 and TEACH[weapon(i)]==key) or (i==0 and key=="连偷")

func ready_for(i,key):
	return i==actor and result=="" and not spent and units[i].hp>0 and (key=="攻击" or knows(i,key)) and units[i].tp>=COST.get(key,0) and units[i].mp>=MAGIC.get(key,0)

func pay(i,key):
	var u=units[i]
	u.tp=mini(10,u.tp-COST.get(key,0)+(2 if key=="攻击" else 0))
	u.mp-=MAGIC.get(key,0)

func healing(i):
	return 10+stat(i,3)/2

func spell_power(i,kind="火计"):
	var total=magic(i)+stat(i,3)/2
	return roundi(total*.8) if kind=="水弹" else total

func inspire():
	var i=actor
	if not ready_for(i,"鼓舞"): return 0
	var gain=0
	for k in 4:
		if units[k].hp>0 and distance(loc(i),loc(k))<=2:
			var amount=mini(healing(i),life(k)-units[k].hp)
			units[k].hp+=amount
			gain+=amount
	if gain>0:
		pay(i,"鼓舞")
		reward(i,35)
		complete_action()
	return gain

func move_limit(i):
	return (6 if i==0 else 4)+int(units[i].gear[4]>=0)+2*int(units[i].gear[6]>=0)

func attack_cells(i,kind="攻击"):
	var cells=[]
	var origin_cell=loc(i)
	for c in board.cells:
		if c!=origin_cell and board.passable(c) and reach(i,origin_cell,c,kind):
			cells.append(c)
	return cells

func reach(i,from,to,kind="攻击"):
	var dh=board.height(from)-board.height(to)
	var dist=distance(from,to)
	if dist==0: return false
	if kind in MAGIC: return dist<=3
	if style(i)=="弓" or kind=="远射":
		if dist<2 or dist>(5 if kind=="远射" else 4+int(dh>0)): return false
		for k in range(1,dist):
			var c=Vector2i(Vector2(from).lerp(Vector2(to),float(k)/dist).round())
			if board.height(c)>max(board.height(from),board.height(to)): return false
		return true
	if abs(dh)>1: return false
	return dist==1 or (style(i)=="枪" and dist==2 and (from.x==to.x or from.y==to.y))

func tier(i):
	return 3 if xp[i]>=5 else (2 if xp[i]>=2 else 1)

func weapon_bonus(i):
	return ATK[weapon(i)]+(tier(i)-1)*4 if units[i].armed else 0

func power(i):
	return stat(i,0)+weapon_bonus(i)+3*int(units[i].gear[7]>=0)

func toward(delta):
	if abs(delta.x)>=abs(delta.y): return 0 if delta.x>0 else 2
	return 1 if delta.y>0 else 3

func angle_index(i,j):
	var delta=loc(i)-loc(j)
	if abs(delta.x)==abs(delta.y): return 1
	var diff=absi(toward(delta)-directions[j])
	return mini(diff,4-diff)

func physical(i,j):
	return maxi(1,power(i)-maxi(0,defense(j)-(4 if style(i)=="剑" else 0)))

func return_damage(i,j,damage):
	if damage<=0 or damage>=units[j].hp or not units[j].armed or not reach(j,loc(j),loc(i)): return 0
	match units[j].reaction:
		"反击": return maxi(1,roundi(physical(j,i)*.4))
		"以牙还牙": return maxi(1,roundi(damage*.5))
	return 0

func forecast(i,j,kind="攻击"):
	var side=angle_index(i,j)
	var r=units[j].reaction
	var spell=kind in MAGIC
	var base=physical(i,j)
	if spell: base=maxi(1,spell_power(i,kind)-resist(j))
	base+=BOOST.get(kind,0)
	var block=BLOCK[side]+([25,15,0][side] if r=="格挡" else 0) if units[j].armed and not spell else 0
	var evade=[25,15,0][side] if r=="闪避" and not spell else 0
	var crit=0 if spell else CRIT[side]+(10 if style(i)=="刀" else 0)
	var p={"side":SIDES[side],"damage":base,"block":block,"crit":crit,"evade":evade,"kill":0,"risk":0,"returns":[],"low":maxi(1,roundi(base*.5)),"high":roundi(base*1.5)}
	for pair in [[block,p.low],[crit,p.high],[100-block-crit-evade,base]]:
		if pair[0]<=0: continue
		if pair[1]>=units[j].hp: p.kill+=pair[0]
		var ret=0 if spell else return_damage(i,j,pair[1])
		if ret>0:
			p.risk+=pair[0]
			p.returns.append(ret)
	return p

func hit(i,j,kind="攻击"):
	outcome=""
	upgraded=false
	var damage=last_damage
	if kind!="反击":
		pay(i,kind)
		var preview=forecast(i,j,kind)
		var roll=rng.randi_range(0,99)
		damage=preview.damage
		if roll<preview.evade:
			damage=0
			outcome="闪避"
		elif roll<preview.evade+preview.block:
			damage=preview.low
			outcome="格挡"
		elif roll<preview.evade+preview.block+preview.crit:
			damage=preview.high
			outcome="暴击"
		last_damage=return_damage(i,j,damage) if kind not in MAGIC else 0
		if damage>0 and units[i].armed and i<4 and tier(i)<3:
			var previous=tier(i)
			xp[i]+=1
			upgraded=tier(i)>previous
			var skill=TEACH[weapon(i)]
			if xp[i]>=2 and skill!=units[i].skill and skill not in units[i].learn:
				units[i].learn.append(skill)
				report+="　掌握"+skill
	units[j].hp=maxi(0,units[j].hp-damage)
	if kind!="反击" and damage>0: reward(i,55 if units[j].hp==0 else 35)
	return damage

func strike(i,j):
	directions[i]=toward(loc(j)-loc(i))
	hit(i,j)
	if last_damage>0: hit(j,i,"反击")

func can_steal(j,mode):
	if actor>=4 or j<4 or units[j].hp<=0 or not ready_for(actor,mode): return false
	if distance(loc(actor),loc(j))!=1 or abs(board.height(loc(actor))-board.height(loc(j)))>1: return false
	var learnable=units[j].skill!="" and units[j].skill not in units[actor].learn
	if mode=="偷师": return learnable
	if mode=="连偷": return learnable and units[j].armed and (units[j].skill=="夺刃" or knows(actor,"夺刃"))
	return mode=="夺刃" and units[j].armed

func steal(j,mode):
	if not can_steal(j,mode): return ""
	var target=units[j]
	var note=""
	pay(actor,mode)
	if mode!="夺刃":
		note="学会「%s」"%target.skill
		units[actor].learn.append(target.skill)
		target.skill=""
	if mode!="偷师":
		note+="夺得「%s」"%WEAPONS[j]
		loot.append(WEAPONS[j])
		bag.append(weapon(j))
		target.armed=false
		target.gear[0]=-1
	reward(actor,35)
	complete_action()
	return note

func plan():
	var best=INF
	var choice=[[], -1]
	var options=paths(actor)
	var costs=chase_costs()
	for c in options:
		for j in range(4):
			if units[j].hp<=0: continue
			var dist=distance(c,loc(j))
			var hit=reach(actor,c,loc(j))
			var cost=options[c].size()*0.1+units[j].hp*0.003
			if hit:
				cost+=-100-dist if actor==6 else -100
				if distance(c,loc(j))==1 and toward(c-loc(j))==(directions[j]+2)%4: cost-=0.5
			else: cost+=costs.get(c,100+dist)
			if actor==5 and turns<14 and not hit: cost+=options[c].size()*2
			if cost<best:
				best=cost
				choice=[options[c],j if hit else -1]
	return choice

# Reverse search avoids stopping at a cliff when the stairs are farther away.
func chase_costs():
	var costs={}
	var queue=[]
	for j in range(4):
		if units[j].hp>0:
			queue.append(loc(j))
			costs[loc(j)]=0
	while not queue.is_empty():
		var c=queue.pop_front()
		for dir in board.DIRS:
			var dest=c+dir
			if costs.has(dest) or not board.linked(c,dest,false): continue
			costs[dest]=costs[c]+1
			queue.append(dest)
	return costs

func snapshot():
	return [units,loot,actor,moved,false,origin,result,turns,directions,xp,potions,spent,rng.state,bag,mastery].duplicate(true)

func restore(data):
	for i in 8:
		for key in data[0][i]: units[i][key]=data[0][i][key]
		if not units[i].armed: units[i].gear[0]=-1
	loot=data[1]
	actor=data[2]
	moved=data[3]
	spent=data[4]
	origin=data[5]
	result=data[6]
	turns=data[7]
	if data.size()>=13:
		directions=data[8]
		xp=data[9]
		potions=data[10]
		spent=spent or data[11]
		rng.state=data[12]
	if data.size()>=15:
		bag=data[13]
		mastery=data[14]
	else:
		for name in loot:
			if name in WEAPONS: bag.append(WEAPONS.find(name))
