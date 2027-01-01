extends Node
## The first scene. It opens the menu behind the loading screen, unless the command line
## asked for a mission. The very first start measures the computer before that.


func _ready() -> void:
	Loading.cover_now()
	if Campaign.launched:
		return
	if Settings.first_start and DisplayServer.get_name() != "headless":
		Loading.to_benchmark.call_deferred()
	else:
		Loading.to_menu.call_deferred()
