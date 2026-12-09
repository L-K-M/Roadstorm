class_name MenuSfx
extends Node
## Interface sounds: cursor move, confirm, back and race start.

var _streams := {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_streams["move"] = Synth.tone(660.0, 720.0, 0.045, "square", 0.22)
	_streams["confirm"] = Synth.sequence([Synth.tone(660.0, 660.0, 0.06, "square", 0.25), Synth.tone(990.0, 990.0, 0.11, "square", 0.25)])
	_streams["back"] = Synth.tone(520.0, 300.0, 0.09, "square", 0.22)
	_streams["start"] = Synth.sequence([Synth.tone(523.0, 523.0, 0.07, "square", 0.25), Synth.tone(659.0, 659.0, 0.07, "square", 0.25), Synth.tone(784.0, 784.0, 0.07, "square", 0.25), Synth.tone(1046.0, 1046.0, 0.22, "square", 0.25)])
	for i in 4:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_players.push_back(p)


func play(id: String) -> void:
	if not _streams.has(id):
		return
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _streams[id]
	p.play()
