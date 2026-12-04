class_name FuseSocket
extends Node3D

signal fuse_changed()

var installed_fuse: PickupItem = null
var _fuse_audio: AudioStreamPlayer3D = null

@onready var fuse_mount: Marker3D = $FuseMount
@onready var status_led: LightFixture = $StatusLed
@onready var interactable: Interactable = $Interactable


func _ready() -> void:
	if is_instance_valid(interactable):
		interactable.interacted.connect(_on_interacted)
	if is_instance_valid(status_led):
		status_led.set_lit(false)
	_fuse_audio = AudioStreamPlayer3D.new()
	_fuse_audio.name = "FuseAudio"
	_fuse_audio.max_distance = 9.0
	_fuse_audio.unit_size = 1.8
	_fuse_audio.volume_db = -5.0
	add_child(_fuse_audio)


func has_valid_fuse() -> bool:
	return is_instance_valid(installed_fuse)


func _on_interacted(interactor: Node3D) -> void:
	if installed_fuse == null:
		if interactor is PlayerController:
			var pc := interactor as PlayerController
			if is_instance_valid(pc.held_item) and pc.held_item.item_id == "industrial_fuse":
				var fuse: PickupItem = pc.held_item
				pc.clear_held_item_if(fuse)
				installed_fuse = fuse
				fuse.holder = null
				if is_instance_valid(fuse.interactable):
					fuse.interactable.interaction_enabled = false
				fuse.freeze = true
				fuse.collision_layer = 0
				fuse.collision_mask = 0
				fuse.reparent(fuse_mount, false)
				fuse.position = Vector3.ZERO
				fuse.rotation = Vector3.ZERO
				if is_instance_valid(status_led):
					status_led.set_lit(true)
				if is_instance_valid(_fuse_audio) and is_inside_tree():
					_fuse_audio.stream = DiegeticAudioSynth.get_fuse_snap(true)
					_fuse_audio.play()
				fuse_changed.emit()
	else:
		var fuse: PickupItem = installed_fuse
		installed_fuse = null
		if interactor is PlayerController and (interactor as PlayerController).held_item == null:
			(interactor as PlayerController).equip_item(fuse)
		else:
			var world_root: Node3D = get_tree().current_scene.get_node_or_null("Props") as Node3D
			if world_root == null:
				world_root = get_tree().current_scene as Node3D
			fuse.on_dropped(world_root, fuse_mount.global_transform, Vector3(0.0, 0.5, 0.8))
		if is_instance_valid(status_led):
			status_led.set_lit(false)
		if is_instance_valid(_fuse_audio) and is_inside_tree():
			_fuse_audio.stream = DiegeticAudioSynth.get_fuse_snap(false)
			_fuse_audio.play()
		fuse_changed.emit()
