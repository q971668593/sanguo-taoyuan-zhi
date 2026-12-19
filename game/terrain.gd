extends Node2D

const DIRS = [Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT,Vector2i.UP]
const STAIRS = [Vector2i(7,8),Vector2i(3,10),Vector2i(9,3),Vector2i(8,2)]
const N = 13
const TILE = [Vector2(0,-30),Vector2(60,0),Vector2(0,30),Vector2(-60,0)]
const ROCKS = [Vector2i(2,7),Vector2i(5,11),Vector2i(11,7),Vector2i(5,1),Vector2i(8,0),Vector2i(11,0)]
var cells = []
var atlas:Texture2D
var rng = RandomNumberGenerator.new()

func _ready():
	atlas = ImageTexture.create_from_image(Image.load_from_file("res://assets/units.png"))
	for d in range(25):
		for i in range(N):
			var c = Vector2i(i,d-i)
			if inside(c):
				cells.append(c)

func inside(c):
	return c.x >= 0 and c.y >= 0 and c.x < N and c.y < N

func height(c):
	if c.y in [4,5]:
		if c.x==3: return 2
		return 1 if c.x==9 else 0
	if c.y < 4:
		if c.y == 3 and c.x >= 7: return 1
		return 3 if c.y <= 1 else 2
	if c.x <= 2: return 3
	if c.x <= 6 and c.y >= 6: return 2
	return 1

func ground(c):
	return Vector2(800+60*(c.x-c.y),150+30*(c.x+c.y))

func pos(c):
	return ground(c)-Vector2(0,height(c)*38)

func passable(c):
	return inside(c) and height(c)>0 and c not in ROCKS

func linked(a,b,jump):
	if not passable(b): return false
	var delta = abs(height(a)-height(b))
	if delta == 0: return true
	var low = a if height(a)<height(b) else b
	var high = b if low==a else a
	return delta == 1 and (jump or (low in STAIRS and high-low==uphill(low)))

func uphill(c):
	if c.y<=3: return Vector2i.UP
	return Vector2i.LEFT

func shape(p,scale_factor=1.0):
	var points = PackedVector2Array()
	for t in TILE: points.append(p+t*scale_factor)
	return points

func tile(p,col,edge):
	draw_colored_polygon(shape(p,1.005),col)
	var line = shape(p)
	line.append(line[0])
	draw_polyline(line,edge,1.4)

func sprite(id,p,h,canvas=self):
	var rect = Rect2((id%4)*313.5,floor(id/4.0)*313.5,313.5,306)
	canvas.draw_texture_rect_region(atlas,Rect2(p-Vector2(h*0.5,h*0.95),Vector2(h,h)),rect)

func face(a,b,depth,bright):
	var v = Vector2(0,depth)
	var base = Color("b97840") if bright else Color("835038")
	draw_colored_polygon([a,b,b+v,a+v],base)
	for y in range(0,depth,10):
		var f = 0.0
		while f < 1.0:
			var end = minf(1.0,f+rng.randf_range(0.25,0.68))
			var l = a.lerp(b,f)+Vector2.DOWN*y
			var r = a.lerp(b,end)
			r.y += y
			var k = Vector2.DOWN*min(9,depth-y)
			draw_colored_polygon([l,r,r+k,l+k],base.lightened(rng.randf_range(0.04,0.29)))
			f = end
	draw_line(a,b,Color("637134"),5)
	for i in range(16):
		var t = a.lerp(b,rng.randf())
		draw_line(t,t+Vector2(0,rng.randi_range(3,10)),Color("94ab3d"),3)

func stairs(c,p):
	var rise=ground(c)-ground(c+uphill(c))
	var side=Vector2(-rise.x,rise.y)
	var start=p-(rise+side)*0.5
	for i in range(5):
		var a=start+rise*i/5.0-Vector2(0,(5-i)*7.6)
		var b = a+side
		var d = rise/5.0
		draw_colored_polygon([a,b,b+d,a+d],Color("e5d7bd"))
		draw_colored_polygon([a+d,b+d,b+d+Vector2(0,8),a+d+Vector2(0,8)],Color("82776b"))
		draw_line(a+d,b+d,Color("fff1ce"),2)

func _draw():
	rng.seed=588
	for d in range(-14,42):
		for i in range(-20,34):
			var c=Vector2i(i,d-i)
			var p=pos(c)
			if abs(p.x-800)>2000 or abs(p.y-450)>1400: continue
			var water=height(c)==0
			for dir in [Vector2i.RIGHT,Vector2i.DOWN]:
				var diff=height(c)-height(c+dir)
				if diff>0:
					face(p+Vector2(60 if dir.x else -60,0),p+Vector2(0,30),38*diff,dir.x!=0)
			if water:
				tile(p,Color("168e98"),Color("1c939a"))
				for k in range(15):
					var a=p+Vector2(rng.randi_range(-30,30),rng.randi_range(-14,14))
					draw_line(a,a+Vector2(rng.randi_range(3,18),0),Color("62dcd9") if k%4==0 else Color("28b6b6"),2)
			elif c.y in [4,5]:
				for k in range(8):
					var a=p+Vector2(0,-30)+Vector2(-60,30)*k/8.0
					var b=a+Vector2(60,30)
					var e=Vector2(-7.5,3.75)
					draw_colored_polygon([a,b,b+e,a+e],Color("e8ab59"))
					draw_line(a,b,Color("81502c"),1.8)
				for x in [-1,1]:
					var v=p+Vector2(28,14)*x+Vector2(27,-13)*(1 if c.y==4 else -1)
					draw_rect(Rect2(v-Vector2(5,17),Vector2(10,20)),Color("763e24"))
					draw_rect(Rect2(v-Vector2(5,17),Vector2(10,5)),Color("ffdb85"))
			else:
				var road=(c.x==9 or c.y==8 or (c.x==3 and c.y<7))
				var base=Color("e6bf70") if road else Color("b5cf58")
				base=base.darkened(rng.randf_range(0,0.065))
				tile(p,base,base.darkened(0.09))
				for k in range(48):
					var t=p+Vector2(53,26)*rng.randf_range(-0.49,0.49)+Vector2(-53,26)*rng.randf_range(-0.49,0.49)
					draw_rect(Rect2(t,Vector2(rng.randi_range(2,8),2)),base.lightened(0.19) if k%2 else base.darkened(0.10))
				if c in STAIRS: stairs(c,p)
				elif c in [Vector2i(8,0),Vector2i(11,0)]: sprite(11,p,110)
				elif c in ROCKS: sprite(12,p+Vector2(0,12),84)
				elif not inside(c):
					if rng.randf()<0.46:
						sprite([8,9,8,10,13][rng.randi_range(0,4)],p,rng.randi_range(96,168))
				elif rng.randf()<0.21: sprite(13,p+Vector2(24,7),36)
	for c in _outer_band():
		draw_colored_polygon(shape(pos(c),1.01),Color("183f4959"))

func _outer_band():
	var tiles=[]
	for i in range(-16,29):
		for j in range(-16,29):
			var c=Vector2i(i,j)
			if not inside(c): tiles.append(c)
	return tiles
