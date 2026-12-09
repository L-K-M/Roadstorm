extends FrontEnd
## The menu screen is the front end opened on its main page.


func _ready() -> void:
	super._ready()
	_show(Page.MAIN)
