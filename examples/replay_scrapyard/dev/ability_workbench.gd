extends Node

const AuthoringJob=preload("res://addons/replay_authoring/job.gd")

@export var ability:Resource
var preview:Node
var encounter:Node
var layer:CanvasLayer
var message:Label
var latency:OptionButton
var selected:LineEdit
# The running authoring action, or null. It runs the same declared actions as the Replay dock.
var job:AuthoringJob
var result_path:String=""

func _ready():
	layer=CanvasLayer.new();layer.layer=5;add_child(layer)
	var box:=VBoxContainer.new();box.position=Vector2(990,12);box.custom_minimum_size=Vector2(278,0);layer.add_child(box)
	var title:=Label.new();title.text="Ability Authoring Workbench";box.add_child(title)
	selected=LineEdit.new();selected.text=ability.resource_path if ability!=null else "res://data/abilities/salvefield.tres";box.add_child(selected)
	button(box,"Load selected ability",load_selected)
	button(box,"Run isolated encounter",start_encounter)
	button(box,"Return to preview",stop_encounter)
	button(box,"Export reproduction",export_recording)
	button(box,"Verify last reproduction",run_job.bind("verify"))
	latency=OptionButton.new();latency.add_item("Local — 0 ms",0);latency.add_item("Typical — 80 ms",80);latency.add_item("Adverse — 150 ms",150);box.add_child(latency)
	button(box,"Run network encounter",run_job.bind("network"))
	button(box,"Replay rejected prediction",run_job.bind("correction"))
	button(box,"Test checkpoint takeover",run_job.bind("takeover"))
	button(box,"Cancel test job",cancel_job)
	message=Label.new();message.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;message.text="Edit and save the definition in Godot, then refresh the preview. Encounters admit a separate copy.";box.add_child(message)
	load_selected()

func button(parent:Node,text:String,callback:Callable):
	var item:=Button.new();item.text=text;item.pressed.connect(callback);parent.add_child(item)
func load_selected():
	if encounter!=null:return
	var resource:Resource=ResourceLoader.load(selected.text,"",ResourceLoader.CACHE_MODE_REPLACE_DEEP)
	if resource==null:message.text="Could not load the selected definition.";return
	ability=resource
	if preview==null:
		preview=load("res://dev/ability_preview.tscn").instantiate();preview.definition=ability;add_child(preview)
	else:preview.definition=ability;preview.preview_refresh()
func start_encounter():
	if encounter!=null or ability==null:return
	if preview!=null:preview.queue_free();preview=null
	encounter=load("res://dev/workbench.tscn").instantiate()
	encounter.ability=ability;encounter.cast_on_start=true;encounter.hurt=true
	add_child(encounter);message.text="Starting isolated encounter through normal profile, ready and cast actions…"
func stop_encounter():
	if encounter!=null:encounter.queue_free();encounter=null;await get_tree().process_frame
	load_selected()
func export_recording():
	if encounter==null or not encounter.export_recording():message.text="Start and stage an encounter first.";return
	message.text="Export requested: user://workbench.rplrec"
func run_job(action:String):
	if job!=null:return
	var inputs:Dictionary={"recording":ProjectSettings.globalize_path("user://workbench.rplrec")} if action=="verify" else {"definition":selected.text}
	if action=="network":inputs["latency"]=latency.get_selected_id()
	job=AuthoringJob.new();job.begin({"action":action,"inputs":inputs});result_path=job.result_path
	message.text=job.message
func _process(_dt:float):
	if job==null:return
	if job.poll():message.text=job.message;return
	message.text=str(job.report.message)
	if job.report.has("details"):message.text+="\n"+str(job.report.details)
	job=null
func cancel_job():
	if job!=null:job.cancel()
func _exit_tree():cancel_job()
