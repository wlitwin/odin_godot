extends Node
@export var exit_after_success:=false
var phase:=0
var started:=0
var gesture:=false
var flash_seen:=false
func _ready():started=Time.get_ticks_msec()
func _input(event:InputEvent):
	if event is InputEventMouseButton and event.pressed:gesture=true
func _process(_dt:float):
	var game=get_parent()
	if Time.get_ticks_msec()-started>15000:
		print("REPLAY_PACKAGE_BROWSER_FAIL timeout");set_process(false);return
	if game.probe("ready")!=1:return
	if game.effect_probe("live")>0:flash_seen=true
	if game.effect_probe("begun")>1 or game.effect_probe("played")>1 or game.effect_probe("dropped")!=0:
		print("REPLAY_PACKAGE_BROWSER_FAIL duplicate/dropped effect");set_process(false);return
	if phase==0:
		print("REPLAY_PACKAGE_BROWSER_READY")
		phase=-1
	elif phase==-1 and gesture:game.move(1);phase=1
	elif phase==1 and abs(game.probe("x")-game.get_node("Coin").position.x)<=18:game.move(0);game.take();phase=2
	elif phase==2 and game.probe("bag1")==1 and game.probe("coin")==0 and flash_seen and game.effect_probe("played")==1 and game.effect_probe("live")==0:
		print("REPLAY_PACKAGE_BROWSER_OK coin=0 bag1=1 effects=1 sound=1 expired=true")
		set_process(false)
		if exit_after_success:finish_game(game)

func finish_game(game:Node) -> void:
	# Keep this observer alive while the owned game scene is removed, matching
	# the native shutdown journey and Scrapyard's production failure handler.
	var tree:=get_tree()
	var refs:Array[WeakRef]=[]
	for player in game.find_children("*","AudioStreamPlayer",true,false):
		if player.stream!=null:refs.append(weakref(player.stream))
	reparent(tree.root)
	game.queue_free()
	await tree.process_frame
	await tree.process_frame
	var deadline:=Time.get_ticks_msec()+2000
	while refs.any(func(ref:WeakRef)->bool:return ref.get_ref()!=null):
		assert(Time.get_ticks_msec()<deadline,"browser game audio survived scene removal")
		await tree.create_timer(.01).timeout
	print("REPLAY_PACKAGE_BROWSER_CLEANUP_OK")
	tree.quit()
