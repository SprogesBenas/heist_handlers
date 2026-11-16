extends StaticBody3D

signal grabbed

func interact(_from_pos: Vector3 = Vector3.ZERO) -> void:
	grabbed.emit()
	queue_free()
