extends Node
## The first scene. It opens the menu behind the loading screen, unless the command line
## asked for a mission.


func _ready() -> void:
	Loading.cover_now()
	if not Campaign.launched:
		Loading.to_menu.call_deferred()
