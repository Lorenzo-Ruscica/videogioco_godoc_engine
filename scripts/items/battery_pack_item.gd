class_name BatteryPackItem
extends PickupItem


func _on_interacted(interactor: Node3D) -> void:
	if holder != null:
		return
	if interactor is PlayerController:
		var pc := interactor as PlayerController
		if pc.held_item is DynamoFlashlight:
			var torch := pc.held_item as DynamoFlashlight
			if torch.get_battery_ratio() < 0.98:
				torch.recharge_full_silent()
				NoiseBus.emit_from(self, global_position, 1.8, 0.12, &"battery_swap", pc)
				queue_free()
				return
	super._on_interacted(interactor)
