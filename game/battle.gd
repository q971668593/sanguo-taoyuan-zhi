extends Node2D

const MatchState=preload("res://skirmish.gd")
const NAVY=Color("101e39")
const GOLD=Color("f3c466")
const PAPER=Color("fff4ce")
const NONE=Vector2i(-100,-100)
var slot="user://ferry-v1.save"
@onready var board=$Landscape/Terrain
var battle
var font=SystemFont.new()
var zoom=1.0
var shift=Vector2.ZERO
var mode="移动"
var menu=""
var promoted=""
const STRIKES=["攻击","重斩","突击","远射","火计","水弹"]
var picking=-1
var reach_cache={}
var hover=NONE
var paths={}
var busy=false
var speed=1
var note=""
var buttons={}
var dragging=false
var path=[]
var progress=0.0
var destination=-1
var detail=-1
var profile=-1
var equipment_icons:Texture2D
const CLOSE_PROFILE=Rect2(1290,714,126,46)
const SLOT_NAMES=["主手","副手","头部","身体","足部","饰品","坐骑","兵书"]
const SLOT_ICONS=[0,10,8,9,11,12,13,14]
var portraits={}
const SUMMARY=Rect2(20,115,292,274)
const INTRO=[
	"随军斥候，能跳上矮坎。用连偷可同时学会夺刃并取走刀客的刀。",
	"手持青龙刀的近战武将。攻击力高，适合正面压制持械守军。",
	"手持蛇矛的前锋。体力充足，适合在桥头阻挡追兵。",
	"队伍的统领。行动较快，能抢先占住台阶，掩护后队过桥。",
	"守在西岸的刀客。擅长夺刃，阿七可以从他身上学到这一招。",
	"守桥的长枪兵。开局会守住桥头，靠近后要留意他的反击。",
	"驻守高台的弓手。从高处射击能多打一格，失去硬弓后只能近战。",
	"统领渡口的守将。体力和攻击都很高，先偷走他的武器更好对付。"
]
var show_help=false
var ask_restart=false
var save_pending=false
var flashes=[]
var flash_left=0.0
var sound=preload("res://sound.gd").new()
var sheets=[]
var facing=[]
var stride=0
var beat=0.0
var elapsed=0.0
var sequence={}
var impact_count=0
var hit_pause=0.0

func _ready():
	equipment_icons=ImageTexture.create_from_image(Image.load_from_file("res://assets/equipment.png"))
	add_child(sound)
	for file in ["party","guards"]:
		sheets.append(ImageTexture.create_from_image(Image.load_from_file("res://assets/"+file+".png")))
	get_window().title="三国·桃园志　渡口借刀　·　水火法术版"
	font.font_names=["Microsoft YaHei","Noto Sans CJK SC","SimHei"]
	font.font_weight=600
	restart()
	if "--bench" in OS.get_cmdline_user_args(): benchmark.call_deferred()
	if "--check" in OS.get_cmdline_user_args(): self_check.call_deferred()

func benchmark():
	var times=[]
	sound.level=0
	for n in 6:
		restart()
		walk(paths[Vector2i(8,7)])
		var last=Time.get_ticks_usec()
		while busy:
			await RenderingServer.frame_post_draw
			var now=Time.get_ticks_usec()
			if n>0: times.append((now-last)/1000.0)
			last=now
	times.sort()
	print("WALK frames ",times.size()," median ms ",times[times.size()/2]," p95 ",times[int(times.size()*.95)]," worst ",times.back())
	get_tree().quit()

func restart():
	facing=[1,1,1,1,-1,-1,-1,-1]
	sequence={}
	flashes.clear()
	battle=MatchState.new(board)
	shift=Vector2.ZERO
	zoom=1
	reset_mode()
	note="阿七可跳上矮坎。靠近刀客，点「技能」选择连偷。"

func reset_mode():
	detail=-1
	menu=""
	for j in 8: facing[j]=1 if battle.directions[j] in [0,3] else -1
	mode="移动"
	if battle.moved: mode="攻击"
	reach_cache.clear()
	if battle.spent: mode="朝向"
	paths=battle.paths(battle.actor)
	var anchor=screen(marker(battle.loc(battle.actor)))
	var safe=anchor.clamp(Vector2(245,218),Vector2(1380,700))
	if safe!=anchor: pan(safe-anchor)
	hover=NONE
	queue_redraw()

func marker(c):
	var p=board.pos(c)
	if c in board.STAIRS: p.y-=18
	return p

func screen(p):
	return (p-Vector2(800,450))*zoom+Vector2(800,450)+shift

func pick(point):
	var local=(point-screen(Vector2.ZERO))/zoom
	for k in range(board.cells.size()-1,-1,-1):
		var c=board.cells[k]
		if c in board.STAIRS and Geometry2D.is_point_in_polygon(local,stair_top(c)): return c
		var v=(local-marker(c)).abs()
		if v.x+v.y*2<=60: return c
	return NONE

func hit_unit(point):
	var ground_unit=battle.at(pick(point))
	if ground_unit>=0:return ground_unit
	for i in range(8):
		if battle.units[i].hp<=0: continue
		var delta=(point-screen(marker(battle.loc(i))))/zoom
		if abs(delta.x)<32 and delta.y<5 and delta.y> -78: return i
	return -1

func _process(dt):
	if profile>=0 or show_help or ask_restart or battle.result!="": return
	elapsed+=dt
	queue_redraw()
	dt=minf(dt*speed,0.085)
	if hit_pause>0:
		hit_pause-=dt
		return
	if flash_left>0:
		flash_left-=dt
		if flash_left<=0: flashes.clear()
	if not sequence.is_empty():
		animate_action(dt)
		return
	if not busy:
		if battle.actor>=4:
			var plan=battle.plan()
			walk(plan[0],plan[1])
		return
	progress+=dt
	var i=battle.actor
	while not path.is_empty():
		var length=step_time()
		if progress<length: return
		if progress>=length:
			var landing=jumping()
			facing[i]=direction(i,path[0])
			battle.place(i,path.pop_front())
			if not path.is_empty() and jumping(): sound.play("jump")
			stride+=1
			progress-=length
			if speed<4 or stride%2==1:
				sound.play("land" if landing else ("wood" if battle.loc(i).y in [4,5] else "step"),1.04 if stride%2 else 0.92)
	if progress>= (0.24 if i>=4 else 0.04):
		if i>=4:
			if destination>=0:
				begin_action(i,destination,"攻击")
				return
			note=battle.NAMES[i]+" 调整站位"
			battle.finish()
		else:
			battle.moved=true
			note="右键撤回移动，或选择行动"
		busy=false
		reset_mode()
		if i==0 and battle.can_steal(4,"偷师"): note="已靠近刀客。点「技能」→「连偷」，再点刀客。"
		if save_pending: save_game()

func direction(i,c):
	return -1 if marker(c).x<marker(battle.loc(i)).x else 1

func jumping():
	var c=battle.loc(battle.actor)
	return c not in board.STAIRS and path[0] not in board.STAIRS and board.height(c)!=board.height(path[0])

func step_time():
	if jumping(): return 0.32
	return 0.21 if path[0] in board.STAIRS else 0.18

func begin_action(i,j,kind):
	if kind!="反击":
		if busy and i<4: return
		if not battle.ready_for(i,kind): return
		promoted=""
		battle.directions[i]=battle.toward(battle.loc(j)-battle.loc(i))
	menu=""
	busy=true
	detail=-1
	beat=0.0
	var a=marker(battle.loc(i))
	var b=marker(battle.loc(j))
	var theft=kind in ["偷师","夺刃","连偷"]
	var ranged=not theft and (kind in battle.MAGIC or kind=="远射" or battle.style(i)=="弓")
	var wind=0.30 if ranged else (0.17 if theft else 0.23)
	var travel=clampf(a.distance_to(b)/840,0.16,0.48) if ranged else 0.095
	if kind in battle.MAGIC:
		wind=.28
		travel=clampf(.23+a.distance_to(b)/1150,.31,.52)
	sequence={"i":i,"j":j,"kind":kind,"a":a,"b":b,"theft":theft,"ranged":ranged,"wind":wind,"impact":wind+travel,"landed":false,"released":false}
	facing[i]=direction(i,battle.loc(j))
	note=battle.NAMES[i]+"　"+kind+"　"+battle.NAMES[j]
	var focus=screen((a+b)/2)
	pan(focus.clamp(Vector2(290,280),Vector2(1330,610))-focus)

func animate_action(dt):
	var s=sequence
	beat+=dt
	if not s.released and beat>=s.wind-0.04:
		s.released=true
		if s.kind in battle.MAGIC: sound.play("flame" if s.kind=="火计" else "bubble")
		else: sound.play("bow" if s.ranged else "swish",1.26 if s.theft else (0.78 if s.i in [1,2,7] else 1.0))
	if not s.landed and beat>=s.impact:
		s.landed=true
		beat=s.impact
		impact_count+=1
		if s.theft:
			note=battle.steal(s.j,s.kind)
			sound.play("learn" if s.kind=="偷师" else "loot")
			flashes=[[battle.loc(s.j),note.split("　")[0]]]
		else:
			var damage=battle.hit(s.i,s.j,s.kind)
			if battle.upgraded: promoted="　%s升至%d阶"%[battle.gear_name(battle.weapon(s.i)),battle.tier(s.i)]
			hit_pause=.055 if s.i in [1,2,7] else .028
			if s.kind in battle.MAGIC: sound.play("burst" if s.kind=="火计" else "splash")
			else: sound.play("heavy" if s.i in [1,2,7] else "hit",0.95 if s.kind=="反击" else 1.0)
			note+="　%s −%d"%[battle.outcome,damage]
			flashes=[[battle.loc(s.j),("反击 " if s.kind=="反击" else "")+battle.outcome+"−%d"%damage]]
			facing[s.j]=-facing[s.i]
			if battle.units[s.j].hp==0:
				note+="　击倒"
				sound.play("fall")
		flash_left=0.73
	if beat<s.impact+(0.55 if battle.units[s.j].hp==0 else 0.39): return
	if s.kind in STRIKES and battle.last_damage>0:
		begin_action(s.j,s.i,"反击")
		return
	if not s.theft:
		battle.complete_action()
		note+=promoted
	if battle.actor==s.i or s.kind=="反击": note+=battle.report
	sequence={}
	busy=false
	reset_mode()
	if battle.result!="": sound.play("win" if battle.result=="胜利" else "lose")
	if save_pending: save_game()

func walk(route,target=-1):
	stride=0
	path=route.duplicate()
	if not path.is_empty() and jumping(): sound.play("jump")
	destination=target
	progress=0
	busy=true
	detail=-1
	queue_redraw()

func save_game():
	if busy:
		save_pending=true
		note="本次行动完成后保存"
		return
	save_pending=false
	var file=FileAccess.open(slot,FileAccess.WRITE)
	if file:
		file.store_var(battle.snapshot())
		file.close()
		note="已保存当前战局　F9 读取"
	else: note="保存失败"
	queue_redraw()

func load_game():
	var file=FileAccess.open(slot,FileAccess.READ)
	if file:
		var data=file.get_var()
		if data is Array and data.size() in [8,13,15]:
			flashes.clear()
			battle=MatchState.new(board)
			battle.restore(data)
			reset_mode()
			note="已读取战局"
		else: note="此存档无法读取"
	else: note="还没有快速存档"
	queue_redraw()

func _unhandled_input(event):
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode==KEY_F11:
			var win=get_window()
			win.mode=Window.MODE_WINDOWED if win.mode==Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
		elif event.keycode==KEY_M: sound.cycle()
		elif event.keycode==KEY_ESCAPE: cancel()
		elif profile>=0 or show_help or ask_restart: return
		elif event.keycode==KEY_F5: save_game()
		elif event.keycode==KEY_F9 and not busy: load_game()
		elif event.keycode==KEY_SPACE and not busy: action("保持朝向" if mode=="朝向" else "待机")
		elif event.keycode==KEY_H: show_help=true
		elif event.keycode==KEY_R and not busy: ask_restart=true
		queue_redraw()
	if event is InputEventMouseMotion:
		if dragging and profile<0: pan(event.relative)
		hover=pick(event.position) if not busy and not over_ui(event.position) else NONE
		queue_redraw()
	if not event is InputEventMouseButton: return
	if event.button_index==MOUSE_BUTTON_MIDDLE: dragging=event.pressed
	if not event.pressed: return
	if event.button_index==MOUSE_BUTTON_RIGHT:
		if profile<0 and not show_help and not ask_restart and battle.result=="":
			var target=portrait_at(event.position)
			if target<0 and detail>=0 and SUMMARY.has_point(event.position): target=detail
			if target<0 and not over_ui(event.position): target=hit_unit(event.position)
			if target>=0:
				open_profile(target)
				return
		cancel()
		return
	if event.button_index==MOUSE_BUTTON_LEFT:
		if profile>=0:
			if CLOSE_PROFILE.has_point(event.position): picking=-1; pinned_skill=""; cancel()
			else: profile_click(event.position)
			return
		if not show_help and not ask_restart and battle.result=="":
			var target=portrait_at(event.position)
			if target>=0:
				open_profile(target)
				return
		for rect in buttons:
			if rect.has_point(event.position):
				action(buttons[rect])
				return
	if profile>=0 or show_help or ask_restart or battle.result!="" or over_ui(event.position): return
	if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		var old=zoom
		zoom=clampf(zoom+(0.1 if event.button_index==MOUSE_BUTTON_WHEEL_UP else -0.1),0.75,1.65)
		pan((event.position-shift-Vector2(800,450))*(1-zoom/old))
	elif event.button_index==MOUSE_BUTTON_LEFT and not busy and battle.actor<4:
		select(event.position)

func portrait_at(point):
	for r in portraits:
		if r.has_point(point): return portraits[r]
	return -1

func over_ui(point):
	if profile>=0 or Rect2(20,18,230,77).has_point(point) or Rect2(417,10,666,84).has_point(point): return true
	if Rect2(20,768,987,111).has_point(point) or Rect2(1120,768,450,48).has_point(point): return true
	for rect in buttons:
		if rect.has_point(point): return true
	return detail>=0 and SUMMARY.has_point(point)

func open_profile(j):
	profile=j
	pinned_skill=""
	picking=-1
	dragging=false
	hover=NONE
	sound.play("tap")
	queue_redraw()

func pan(delta):
	shift=(shift+delta).clamp(Vector2(-540,-360)*zoom,Vector2(540,360)*zoom)
	queue_redraw()

func cancel():
	sound.play("back")
	if profile>=0:
		if picking>=0: picking=-1
		elif pinned_skill!="": pinned_skill=""
		else: profile=-1
	elif ask_restart or show_help:
		ask_restart=false
		show_help=false
	elif detail>=0: detail=-1
	elif not busy and battle.actor<4 and battle.result=="":
		if battle.spent: return
		if menu!="" or mode=="朝向" or mode in ["偷师","夺刃","连偷","重斩","突击","远射","火计","水弹"]:
			reset_mode()
			return
		if battle.moved:
			battle.place(battle.actor,battle.origin)
			battle.moved=false
			note="已撤回移动"
		reset_mode()
	queue_redraw()

func skills(i=-1):
	if i<0: i=battle.actor
	var choices=[]
	for key in battle.TIPS:
		if battle.knows(i,key): choices.append(key)
	return choices

func end_facing(dir):
	battle.directions[battle.actor]=dir
	battle.finish()
	note="已结束行动"
	reset_mode()

func action(key):
	if key=="查看详情" and detail>=0:
		open_profile(detail)
		return
	if key=="音效":
		sound.cycle()
		queue_redraw()
		return
	sound.play("tap")
	if key=="关闭": cancel()
	elif key=="重新开战":
		ask_restart=false
		restart()
	elif show_help or ask_restart: return
	elif key=="玩法": show_help=true
	elif key=="倍速": speed=1 if speed==4 else speed*2
	elif key=="归位":
		shift=Vector2.ZERO
		zoom=1
	elif key=="读档" and not busy: load_game()
	elif key=="保存": save_game()
	elif not busy:
		if key=="重来": ask_restart=true
		elif battle.actor<4 and battle.result=="":
			if mode=="朝向":
				if key in battle.HEADINGS: end_facing(battle.HEADINGS.find(key))
				elif key=="保持朝向" or key=="待机": end_facing(battle.directions[battle.actor])
				return
			if battle.spent: return
			if key in battle.TIPS and not battle.ready_for(battle.actor,key):
				note="法力不足" if key in battle.MAGIC else "技力不足，普攻或等到下回合恢复。"
				queue_redraw()
				return
			if key=="待机":
				mode="朝向"
				menu=""
				detail=-1
			elif key in ["技能","道具"]:
				menu="" if menu==key else key
				detail=-1
			elif key in ["金疮药","鼓舞"]:
				var i=battle.actor
				if key=="金疮药":
					var gain=battle.heal()
					if gain==0:
						note="体力已满或药品用完，不消耗行动。"
						return
					note="使用金疮药，恢复 %d 点体力。"%gain
				else:
					var gain=battle.inspire()
					if gain==0:
						note="两格内没有受伤队友，不消耗行动。"
						return
					note="鼓舞共恢复 %d 点体力。"%gain+battle.report
				sound.play("learn")
				reset_mode()
			elif key=="撤回":
				detail=-1
				cancel()
			else:
				if key not in ["移动","攻击"] and key not in skills(): return
				menu=""
				mode=key
				if key in battle.TIPS:
					var cost="法力 %d"%battle.MAGIC[key] if key in battle.MAGIC else "技力 %d"%battle.COST.get(key,0)
					note="%s　%s　选择目标，右键取消"%[key,cost]
				elif key=="攻击": note="普攻恢复 2 点技力，悬停查看伤害与反击风险。"
				else: note="点击蓝格移动，右键人物查看资料。"
				detail=-1
	queue_redraw()

func select(point):
	var i=battle.actor
	if mode=="朝向":
		var v=(point-screen(marker(battle.loc(i))))/zoom
		if v.length()>18:
			var idx=0
			for k in 4:
				if v.dot(heading(k))>v.dot(heading(idx)): idx=k
			end_facing(idx)
		return
	if battle.spent: return
	if menu!="":
		menu=""
		return
	var j=hit_unit(point)
	var c=pick(point)
	if j>=0 and j<4:
		detail=j if j!=detail else -1
	elif j>=4:
		if mode in STRIKES and battle.reach(i,battle.loc(i),battle.loc(j),mode):
			begin_action(i,j,mode)
		elif battle.can_steal(j,mode):
			begin_action(i,j,mode)
		else:
			detail=j if j!=detail else -1
			note="右键人物查看详情" if mode=="移动" else "目标不在范围内或不满足条件"
	elif mode=="移动" and not battle.moved and paths.has(c) and not paths[c].is_empty():
		walk(paths[c])
	else:
		detail=-1
		note={"移动":"请点击蓝色格子","攻击":"请点击绿色范围内的敌人"}.get(mode,"请选择橙色标记的敌人")
	queue_redraw()

func panel(r,fill=NAVY,edge=GOLD):
	draw_rect(r.grow(3),Color("081424ce"))
	draw_rect(r,fill)
	draw_rect(r,edge,false,2)

func label(t,x,y,size=20,color=PAPER):
	draw_string(font,Vector2(x,y),str(t),HORIZONTAL_ALIGNMENT_LEFT,-1,size,color)

func button(key,x,y,w,on=false,caption=""):
	var r=Rect2(x,y,w,46)
	buttons[r]=key
	var hot=r.has_point(get_local_mouse_position())
	panel(r,Color("784524") if on else (Color("2a4562") if hot else NAVY),GOLD if on or hot else Color("bc995e"))
	var s=caption if caption!="" else key
	draw_string(font,Vector2(x,y+30),s,HORIZONTAL_ALIGNMENT_CENTER,w,20,GOLD if on else PAPER)

func _draw():
	if not battle: return
	buttons.clear()
	var offset=screen(Vector2.ZERO)
	$Backdrop.position=Vector2(800,450)+shift
	$Backdrop.scale=Vector2.ONE*zoom
	draw_set_transform(offset,0,Vector2.ONE*zoom)
	var i=battle.actor
	if not busy and battle.result=="" and i<4:
		if mode=="移动" and not battle.moved:
			for c in paths:
				if c!=battle.loc(i):
					board_overlay(c,Color("157cf590"),Color("88edff"))
		elif mode in STRIKES:
			if not reach_cache.has(mode): reach_cache[mode]=battle.attack_cells(i,mode)
			for c in reach_cache[mode]:
				var target=battle.at(c)>=4
				board_overlay(c,Color("00bb63d4") if target else Color("009d53a8"),Color("c0ff96") if target else Color("7dffbb"))
				if target: outline(marker(c),Color("e3ff9c"),3)
		else:
			for j in range(4,8):
				if battle.can_steal(j,mode):
					board_overlay(battle.loc(j),Color("eb672d99"),GOLD)
	if hover!=NONE and board.passable(hover): board_overlay(hover,Color("ffffff33"),PAPER)
	var actors=[]
	for j in 8:
		if battle.units[j].hp<=0 and (sequence.is_empty() or j!=sequence.j): continue
		var c=battle.loc(j)
		var p=marker(c)
		if j==i and sequence.is_empty():
			if busy and not path.is_empty():
				p=p.lerp(marker(path[0]),minf(1,progress/step_time()))
			if not busy:
				draw_colored_polygon(board.shape(p),Color("ffd76063"))
				outline(p,GOLD,4)
			var top=p-Vector2(0,108+sin(elapsed*5)*3)
			draw_colored_polygon([top+Vector2(-14,0),top+Vector2(14,0),top+Vector2(0,12)],Color("66300e"))
			draw_colored_polygon([top+Vector2(-10,0),top+Vector2(10,0),top+Vector2(0,9)],GOLD)
		actors.append([j,p])
	actors.sort_custom(func(a,b):return a[1].y<b[1].y)
	for actor in actors:
		var j=actor[0]
		var p=actor[1]
		draw_set_transform(offset+p*zoom,0,Vector2(zoom,zoom*0.31))
		draw_circle(Vector2.ZERO,28,Color("17101760"))
		draw_set_transform(offset,0,Vector2.ONE*zoom)
		draw_rect(Rect2(p+Vector2(-24,5),Vector2(48,6)),Color("221e24"))
		draw_rect(Rect2(p+Vector2(-23,6),Vector2(46.0*battle.units[j].hp/battle.life(j),4)),Color("5feaca") if j<4 else Color("ff6745"))
		draw_actor(j,p,offset)
		if not busy and battle.result=="":
			var d=heading(battle.directions[j])
			var foot=p+d*40
			draw_colored_polygon([foot+d*11,foot+d.orthogonal()*7,foot-d.orthogonal()*7],Color("fff0a3") if j<4 else Color("ff7048"))
	if mode=="朝向" and not busy and battle.result=="":
		var center=marker(battle.loc(i))
		for k in 4:
			var pos=center+heading(k)*96
			draw_colored_polygon(board.shape(pos,.55),NAVY)
			label(battle.HEADINGS[k],pos.x-17,pos.y+6,17,GOLD)
	if not sequence.is_empty(): draw_effect(sequence)
	for flash in flashes:
		var at=marker(flash[0])-Vector2(26,148-flash_left*65)
		if not sequence.is_empty() and sequence.b.y>sequence.a.y:
			at.x+=signf(sequence.b.x-sequence.a.x)*56
			at.y+=18
		label(flash[1],at.x+2,at.y+2,23,Color.BLACK)
		label(flash[1],at.x,at.y,23,Color("ffeb74"))
	draw_set_transform(Vector2.ZERO)
	hud()

func heading(idx):
	return [Vector2(1,.5),Vector2(-1,.5),Vector2(-1,-.5),Vector2(1,-.5)][idx]

func previewing():
	return not busy and mode=="移动" and not battle.moved and paths.has(hover) and not paths[hover].is_empty() and hit_unit(get_local_mouse_position())<0

func draw_actor(j,p,offset):
	var pose=-1
	var dir=facing[j]
	var tint=Color.WHITE
	var s=sequence
	var lift=0.0
	if j==battle.actor and not path.is_empty():
		var f=minf(progress/step_time(),1.0)
		dir=direction(j,path[0])
		pose=(0 if stride%2==0 else 2) if f<0.60 else 1
		lift=sin(f*PI)*(28 if jumping() else 4)
		if jumping(): pose=1
		if f<0.65:
			for k in 3:
				var dust=p-Vector2(dir*(16+f*25+k*4),f*(k+1)*6)
				draw_rect(Rect2(dust,Vector2(6,4)),Color(1,.92,.69,.5-f*.6))
	elif not s.is_empty() and j==s.i:
		var aim=(s.b-s.a).normalized()
		var since=beat-s.impact
		var pull=clampf(beat/s.wind,0,1)
		var thrust=clampf((beat-s.wind)/(s.impact-s.wind),0,1)
		var back=smoothstep(0.09,0.34,since)
		pose=3 if beat<s.wind else 4
		if since>0.26: pose=-1
		if s.ranged:
			p-=aim*6*pull*(1-back)
		else:
			var extension=30.0 if s.theft else 22.0
			p+=aim*lerpf(-7*pull,extension,thrust)*(1-back)
		if s.theft and beat<s.wind: pose=1
	elif not s.is_empty() and j==s.j and s.landed and not s.theft:
		var t=beat-s.impact
		var dead=battle.units[j].hp<=0
		if t<0.24 or dead: pose=5
		if t<0.085: tint=Color(2.6,1.6,1.25)
		var push=(s.b-s.a).normalized()*16*(1-smoothstep(.07,.29,t))
		p+=push
		if dead:
			tint.a=1-smoothstep(.15,.51,t)
			p.y+=20*(1-tint.a)
	else:
		lift=round(sin(elapsed*3+j)*1.35)
	p.y-=lift
	if pose==-1:
		draw_set_transform(offset+p*zoom,0,Vector2(dir if j<4 else -dir,1)*zoom)
		board.sprite(j,Vector2.ZERO,106,self)
	else:
		# Wide spear tips cross the regular cell boundary. Keep the feet anchored.
		var bounds=[0,263,511,765,1021,1300,1536]
		if j==2: bounds[5]=1305
		if j==6 and pose==4: bounds[5]=1206
		var col=bounds[pose]
		var row=j%4
		var base=[237,486,738,996][row]
		var anchor=128+pose*256
		if pose==4: anchor-=42
		if pose==1: anchor+=9
		var top=row*256
		var region=Rect2(col,top,bounds[pose+1]-col,256)
		var ratio=0.43
		draw_set_transform(offset+p*zoom,0,Vector2(dir,1)*zoom*ratio)
		draw_texture_rect_region(sheets[j/4],Rect2(col-anchor,top-base,region.size.x,256),region,tint)
	draw_set_transform(offset,0,Vector2.ONE*zoom)

func spell_path(a,b,f,fire):
	return a.lerp(b,f)-Vector2(0,(32 if fire else 54)*4*f*(1-f))

func draw_spell(s,start,end,f,t):
	var fire=s.kind=="火计"
	var hue=Color("ff5a19") if fire else Color("158aff")
	var bright=Color("ffce37") if fire else Color("73faff")
	var core=Color("fffbc2") if fire else Color("efffff")
	var hand=start+Vector2(18 if end.x>start.x else -18,-28)
	if t<0:
		var charge=smoothstep(0,s.wind,beat)
		var p=spell_path(hand,end,f,fire)
		var r=(18+sin(beat*30)*1.4)*charge
		if r<.1: return
		if beat<s.wind:
			for n in 8:
				var v=Vector2.from_angle(n*TAU/8+beat*6)
				var a=p+v*(43-25*charge)
				draw_line(a,a+v*6,bright,3)
		else:
			for k in range(14,0,-1):
				var q=spell_path(hand,end,maxf(0,f-k*.025),fire)
				var wave=sin(k*1.3+beat*23)*k*.48
				q.y+=wave-k*.85 if fire else wave
				draw_circle(q,16-k,Color(hue,.68))
				draw_circle(q,10-k*.65,bright)
				if k%2==0: draw_circle(q+Vector2(0,wave*2.5),3,core)
		draw_circle(p,r*1.55,Color(hue,.22))
		draw_circle(p,r,hue)
		if fire:
			for n in 5:
				var v=Vector2(n-2,-2).normalized()
				var tip=p+v*r*(1.55+.4*sin(n*4+beat*32))
				draw_colored_polygon([tip,p+v.orthogonal()*r*.5,p-v.orthogonal()*r*.5],hue)
			draw_circle(p,r*.77,bright)
			draw_circle(p+Vector2(0,3)*charge,r*.51,core)
		else:
			draw_circle(p,r*.84,Color("25c6f5"))
			draw_arc(p,r*.96,0,TAU,20,bright,2)
			draw_arc(p,r*.68,beat*10,beat*10+PI,12,bright,3)
			draw_circle(p+Vector2(-6,-6)*charge,r*.27,core)
			draw_circle(p+Vector2(6,6)*charge,r*.13,core)
		return
	var u=clampf(t/.38,0,1)
	if u>=1: return
	var fade=1-u
	if u<.4:
		draw_circle(end,44*(1-u/.4),Color(core,.78))
	if fire:
		for k in 9:
			var v=Vector2.from_angle(k*TAU/9)
			var pos=end+v*(8+u*(43+13*(k%3)))-Vector2(0,u*u*52)
			draw_circle(pos,21*fade,Color(hue,fade))
			draw_circle(pos,13*fade,bright)
			draw_circle(pos+v*11,5*fade,core)
	else:
		var base=end+Vector2(0,36)
		for n in 2:
			var points=PackedVector2Array()
			for k in 33:
				var v=Vector2.from_angle(k*TAU/32)
				points.append(base+Vector2(v.x,v.y*.34)*(12+u*64+n*11))
			draw_polyline(points,Color(bright,fade),3)
		for k in 12:
			var v=Vector2((1 if k%2 else -1)*(25+10*(k%6)), -66-25*(k%4))
			var drop=end+v*u+Vector2(0,180*u*u)
			var d=(v+Vector2(0,360*u)).normalized()
			draw_line(drop-d*17*fade,drop,Color(hue,fade),7)
			draw_circle(drop,6*fade,bright)
			draw_circle(drop-Vector2(1,1),3*fade,core)

func draw_effect(s):
	var start=s.a+Vector2(0,-42)
	var end=s.b+Vector2(0,-42)
	var aim=(end-start).normalized()
	var side=aim.orthogonal()
	var t=beat-s.impact
	var f=clampf((beat-s.wind)/(s.impact-s.wind),0,1)
	if s.kind in battle.MAGIC:
		draw_spell(s,start,end,f,t)
		return
	if s.ranged and beat>=s.wind and t<0:
		var tip=start.lerp(end,f)-Vector2(0,48*sin(f*PI))
		var direction_now=(end-start-Vector2(0,48*PI*cos(f*PI))).normalized()
		draw_line(tip-direction_now*85,tip,Color("ffda6855"),7)
		draw_line(tip-direction_now*49,tip,Color("492919"),6)
		draw_line(tip-direction_now*48,tip,Color("ffe49a"),3)
		draw_line(tip-direction_now*55,tip-direction_now*40,Color("f95226"),6)
		draw_colored_polygon([tip+direction_now*7,tip-direction_now*8+direction_now.orthogonal()*5,tip-direction_now*8-direction_now.orthogonal()*5],Color.WHITE)
	elif not s.ranged and beat>=s.wind-0.035 and t<0.10:
		var hue=Color("6febff") if s.theft else Color("ffce53")
		if s.i in [1,3,4,7]:
			var center=start.lerp(end,0.18)
			var angle=aim.angle()
			var length=start.distance_to(end)*0.86
			for k in range(12):
				var a=angle-1.45+f*1.9-k*0.105
				draw_arc(center,length,a,a+0.13,4,hue,13-k)
				draw_arc(center,length+3,a,a+0.13,4,Color.WHITE,6.5-k*.5)
		else:
			var tip=start.lerp(end,f)+aim*10
			draw_colored_polygon([tip+aim*16,start+side*5,start-side*5],hue)
			draw_line(start,tip,Color.WHITE,3)
	if t<0: return
	if s.theft:
		var g=smoothstep(0,.32,t)
		var orb=end.lerp(start,g)-Vector2(0,38*sin(g*PI))
		for k in range(5):
			var v=orb+Vector2.from_angle(t*11+k*TAU/5)*19
			draw_line(v-Vector2(0,6),v+Vector2(0,6),PAPER,2)
			draw_line(v-Vector2(5,0),v+Vector2(5,0),GOLD,3)
		draw_circle(orb,10,GOLD)
		draw_circle(orb,6,PAPER)
	elif t<0.245:
		var life=1-t/.26
		if t<.07: draw_circle(end,18,Color("fffaca"))
		for k in 12:
			var ray=Vector2.from_angle(k*TAU/12+.17)
			var reach=(59 if k%2==0 else 34)*(1-life*.7)
			var a=end+ray*reach
			draw_colored_polygon([a+ray*32*life,a+ray.orthogonal()*4*life,a-ray.orthogonal()*4*life],Color(1,.81,.32,life))
			draw_line(a,a+ray*22*life,Color(1,1,.93,life),2)

func board_overlay(c,color,edge):
	if c in board.STAIRS:
		var stairs=stair_top(c)
		draw_colored_polygon(stairs,color)
		stairs.append(stairs[0])
		draw_polyline(stairs,edge,2)
		return
	var p=marker(c)
	draw_colored_polygon(board.shape(p),color)
	outline(p,edge,2)

func stair_top(c):
	var face=board.ground(c)-board.ground(c+board.uphill(c))
	var side=Vector2(-face.x,face.y)
	var a=board.pos(c)-(face+side)*0.5
	var b=a+face
	a.y-=38
	return PackedVector2Array([a,a+side,b+side,b])

func outline(p,color,width):
	var line=board.shape(p)
	line.append(line[0])
	draw_polyline(line,color,width)

func turn_strip():
	portraits.clear()
	var order_list=battle.order()
	var active=battle.actor
	var team=Color("184165") if active<4 else Color("762e35")
	panel(Rect2(417,14,666,76),NAVY,Color("ad905b"))
	var first=Rect2(419,10,188,84)
	panel(first,team,GOLD)
	draw_rect(first.grow(-4),Color("ffd374"),false,1)
	board.sprite(active,Vector2(461,89),78,self)
	label("当前行动",502,43,19,GOLD)
	label(battle.NAMES[active],501,76,26)
	portraits[first]=active
	draw_colored_polygon([Vector2(612,42),Vector2(624,52),Vector2(612,62)],GOLD)
	for n in range(1,8):
		var j=order_list[n]
		var x=632+64*(n-1)
		var r=Rect2(x,24,55,55)
		portraits[r]=j
		panel(r,Color("184165") if j<4 else Color("622933"),GOLD if r.has_point(get_local_mouse_position()) else Color("ae9968"))
		board.sprite(j,Vector2(x+27,77),55,self)

# 每格为一个像素，四档明暗共用底色。
const GLYPHS={
	"水弹":[".....4......",".....43.....","....3432....","....3432....","...343332...","..34333332..",".3433333322.",".3433333322.",".3333333222.","..33333222..","...322222...","....222....."],
	"火计":["......2.....",".....22.....",".....322....","..2.2332....","..222332.2..",".223333222..",".2333433322.","22334443332.","23344444332.",".234444432..","..2334432...","...12221...."],
	"重斩":[".........44.","........434.",".......4332.","......43332.",".....43332..","..3.43332...","..234332....","...2332..3..","..32123.3...",".32..233....","32....33....","2..........."],
	"突击":["...........4",".......44443","........4333","..222..43332","......43332.",".....233.2..","....3222.2..","...32.2.....","..32...222..",".32.........","32...22.....","2..........."],
	"远射":["..2.....4444","...332....34","...3.32..3.4","....3.323..4","....3..32...",".....33.32..","....3.3..2..","..23...3.2..",".233....32..","333......32.","23........2.","............"],
	"鼓舞":["....3333....","....3442....","....3442....","....3442....","333334423333","344444444443","344444444443","222234422222","....3442....","....3442....","....3442....","....2222...."],
	"偷师":["..........3.",".........343","..333.....3.",".344432.....",".4323333332.",".4324444443.",".4323333323.",".4324444443.",".4323333323.",".4324444443.","..233333332.","............"],
	"夺刃":[".........44.","........434.",".......432..","....3.432...","....2332....","..3..232....",".343.3223...","..3.322.....","...3233.....","..33332.....",".22222......","............"],
	"连偷":["...3.....3..","...43....43.","...443...443","222444222444","344444344444","222443222443","...43....43.","...3.....3..","..4.....4...",".343...343..","..3.....3...","............"]
}
const ICE=Color("89d6ff")
const JADE=Color("7ee3b4")
const FAINT=Color("b1c7de")
const CORAL=Color("ffab80")
var pinned_skill=""

func skill_color(key):
	if key=="水弹": return Color("50eaff")
	if key=="火计": return Color("ff8138")
	if key=="鼓舞": return JADE
	if key in ["偷师","连偷","夺刃"]: return GOLD
	return ICE

func glyph(key,x,y,unit):
	var ink=skill_color(key)
	var colors=[Color.TRANSPARENT,ink.darkened(.64),ink.darkened(.35),ink,Color("fff9dc")]
	var square=Rect2(x-4,y-4,unit*12+8,unit*12+8)
	draw_rect(square,Color("09182c"))
	draw_rect(square,ink.darkened(.38),false,1)
	var art=GLYPHS[key]
	for row in 12:
		for col in 12:
			var pixel=art[row][col]
			if pixel!=".": draw_rect(Rect2(x+col*unit,y+row*unit,unit,unit),colors[int(pixel)])

func skill_source(i,key):
	if i>=4: return "可偷师"
	if key==battle.units[i].skill or key in ["连偷","水弹"]: return "天赋"
	if key in battle.units[i].learn: return "习得"
	return "武器"

func skill_data(i,key):
	var w=battle.style(i)
	var reach={"拳":"1 格","剑":"1 格","刀":"1 格","枪":"直线 1～2 格","弓":"2～4 格"}[w]
	var effect="伤害 +%d"%battle.BOOST.get(key,0)
	var tag="武技"
	var target="敌方单体"
	var ink=CORAL
	var rule="物攻 − 敌方防御"
	if w=="剑": rule+="（忽略 4 防御）"
	if w=="弓" and key!="远射": rule+="（居高多 1 格）"
	match key:
		"远射":
			reach="2～5 格"
			effect="普通伤害"
		"火计","水弹":
			reach="1～3 格"
			effect="法攻 %d"%battle.spell_power(i,key)
			rule="法攻 × 80% − 敌方法防" if key=="水弹" else "法攻 − 敌方法防"
			tag="法术"
		"鼓舞":
			reach="周围 2 格"
			target="友方全体"
			effect="回复 %d"%battle.healing(i)
			rule="回复量 = 10 + 智慧的一半（取整）"
			ink=JADE
			tag="辅助"
		"偷师","夺刃","连偷":
			reach="相邻 1 格"
			effect={"偷师":"学会招式","夺刃":"夺取武器","连偷":"招式＋武器"}[key]
			tag="窃取"
			rule="高低差最多 1 层，不造成伤害"
			ink=GOLD
	if key in battle.BOOST: rule+=" + %d"%battle.BOOST[key]
	var mana=key in battle.MAGIC
	var cost=battle.MAGIC.get(key,0) if mana else battle.COST.get(key,0)
	var available=battle.units[i].mp if mana else battle.units[i].tp
	var price=("法力 " if mana else "技力 ")+str(cost) if cost else "无"
	var tint=ICE if mana else (JADE if cost else FAINT)
	return {"effect":effect,"tag":tag,"target":target,"reach":reach,"rule":rule,"ink":ink,"price":price,"tint":tint if cost<=available else Color("ff857a"),"short":cost>available}

func skill_card(i,key,x,y):
	var d=skill_data(i,key)
	panel(Rect2(x,y,416,326),Color("101f39"),skill_color(key))
	glyph(key,x+22,y+22,4)
	label(key,x+91,y+46,26,PAPER)
	label(d.tag+"  ·  "+skill_source(i,key),x+92,y+72,17,skill_color(key))
	label("消耗",x+302,y+34,16,FAINT)
	label(d.price,x+301,y+64,21,d.tint)
	draw_line(Vector2(x+18,y+90),Vector2(x+398,y+90),Color("415675"),1)
	for k in 3:
		var left=x+20+k*130
		label(["效果","范围","目标"][k],left,y+120,16,FAINT)
		label([d.effect,d.reach,d.target][k],left,y+150,18,d.ink if k==0 else PAPER)
	draw_rect(Rect2(x+17,y+167,382,37),Color("1e3552"))
	label(d.rule,x+28,y+192,17,ICE)
	draw_multiline_string(font,Vector2(x+20,y+236),battle.TIPS[key],HORIZONTAL_ALIGNMENT_LEFT,376,18,2,PAPER)
	var tail="占用一次行动"
	if d.short: tail+="　·　当前不足"
	elif skill_source(i,key)=="武器": tail+="　·　命中学习 %d / 2"%battle.xp[i]
	label(tail,x+20,y+303,17,CORAL if d.short else FAINT)

func profile_keys(i):
	return skills(i)

func skill_tile(k,count):
	var h=27 if count>8 else (35 if count>6 else (46 if count>4 else 62))
	return Rect2(1074+(k%2)*175,392+(k/2)*(h+4),167,h)

func profile_skills(i):
	var list=profile_keys(i)
	if list.is_empty(): return
	section(1074,368,342,"技能与法术")
	label("点击查看详情",1310,367,16,FAINT)
	var selected=pinned_skill if pinned_skill in list else ""
	for k in list.size():
		var key=list[k]
		var r=skill_tile(k,list.size())
		var hot=r.has_point(get_local_mouse_position())
		if hot: selected=key
		draw_rect(r,Color("305073") if hot or pinned_skill==key else Color("1a3350"))
		if hot or pinned_skill==key: draw_rect(r,skill_color(key),false,1)
		var x=r.position.x
		var y=r.get_center().y
		if list.size()>8: glyph(key,x+16,y-6,1)
		else: glyph(key,x+10,y-12,2)
		label(key,x+46,y+7,19)
		label(skill_source(i,key),x+100,y+6,16,skill_color(key))
	if selected!="" and picking<0:
		draw_rect(Rect2(572,140,456,537),NAVY)
		section(600,183,404,"招式详情")
		skill_card(i,selected,592,225)
		label("再次点击招式或右键返回装备",602,604,18,FAINT)

func skill_menu(i):
	var list=skills()
	var top=746-54*list.size()
	var left=1054
	var hot_key=""
	panel(Rect2(left,top-83,516,90+54*list.size()))
	label("技能与法术",left+18,top-50,22,GOLD)
	label("每回合限用一次",left+371,top-51,16,FAINT)
	for h in [["招式",18],["效果",154],["范围",274],["消耗",414]]:
		label(h[0],left+h[1],top-15,17,FAINT)
	for k in list.size():
		var key=list[k]
		var d=skill_data(i,key)
		var y=top+k*54
		var r=Rect2(left+10,y,496,50)
		buttons[r]=key
		var hot=r.has_point(get_local_mouse_position())
		if hot: hot_key=key
		draw_rect(r,Color("304e6d") if hot else Color("1a314e"))
		if hot: draw_rect(r,GOLD,false,2)
		glyph(key,left+23,y+13,2)
		label(key,left+69,y+32,21,FAINT if d.short else PAPER)
		label(d.effect,left+154,y+32,18,d.ink)
		label(d.reach,left+274,y+32,18,PAPER)
		draw_rect(Rect2(left+402,y+8,93,34),Color("0e2039"))
		label(d.price,left+415,y+32,18,d.tint)
	if hot_key!="": skill_card(i,hot_key,left-430,426)

func hud():
	var i=battle.actor
	panel(Rect2(20,18,230,77))
	label("渡口借刀",39,53,28,GOLD)
	label("击败渡口守军",39,81,17)
	var x=0
	turn_strip()
	button("音效",1132,20,118,false,["静音","音效 · 低","音效 · 高"][sound.level])
	button("倍速",1260,20,70,false,str(speed)+" ×")
	button("归位",1340,20,72)
	button("玩法",1422,20,72)
	button("重来",1504,20,76)
	if battle.result!="":
		panel(Rect2(495,287,610,305))
		label("渡口之战　"+battle.result,550,356,36,GOLD)
		label("战利品　"+items(battle.loot),550,420)
		label("阿七掌握　"+items(battle.units[0].learn),550,463,17)
		button("重新开战",550,508,170)
		button("读档",737,508,114)
	else:
		panel(Rect2(20,768,298,111))
		board.sprite(i,Vector2(80,874),108,self)
		label(battle.NAMES[i],144,808,26,GOLD)
		label("体力  %d / %d"%[battle.units[i].hp,battle.life(i)],144,840)
		label("技力 %d/10   法力 %d/%d"%[battle.units[i].tp,battle.units[i].mp,battle.stat(i,5)],132,867,15)
		panel(Rect2(335,768,672,111))
		label(note,355,804,16 if note.length()>30 else 20)
		label("右键当前武将可整备　　战利品  "+items(battle.loot),355,837,17,GOLD)
		label("F5 保存   F9 读取   右键取消   滚轮缩放   中键拖动   F11 全屏   M 音效",355,865,16,Color("b3d8e9"))
		if i<4 and not busy:
			var options=["撤回" if battle.moved else "移动","攻击","技能","道具","待机"]
			if mode=="朝向": options=["左上","右上","左下","右下","保持朝向"]
			x=1580-112*options.size()
			for key in options:
				button(key,x,831,102,mode==key or menu==key or (key=="技能" and mode in skills()))
				x+=112
			var hints={"移动":"蓝色 · 移动范围　右键人物查看详情","攻击":"绿色 · 攻击范围　点击范围内的敌人","偷师":"橙色 · 点击相邻敌人，学会对方招式","夺刃":"橙色 · 点击相邻敌人，夺走武器","朝向":"选择待机方向，空格保持朝向","重斩":"重斩 · 额外造成 10 点伤害","突击":"突击 · 额外造成 6 点伤害","远射":"射程 2～5 格","火计":"三格内发射火球，无反击","水弹":"三格内发射水球，无反击","连偷":"贴身偷师并夺刃，需掌握或偷到夺刃"}
			if previewing(): hints["移动"]="途经 %d 格　终点高度 %d　点击移动"%[paths[hover].size(),board.height(hover)]
			panel(Rect2(1120,768,450,48))
			label(hints.get(mode,"") if menu=="" else ("悬停看详情，点击使用，右键收起" if menu=="技能" else "选一项使用，右键收起"),1139,800)
			if menu=="技能": skill_menu(i)
			elif menu=="道具":
				panel(Rect2(1192,640,378,118))
				label("道具 · 消耗本次行动",1210,674,19,GOLD)
				button("金疮药",1204,692,354,false,"金疮药　自身回复 45　余 %d"%battle.potions)
		else:
			panel(Rect2(1240,825,320,50))
			label("行动中　"+battle.NAMES[i],1260,858)
		var mouse=get_local_mouse_position()
		var j=portrait_at(mouse)
		if j<0 and not busy and not over_ui(mouse): j=hit_unit(mouse)
		if j<0: j=detail
		if j>=0 and battle.units[j].hp>0:
			var u=battle.units[j]
			panel(SUMMARY)
			label("%s    %d/%d"%[battle.NAMES[j],u.hp,battle.life(j)],38,151,23,GOLD)
			item_icon(icon_id(battle.weapon(j)),Rect2(36,160,36,36),u.armed)
			label(battle.gear_name(battle.weapon(j)) if u.armed else "徒手",83,187)
			var targeting=not busy and i<4 and j>=4 and mode in STRIKES and battle.reach(i,battle.loc(i),battle.loc(j),mode)
			if targeting:
				var stats=battle.forecast(i,j,mode)
				label("%s　常规 %d　击倒 %d%%"%[stats.side,stats.damage,stats.kill],38,219,17,GOLD)
				label("暴击 %d%%　格挡 %d%%　闪避 %d%%"%[stats.crit,stats.block,stats.evade],38,252,15)
				var risk="无反击风险"
				if stats.risk>0:
					var span=str(stats.returns.min())
					if stats.returns.min()!=stats.returns.max(): span+="～"+str(stats.returns.max())
					risk="%s %d%%　受伤 %s"%[u.reaction,stats.risk,span]
				label(risk,38,286,18,Color("ffb187") if stats.risk>0 else GOLD)
				label("格挡后 %d　暴击时 %d"%[stats.low,stats.high] if mode not in battle.MAGIC else "法术命中，不触发物理反应",38,315,16)
			else:
				if u.skill!="": label("招式　"+u.skill,38,220)
				else: label("朝向　"+battle.HEADINGS[battle.directions[j]],38,220)
				label("攻击 %d　防御 %d　高度 %d"%[battle.power(j),battle.defense(j),board.height(battle.loc(j))],38,255,17)
				label("反应　"+u.reaction,38,286,17,GOLD)
				label("移动 %d 格　跳跃 %d 层"%[battle.move_limit(j),int(j==0)],38,316,16,GOLD)
			if detail==j: button("查看详情",38,331,256)
			else: label("右键查看详情",38,364,18,PAPER)
	if profile>=0:
		draw_profile(profile)
		return
	if show_help or ask_restart:
		buttons.clear()
		draw_rect(Rect2(0,0,1600,900),Color("0b142883"))
		panel(Rect2(420,219,760,465))
		label("重新开始本场战斗？" if ask_restart else "渡口借刀　玩法",463,284,30,GOLD)
		if ask_restart:
			label("当前进度会重置，快速存档保留。",463,354)
			button("重新开战",464,592,160)
		else:
			var lines=["每次可先移动，再选一次攻击、技能或道具。待机可直接选朝向。","阿七对刀客用连偷，一次偷师并夺刃。用完任何技能均结束行动。","朝敌人待机更易格挡。格挡伤害减半，暴击伤害为 1.5 倍。","武器命中 2 次掌握招式，2、5 次升阶。普通攻击和回合开始各回 2 技力。","移动前右键当前武将换装或换反应。火计和水弹消耗法力。","空格待机或保持朝向，右键取消，F5 保存，F9 读取。"]
			for k in range(lines.size()): label(lines[k],463,339+k*40,20)
		button("关闭",967,592,157)

func item_icon(index,rect,active):
	var side=equipment_icons.get_width()/4.0
	var source=Rect2((index%4)*side,(index/4)*side,side,side)
	draw_texture_rect_region(equipment_icons,rect,source,Color.WHITE if active else Color("acbfe670"))

func section(x,y,w,title):
	label(title,x,y,23,GOLD)
	draw_line(Vector2(x,y+14),Vector2(x+w,y+14),Color("475878"),2)

func icon_id(id):
	if id<0: return 0
	if id==8: return 3
	return id if id<8 else SLOT_ICONS[id-8]

func slot_rect(k):
	return Rect2(600+208*(k%2),225+95*(k/2),195,81)

func options_for_slot():
	if picking==8: return battle.REACTIONS
	var list=[]
	for id in battle.bag:
		if battle.slot_for(id)==picking and id not in list and id!=battle.units[profile].gear[picking]: list.append(id)
	if battle.units[profile].gear[picking]>=0: list.append(-1)
	return list

func choice_rect(k):
	return Rect2(484,165+k*61,632,54)

func profile_click(point):
	if picking<0:
		var list=profile_keys(profile)
		for k in list.size():
			if skill_tile(k,list.size()).has_point(point):
				pinned_skill="" if pinned_skill==list[k] else list[k]
				sound.play("tap")
				queue_redraw()
				return
		if pinned_skill!="":
			pinned_skill=""
			queue_redraw()
			return
	if busy or not battle.preparing(profile): return
	if picking<0:
		for k in 8:
			if slot_rect(k).has_point(point): picking=k
		if Rect2(1074,549,342,54).has_point(point): picking=8
	else:
		var choices=options_for_slot()
		for k in choices.size():
			if not choice_rect(k).has_point(point): continue
			if picking==8: battle.units[profile].reaction=choices[k]
			else: battle.equip(profile,picking,choices[k])
			reset_mode()
			note="已调整装备与反应，可继续行动。"
			break
		picking=-1
	sound.play("tap")
	queue_redraw()

func draw_choices():
	var choices=options_for_slot()
	draw_rect(Rect2(0,0,1600,900),Color("051020bb"))
	panel(Rect2(456,92,688,136+61*choices.size()))
	label("选择反应 · 仅可装备一种" if picking==8 else "更换"+SLOT_NAMES[picking]+" · 队伍行囊",484,137,24,GOLD)
	for k in choices.size():
		var r=choice_rect(k)
		var id=choices[k]
		var hot=r.has_point(get_local_mouse_position())
		draw_rect(r,Color("315479") if hot else Color("1b3452"))
		if picking==8:
			label(id,504,r.position.y+35,21,GOLD)
			label(battle.REACT_DESC[k],653,r.position.y+34,18)
		elif id<0: label("卸下",504,r.position.y+35)
		else:
			item_icon(icon_id(id),Rect2(492,r.position.y+3,48,48),true)
			label(battle.gear_name(id),551,r.position.y+35,19,GOLD)
			var tip=battle.EFFECT[id-9] if id>=9 else "攻%d  %s  传授%s"%[battle.ATK[id],battle.TRAIT[battle.TYPE[id]],battle.TEACH[id]]
			label(tip,673,r.position.y+34,17)
	label(("暂无备用装备　" if choices.is_empty() else "")+"右键返回",486,204+61*choices.size(),17,Color("a5c6db"))

func draw_profile(j):
	buttons.clear()
	var u=battle.units[j]
	var enemy=j>=4
	var edit=not busy and battle.preparing(j)
	var accent=Color("ffab86") if enemy else Color("83dafa")
	var muted=Color("b9cce1")
	draw_rect(Rect2(0,0,1600,900),Color("051020bb"))
	panel(Rect2(142,118,1316,670),NAVY,GOLD)
	draw_rect(Rect2(150,126,1300,654),Color("705f47"),false,1)
	for x in [565,1038]: draw_line(Vector2(x,163),Vector2(x,675),Color("384e70"),2)
	section(184,183,346,"武将资料")
	panel(Rect2(185,219,108,108),Color("572431") if enemy else Color("184165"),accent)
	board.sprite(j,Vector2(239,321),115,self)
	label(battle.NAMES[j],315,243,28)
	label("等级 %d"%u.level,447,243,19,accent)
	label("体力 %d/%d　技力 %d/10"%[u.hp,battle.life(j),u.tp],315,283,17)
	label("法力 %d/%d　经验 %d/100"%[u.mp,battle.stat(j,5),u.exp],315,315,17)
	var intro="守在西岸的刀客，负责拦截过桥的行人。" if j==4 and u.skill=="" else INTRO[j]
	draw_multiline_string(font,Vector2(184,360),intro,HORIZONTAL_ALIGNMENT_LEFT,360,17,2,muted)
	section(184,431,346,"人物属性")
	label("当前       成长       下级",317,431,17,muted)
	for k in 6:
		var y=481+k*35
		var grade=battle.GROWTH[j][k]
		var val=battle.stat(j,k)
		if k%2==0: draw_rect(Rect2(180,y-24,352,33),Color("192f4b"))
		label(battle.ATTR[k],190,y,19,muted)
		label(val,322,y,20)
		label(grade,404,y,20,GOLD if grade in ["S","A"] else muted)
		label("+%d"%(battle.stat(j,k,1)-val),483,y,18,Color("83eacb"))
	section(600,183,404,"装备")
	label("点击槽位更换" if edit else "已装备 %d / 8"%(8-u.gear.count(-1)),861,183,18,accent)
	for k in 8:
		var rect=slot_rect(k)
		var x=rect.position.x
		var y=rect.position.y
		var id=u.gear[k]
		var active=id>=0
		var hot=edit and rect.has_point(get_local_mouse_position())
		draw_rect(rect,Color("2c3d51") if active or hot else Color("182b46"))
		draw_rect(rect,GOLD if active or hot else Color("304967"),false,1)
		item_icon(icon_id(id) if active else SLOT_ICONS[k],Rect2(x+9,y+11,58,58),active)
		label(SLOT_NAMES[k],x+78,y+31,17,GOLD if active else muted)
		label(battle.gear_name(id),x+78,y+61,20,PAPER if active else Color("9aafc9"))
	var w=battle.weapon(j)
	label(battle.style(j)+"　"+battle.TRAIT[battle.style(j)],601,626,18,accent)
	if w>=0:
		var taught=battle.TEACH[w]
		var progress_text="已掌握" if taught==u.skill or taught in u.learn else "学习 %d/2"%battle.xp[j]
		if enemy:
			progress_text="可传授" if u.skill!="" else ""
			if u.skill=="": taught=""
		label("第%d阶  攻击 +%d　%s  %s"%[battle.tier(j),battle.weapon_bonus(j),taught,progress_text],601,660,18)
	else: label("徒手作战，无法格挡或还击",601,660,18,muted)
	section(1074,183,342,"战斗属性")
	var vals=["攻击",battle.power(j),"防御",battle.defense(j),"法攻",battle.spell_power(j),"法防",battle.resist(j),"移动",battle.move_limit(j),"朝向",battle.HEADINGS[battle.directions[j]]]
	for k in 6:
		var x=1075+(k%2)*176
		var y=237+(k/2)*39
		label(vals[k*2],x,y,19,muted)
		label(vals[k*2+1],x+74,y,19)
	profile_skills(j)
	var reaction_y=357 if enemy and u.skill=="" else 549
	draw_rect(Rect2(1074,reaction_y,342,54),Color("214361"))
	label("反应　"+u.reaction,1090,reaction_y+35,20,GOLD)
	if edit: label("点击更换",1320,reaction_y+34,17,accent)
	draw_multiline_string(font,Vector2(1074,reaction_y+88),battle.REACT_DESC[battle.REACTIONS.find(u.reaction)],HORIZONTAL_ALIGNMENT_LEFT,340,17,2,muted)
	draw_line(Vector2(185,691),Vector2(1415,691),Color("475878"),1)
	label("成长从 S 到 D 递减，升级按各项天赋加点。　"+("主动命中两次学会武器招式，卸下后仍可使用。" if edit else "我方行动前，右键当前武将可换装备和反应。"),185,745,18,muted)
	button("关闭",CLOSE_PROFILE.position.x,CLOSE_PROFILE.position.y,CLOSE_PROFILE.size.x)
	if picking>=0: draw_choices()

func items(list):
	return "、".join(list) if not list.is_empty() else "无"

func capture_spell(file):
	assert(busy and sequence.kind in battle.MAGIC)
	while busy and beat<lerpf(sequence.wind,sequence.impact,.55): await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(file+".png")
	while busy and beat<sequence.impact+.15: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(file+"-impact.png")
	while busy: await get_tree().process_frame

func check_growth(root):
	restart()
	open_profile(4)
	profile_click(skill_tile(0,1).get_center())
	assert(pinned_skill=="夺刃" and skill_source(4,pinned_skill)=="可偷师")
	cancel()
	cancel()
	battle.units[0].learn=battle.TIPS.keys()
	open_profile(0)
	assert(profile_keys(0).size()==9 and skill_tile(8,9).end.y<549)
	await RenderingServer.frame_post_draw
	cancel()
	action("技能")
	await RenderingServer.frame_post_draw
	for key in battle.TIPS:
		assert(key in buttons.values())
		assert(skill_data(0,key).reach!="")
		for row in GLYPHS[key]: assert(row.length()==12)
	print("FERRY_SKILL_UI_OK")
	restart()
	open_profile(0)
	profile_click(slot_rect(0).get_center())
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(root+"-gear.png")
	profile_click(choice_rect(0).get_center())
	assert(battle.weapon(0)==8 and battle.style(0)=="剑" and battle.knows(0,"重斩"))
	profile_click(Vector2(1100,565))
	profile_click(choice_rect(3).get_center())
	assert(battle.units[0].reaction=="以牙还牙")
	cancel()
	for k in range(1,8): assert(battle.equip(0,k,k+8))
	assert(battle.move_limit(0)==9 and battle.defense(0)==10)
	assert(battle.equip(0,0,5))
	assert(battle.reach(0,Vector2i(5,6),Vector2i(7,6)))
	assert(not battle.reach(0,Vector2i(5,6),Vector2i(6,7)))
	assert(battle.equip(0,0,6))
	assert(not battle.reach(0,Vector2i(6,6),Vector2i(7,6)))
	assert(battle.equip(0,0,8))
	battle.hit(0,7)
	battle.hit(0,7)
	assert(battle.equip(0,0,0) and battle.knows(0,"重斩") and battle.xp[0]==0)
	battle.reward(0,35)
	assert(battle.stat(0,2)==17 and battle.units[0].level==6 and battle.life(0)==104)
	var saved=battle.snapshot()
	restart()
	battle.restore(saved)
	assert(battle.equip(0,0,8) and battle.tier(0)==2 and battle.units[0].level==6)
	assert(battle.units[0].reaction=="以牙还牙" and battle.move_limit(0)==9)
	restart()
	battle.actor=3
	battle.place(3,Vector2i(5,7))
	reset_mode()
	open_profile(3)
	profile_click(skill_tile(1,2).get_center())
	assert(pinned_skill=="火计" and skill_data(3,pinned_skill).effect=="法攻 40")
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(root+"-hero.png")
	cancel()
	assert(profile==3 and pinned_skill=="")
	cancel()
	battle.units[3].mp=7
	action("技能")
	action("火计")
	assert(mode=="移动" and not battle.spent)
	battle.units[3].mp=32
	action("火计")
	assert(mode=="火计" and battle.forecast(3,4,mode).risk==0)
	select(screen(marker(battle.loc(4))))
	await capture_spell(root+"-fire")
	assert(battle.units[3].mp==24 and battle.units[3].tp==10 and battle.spent)
	action("鼓舞")
	assert(battle.spent and mode=="朝向")
	restart()
	battle.actor=3
	battle.place(3,Vector2i(5,7))
	reset_mode()
	action("技能")
	action("水弹")
	var expected=battle.forecast(3,4,mode)
	assert(mode=="水弹" and expected.risk==0)
	select(screen(marker(battle.loc(4))))
	await capture_spell(root+"-water")
	assert(battle.units[3].mp==26 and battle.units[4].hp==75-expected.damage and battle.spent)
	print("FERRY_SPELL_OK")
	restart()
	battle.actor=1
	battle.place(1,Vector2i(6,6))
	reset_mode()
	battle.units[1].tp=4
	action("重斩")
	assert(mode=="移动" and not battle.spent)
	battle.units[1].tp=10
	action("重斩")
	detail=4
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(root+"-forecast.png")
	var preview=battle.forecast(1,4,mode)
	assert(preview.risk>0)
	battle.units[4].reaction="格挡"
	assert(battle.forecast(1,4,mode).block==60)
	battle.units[4].reaction="闪避"
	assert(battle.forecast(1,4,mode).evade==25)
	battle.units[4].reaction="以牙还牙"
	select(screen(marker(battle.loc(4))))
	while busy: await get_tree().process_frame
	var loss=75-battle.units[4].hp
	assert(battle.units[1].hp==148-(roundi(loss*.5) if loss<75 else 0))
	assert(battle.units[1].tp==5 and battle.units[1].mp==16 and battle.spent)
	action("技能")
	action("重斩")
	assert(mode=="朝向" and menu=="")
	print("FERRY_GROWTH_GEAR_REACTION_MAGIC_OK")
	restart()

func self_check():
	var capture=AudioEffectCapture.new()
	capture.buffer_length=5.0
	AudioServer.add_bus_effect(0,capture)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OS.get_environment("FERRY_CAPTURE"))
	var c=Vector2i(6,6)
	assert(pick(screen(marker(c)))==c and paths.has(c))
	var inspect=InputEventMouseButton.new()
	inspect.button_index=MOUSE_BUTTON_RIGHT
	inspect.position=screen(marker(battle.loc(5)))
	inspect.pressed=true
	var before=battle.snapshot()
	_unhandled_input(inspect)
	assert(profile==5)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OS.get_environment("FERRY_CAPTURE").get_basename()+"-info.png")
	_unhandled_input(inspect)
	assert(profile==-1 and before==battle.snapshot())
	inspect.button_index=MOUSE_BUTTON_LEFT
	inspect.position=Vector2(451,42)
	_unhandled_input(inspect)
	assert(profile==0)
	cancel()
	inspect.position=screen(marker(battle.loc(4)))
	_unhandled_input(inspect)
	assert(detail==4)
	await RenderingServer.frame_post_draw
	inspect.position=Vector2(142,351)
	_unhandled_input(inspect)
	assert(profile==4)
	cancel()
	cancel()
	hover=Vector2i(8,7)
	assert(paths.has(hover))
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OS.get_environment("FERRY_CAPTURE").get_basename()+"-route.png")
	print("FERRY_PROFILE_OK")
	select(screen(marker(c)))
	while busy: await get_tree().process_frame
	assert(mode=="攻击" and battle.loc(4) in battle.attack_cells(0))
	assert(battle.attack_cells(6).size()>4)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OS.get_environment("FERRY_CAPTURE").get_basename()+"-reach.png")
	action("技能")
	assert(menu=="技能")
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OS.get_environment("FERRY_CAPTURE").get_basename()+"-skills.png")
	action("偷师")
	select(screen(marker(battle.loc(4))))
	while busy: await get_tree().process_frame
	assert(battle.spent and mode=="朝向" and "夺刃" in battle.units[0].learn)
	action("攻击")
	action("技能")
	action("夺刃")
	assert(mode=="朝向" and menu=="" and battle.loot.is_empty())
	slot=OS.get_environment("FERRY_CAPTURE")+".%d.save"%OS.get_process_id()
	save_game()
	action("右上")
	assert(battle.actor!=0 and battle.directions[0]==3)
	load_game()
	DirAccess.remove_absolute(slot)
	assert(battle.spent and battle.loot.is_empty())
	open_profile(4)
	assert(profile_keys(4).is_empty())
	profile_click(skill_tile(0,1).get_center())
	assert(pinned_skill=="")
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OS.get_environment("FERRY_CAPTURE").get_basename()+"-empty.png")
	cancel()
	restart()
	battle.place(0,c)
	reset_mode()
	action("技能")
	action("连偷")
	select(screen(marker(battle.loc(4))))
	while busy: await get_tree().process_frame
	assert(battle.loot.size()==1 and battle.spent and battle.units[0].tp==5)
	assert("夺刃" in battle.units[0].learn and battle.units[0].mp==16)
	action("保持朝向")
	print("FERRY_INPUT_OK")
	var captured=capture.get_buffer(capture.get_frames_available())
	var peak=0.0
	for sample in captured: peak=maxf(peak,absf(sample.x))
	print("FERRY_SOUND ",captured.size()," frames, peak ",peak)
	assert(peak>0.01)
	AudioServer.remove_bus_effect(0,AudioServer.get_bus_effect_count(0)-1)
	restart()
	walk(paths[Vector2i(6,6)])
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var root=OS.get_environment("FERRY_CAPTURE").get_basename()
	get_viewport().get_texture().get_image().save_png(root+"-walk.png")
	while busy: await get_tree().process_frame
	action("攻击")
	select(screen(marker(battle.loc(4))))
	var baseline=impact_count
	assert(battle.units[4].hp==75)
	while impact_count==baseline: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(root+"-attack.png")
	assert(battle.units[0].hp==96 and battle.units[4].hp<75)
	while busy: await get_tree().process_frame
	assert(battle.units[0].hp<96 and impact_count==baseline+2 and battle.spent)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(root+"-wait.png")
	print("FERRY_COUNTER_OK")
	restart()
	battle.actor=6
	battle.units[0].reaction="反击"
	begin_action(6,0,"攻击")
	while beat<.40: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(root+"-bow.png")
	while busy: await get_tree().process_frame
	assert(battle.units[0].hp<96)
	restart()
	assert(battle.heal()==0 and not battle.spent)
	battle.units[0].hp=40
	action("道具")
	action("金疮药")
	assert(battle.units[0].hp==85 and battle.potions==2 and battle.spent)
	action("攻击")
	assert(mode=="朝向" and battle.heal()==0)
	action("左上")
	assert(battle.turns==1 and battle.directions[0]==2)
	restart()
	assert(battle.forecast(0,4).block==35)
	battle.directions[4]=0
	assert(battle.forecast(0,4).crit==45)
	battle.hit(0,4)
	battle.hit(0,4)
	assert(battle.power(0)==38 and battle.tier(0)==2)
	var legacy=battle.snapshot().slice(0,8)
	for u in legacy[0]:
		for key in ["gear","level","exp","tp","mp","reaction"]: u.erase(key)
	restart()
	battle.restore(legacy)
	assert(battle.power(0)==34 and battle.potions==3)
	action("待机")
	cancel()
	assert(battle.turns==0 and mode=="移动")
	for k in 4:
		restart()
		action("待机")
		select(screen(marker(battle.loc(0))+heading(k)*96))
		assert(battle.turns==1 and battle.directions[0]==k)
	restart()
	battle.units[0].hp=25
	battle.heal()
	var locked=battle.snapshot()
	restart()
	battle.restore(locked)
	reset_mode()
	assert(mode=="朝向" and battle.potions==2 and battle.heal()==0)
	restart()
	print("FERRY_TURN_OK")
	print("FERRY_BOW_OK")
	for cell in board.cells:
		if board.passable(cell):
			assert(pick(screen(marker(cell)))==cell,"pick "+str(cell))
	for dir in board.DIRS:
		var bridge=Vector2i(9,5)
		assert(board.passable(bridge+dir)==(dir.x==0))
	assert(board.linked(Vector2i(6,8),Vector2i(7,8),false))
	assert(not board.linked(Vector2i(6,6),Vector2i(7,6),false))
	assert(board.linked(Vector2i(6,6),Vector2i(7,6),true))
	print("FERRY_GRID_OK")
	await check_growth(root)
	for force_loss in [false,true]:
		restart()
		battle.rng.seed=81
		while battle.result=="" and battle.turns<140:
			var n=battle.actor
			if n>=4:
				var plan=battle.plan()
				assert(not battle.can_steal(0,"偷师"))
				if plan[0].size()>0: battle.place(n,plan[0].back())
				if plan[1]>=0: battle.strike(n,plan[1])
			elif not force_loss:
				var dest=battle.loc(n)
				var best=INF
				var target=-1
				for tile in battle.paths(n):
					for j in range(4,8):
						if battle.units[j].hp<=0: continue
						var d=battle.distance(tile,battle.loc(j))
						if battle.reach(n,tile,battle.loc(j)):
							d=-10
						if d<best:
							best=d
							dest=tile
							target=j
				battle.place(n,dest)
				if best<0: battle.strike(n,target)
			battle.finish()
		print("FERRY_RESULT ",battle.result," ",battle.turns)
		assert(battle.result==("败北" if force_loss else "胜利"))
	get_tree().quit()
