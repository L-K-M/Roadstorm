extends FrontEnd
## The menu screen is the front end opened on its main page.


## Developer start page (--menu=<page>), for screenshots.
static var start_page := "main"


func _ready() -> void:
	super._ready()
	var pages := {"main": Page.MAIN, "car": Page.CAR, "driver": Page.DRIVER, "course": Page.COURSE, "coast": Page.COAST, "options": Page.OPTIONS}
	var p: int = pages.get(start_page, Page.MAIN)
	if p == Page.COAST:
		_mode = "coast"
	_show(p)
