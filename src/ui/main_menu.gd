extends FrontEnd
## The menu screen is the front end opened on its main page.


## Developer start page (--menu=<page>), for screenshots.
static var start_page := "main"


func _ready() -> void:
	var previous := Game.session
	super._ready()
	if previous.get("return_to_grid", false):
		_mode = "split"
		_lobby.grid = previous.grid
		_lobby.grid.drop_unplugged()
		_laps = previous.laps
		_difficulty = previous.difficulty
		_course_index = TrackLibrary.ids().find(previous.track)
		_show(Page.LOCAL)
		return
	var pages := {"main": Page.MAIN, "car": Page.CAR, "course": Page.COURSE, "coast": Page.COAST, "options": Page.OPTIONS}
	var p: int = pages.get(start_page, Page.MAIN)
	if p == Page.COAST:
		_mode = "coast"
	_show(p)
