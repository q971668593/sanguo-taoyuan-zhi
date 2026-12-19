extends Node

# Short synthesized samples. Layers: start, duration, Hz from/to, level, noise mix, decay.
const RATE=24000
const SCORE={
	"flame":[[0,.38,320,85,.56,.68,0],[.05,.29,160,580,.23,.18,0]],
	"burst":[[0,.32,155,36,.81,.16,5],[0,.37,890,160,.62,.94,4],[.085,.17,1700,520,.21,.9,4]],
	"bubble":[[0,.18,295,670,.32,.02,0],[.08,.21,460,990,.22,.04,0],[.04,.29,790,144,.23,.52,0]],
	"splash":[[0,.29,480,175,.52,.83,4],[.02,.12,240,560,.38,.04,2],[.085,.16,330,820,.29,.03,2],[.17,.14,560,1060,.18,.03,3]],
	"tap":[[0,.06,620,840,.28,0,4],[.028,.075,1050,1050,.18,0,5]],
	"back":[[0,.10,520,300,.29,.03,4]],
	"step":[[0,.075,170,65,.38,.23,5],[.012,.065,1900,650,.11,.97,6]],
	"wood":[[0,.09,310,180,.35,.13,6],[0,.055,620,570,.21,.12,4]],
	"land":[[0,.16,190,50,.63,.21,5],[.03,.12,310,80,.21,.95,6]],
	"jump":[[0,.135,270,840,.18,.2,2]],
	"swish":[[0,.165,190,1100,.57,.98,0],[.045,.10,950,260,.15,.64,0]],
	"bow":[[0,.16,640,155,.45,.18,6],[.018,.24,1330,370,.23,.81,0]],
	"hit":[[0,.095,1250,180,.65,.85,7],[0,.20,240,51,.8,.1,6],[.013,.19,1860,1820,.19,0,5],[.01,.13,2810,2680,.10,.02,6]],
	"heavy":[[0,.22,150,39,.92,.13,4],[0,.16,600,80,.6,.83,5],[0,.28,940,900,.24,.03,6],[.025,.22,1470,1440,.16,0,6]],
	"fall":[[0,.34,245,46,.6,.21,4],[.08,.25,155,36,.47,.52,5]],
	"learn":[[0,.17,523,523,.36,0,4],[.06,.19,659,659,.36,0,4],[.12,.24,784,784,.33,0,4],[.18,.29,1046,1046,.32,0,4]],
	"loot":[[0,.18,1320,1320,.3,0,5],[0,.11,2240,2240,.14,0,5],[.092,.34,1760,1760,.32,0,6],[.096,.28,2637,2637,.12,0,5]],
	"win":[[0,.24,523,523,.38,0,3],[.11,.24,659,659,.38,0,3],[.22,.24,784,784,.38,0,3],[.35,.65,1046,1046,.4,0,4],[.35,.65,523,523,.28,0,4]],
	"lose":[[0,.35,392,370,.33,0,4],[.2,.35,311,293,.34,0,4],[.4,.55,262,196,.33,0,4]]
}
var clips={}
var voices=[]
var cursor=0
var level=2

func _ready():
	var rng=RandomNumberGenerator.new()
	rng.seed=4931
	for key in SCORE:
		var samples=PackedFloat32Array()
		for layer in SCORE[key]:
			var start=int(layer[0]*RATE)
			var duration=int(layer[1]*RATE)
			samples.resize(maxi(samples.size(),start+duration))
			var phase=0.0
			var noise=0.0
			for n in range(duration):
				var f=float(n)/duration
				phase+=TAU*lerpf(layer[2],layer[3],f)/RATE
				noise=lerpf(noise,rng.randf_range(-1,1),0.36)
				var wave=sin(phase)+0.16*sin(phase*2)
				var env=sin(PI*f) if layer[6]==0 else exp(-layer[6]*f)
				env*=minf(1,n/30.0)*minf(1,(duration-n)/90.0)
				samples[start+n]+=lerpf(wave,noise*1.6,layer[5])*env*layer[4]
		var bytes=PackedByteArray()
		bytes.resize(samples.size()*2)
		for n in samples.size(): bytes.encode_s16(n*2,int(tanh(samples[n])*30000))
		var clip=AudioStreamWAV.new()
		clip.format=AudioStreamWAV.FORMAT_16_BITS
		clip.mix_rate=RATE
		clip.data=bytes
		clips[key]=clip
	for n in 8:
		var voice=AudioStreamPlayer.new()
		add_child(voice)
		voices.append(voice)

func play(key,pitch=1.0):
	if level==0: return
	var voice=voices[cursor]
	cursor=(cursor+1)%voices.size()
	voice.stream=clips[key]
	voice.volume_db=-6 if level==2 else -15
	voice.pitch_scale=pitch
	voice.play()

func cycle():
	level=(level+1)%3
	if level==0:
		for v in voices: v.stop()
	play("tap")
