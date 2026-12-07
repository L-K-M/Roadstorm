class_name PlayerRoster
extends RefCounted
## Pure, deterministic local-player roster for one to four players (M3.1 slice).
##
## This component owns device-to-player-slot ownership, per-device control
## preference, per-slot settings, per-slot ready state and the host slot for
## local play. It is the ownership and preference half of the input seam
## described by docs/TECHNICAL_DESIGN.md:139 and PLAN.md M3.1; it performs no
## device discovery, no scene or UI wiring, no keyboard/gamepad event routing
## and no persistence beyond the lifetime of the roster instance. A future
## input router supplies real devices and saves preferences; this roster only
## decides what is legal and remembers it.
##
## Devices. `Device.keyboard()` is the single keyboard device.
## `Device.gamepad(i, guid, name)` identifies gamepad `i`; gamepads are distinct
## devices. A device's fingerprint is its kind, index, platform GUID and name.
## The kind and index form the routing key `id()` (Godot routes joypad events
## by index); the GUID tells a reused index apart, because the platform may hand
## a freed index to a different controller. A device is known only when its kind
## is valid, its index is in range (keyboard index 0, gamepad index
## 0..`MAX_GAMEPADS` - 1), its GUID and name are bounded text without control
## characters, and a keyboard carries no GUID. Anything else is refused as
## `UNKNOWN_DEVICE`. GUIDs identify a controller model rather than a unit, so
## two identical pads can share one: a GUID mismatch proves a different device,
## a match does not prove the same one. Names are informational and never
## compared.
##
## Reused indices. When a slot is owned by a routing key and a device presents
## the same key with a different GUID, every operation that names that device
## as an owner (`join`, `leave`, `reassign`, `set_preference`) refuses with
## `FINGERPRINT_MISMATCH`. Only `replace_device()` on the owning slot itself
## may hand that slot to the new controller, as an explicit replacement.
##
## Slots and ownership. There are `MAX_PLAYERS` slots, indexed 0..3. A device
## owns at most one slot and a slot at most one device. `join()` places a device
## in the lowest free slot, or in a caller-selected free slot. `leave()` frees
## the device's slot. `reassign()` moves an owned device, with its slot
## settings and host status, to a free slot; a target occupied by a different
## device is refused as `DEVICE_ALREADY_OWNED` rather than stealing it.
## `replace_device()` puts an unowned device into an occupied slot, preserving
## the slot's settings, host status and position (docs/GAME_DESIGN.md:15).
## Joining, reassigning and replacing reset that slot's ready state. Leaving
## preserves the device's control preference and resets the freed slot's
## settings to defaults. Every occupant change increments the slot's
## `slot_generation()`, so a consumer that keys state by slot can detect that
## the occupant changed underneath it.
##
## Preferences. Each device routing key has at most one `ControlPreference`: a
## mapping id (`keyboard_wasd`, `keyboard_arrows`, `gamepad_default`, or
## `remap_<index>` with `0 <= index < MAX_REMAPS`) and a steering deadzone in
## [0, 1). Joining a device with no stored preference assigns the provisional
## per-kind default (keyboard `keyboard_wasd`, gamepad `gamepad_default`,
## deadzone `DEFAULT_DEADZONE`). Preferences survive leave and rejoin, and follow
## the device across reassignment. `set_preference()` validates the mapping and
## deadzone atomically and stores a copy. Preferences are keyed by routing key,
## so a different controller that later receives a free index starts from the
## preference stored for that index; per-model presets are a router concern.
##
## Slot settings. Assists, steering smoothing, camera/FOV and HUD scale belong
## to the player slot, not the device (docs/GAME_DESIGN.md:15). Each occupied
## slot carries one `SlotSettings`; a newly joined slot starts from defaults and
## `set_slot_settings()` validates and stores a copy atomically. The value set
## and ranges are provisional pending the M3 lobby and M5 camera/HUD work.
## This roster only stores them. `InputRouter` applies steering smoothing,
## `LocalRaceControls` auto-accelerate, `RaceSimulation` the stability level
## and the race presentation camera, FOV and HUD scale, each for its own slot
## (docs/evidence/seat-assists-20261206.md).
##
## Host. The initiating slot is host: the first join into an empty roster makes
## that slot host. `transfer_host()` hands hosting to another occupied slot.
## When the host slot is freed, hosting passes to the lowest remaining occupied
## slot (docs/GAME_DESIGN.md:228); an empty roster has `NO_HOST`. A reassigned
## host keeps hosting from its new slot, and a replaced device keeps the slot's
## host status. Showing the visible succession notice is a UI concern.
##
## Ready state. Each occupied slot carries a boolean ready flag. `all_ready()`
## is true only when at least one slot is occupied and every occupied slot is
## ready; an empty roster is not all-ready. Ready is per slot, so moving a
## device to another slot clears it.
##
## Refusals. Every mutating method returns a `Refusal` code, `Refusal.NONE` on
## success. A refusal never mutates roster state. The stable code names are
## available through `refusal_name()`.
##
## Determinism. The roster holds no clock, no random source and no engine
## global state, and it stores copies of caller-supplied devices, preferences
## and settings. The same operation sequence applied to two fresh instances
## produces identical `snapshot()` dictionaries, so a recorded operation log
## can be replayed exactly. `snapshot()` sorts preference keys so serialization
## does not depend on insertion order.
##
## Scope limits: no real device enumeration or hotplug, no scene/UI wiring, no
## keyboard/gamepad event routing, no save/load, no car selection, no assist or
## camera behaviour (settings are stored values only), and no `OneSlotControls`
## integration. This is not M3.1 acceptance; rendering, real device discovery
## and the integrated menu flow are separate.

## Maximum number of local player slots.
const MAX_PLAYERS := 4
## Maximum number of distinct gamepad devices in the known-device universe.
const MAX_GAMEPADS := 4
## Provisional upper bound on `remap_<index>` mapping ids. Pending the M3
## remap catalog; an index at or above this bound is refused.
const MAX_REMAPS := 8
## Provisional default steering deadzone, matching `OneSlotControls`.
const DEFAULT_DEADZONE := 0.15
## Keyboard mapping id: WASD or arrows as alternative bindings for one player.
const KEYBOARD_WASD := "keyboard_wasd"
## Keyboard mapping id: the alternative arrow-key binding set.
const KEYBOARD_ARROWS := "keyboard_arrows"
## Gamepad mapping id: the documented controller defaults.
const GAMEPAD_DEFAULT := "gamepad_default"
## Mapping ids that need no numeric remap index.
const BUILTIN_MAPPING_IDS: Array[String] = [
	KEYBOARD_WASD,
	KEYBOARD_ARROWS,
	GAMEPAD_DEFAULT,
]
## Serialization tag for `snapshot()`. v2 adds fingerprints, slot settings,
## slot generations and the host slot.
const SNAPSHOT_SCHEMA := "roadstorm.player_roster.snapshot.v2"
## Sentinel for "join into the lowest free slot".
const SLOT_ANY := -1
## `host_slot()` value for an empty roster.
const NO_HOST := -1
## Upper bound on a device GUID. Godot reports 32 hex digits for SDL-mapped
## pads and short tags such as `__XINPUT_DEVICE__`; 64 leaves headroom.
const MAX_GUID_LENGTH := 64
## Upper bound on a device display name.
const MAX_DEVICE_NAME_LENGTH := 128
## Display name of the single keyboard device.
const KEYBOARD_NAME := "Keyboard"

## Slot camera modes from docs/GAME_DESIGN.md:218.
const CAMERA_CHASE := "chase"
const CAMERA_NEAR_CHASE := "near_chase"
const CAMERA_HOOD := "hood"
const CAMERA_MODES: Array[String] = [CAMERA_CHASE, CAMERA_NEAR_CHASE, CAMERA_HOOD]
## Slot stability assist levels: the Standard assist that AI also use, and the
## optional stronger setting from docs/GAME_DESIGN.md:13.
const STABILITY_STANDARD := "standard"
const STABILITY_STRONG := "strong"
const STABILITY_LEVELS: Array[String] = [STABILITY_STANDARD, STABILITY_STRONG]
## Provisional slot camera FOV range and default, in degrees.
const MIN_FOV_DEG := 60.0
const MAX_FOV_DEG := 100.0
const DEFAULT_FOV_DEG := 75.0
## HUD scale range: 100% up to the documented 150% ceiling.
const MIN_HUD_SCALE := 1.0
const MAX_HUD_SCALE := 1.5
const DEFAULT_HUD_SCALE := 1.0
## Provisional steering smoothing in [0, 1]; 0 applies none.
const DEFAULT_STEERING_SMOOTHING := 0.0
## Field names of the slot settings dictionary shape, shared by profiles and
## the lobby handoff.
const SETTINGS_KEYS: Array[String] = [
	"stability_assist", "auto_accelerate", "steering_smoothing", "camera_mode", "fov_deg", "hud_scale",
]
## Suffix that `SlotSettings.assists_identity()` appends for auto-accelerate.
const AUTO_ACCELERATE_SUFFIX := "+auto_accelerate"
## Revision of the non-Standard assist behaviour: the Strong stability tuning
## (`RaceDriftPhase.STRONG_*`) and auto-accelerate (`OneSlotControls`
## `with_auto_accelerate`). Every non-Standard assist label carries it, so a
## retune that bumps it gives new record and ghost keys instead of reusing
## old ones. `tests/modes/test_assist_record_identity.gd` pins the behaviour
## of each revision and fails when it changes without a bump. Standard is the
## stock tuning every driver shares and stays exactly `standard`.
const ASSIST_TUNING_REVISION := 1
## Joins an assist label to its tuning revision, e.g. `strong.r1`.
const ASSIST_REVISION_SEPARATOR := ".r"

## Stable refusal codes returned by every mutating method. New codes are
## appended so earlier numeric values stay stable.
enum Refusal {
	NONE = 0,
	## No free slot: the roster already holds `MAX_PLAYERS` devices.
	ROSTER_FULL,
	## The device already owns a slot (same routing key and GUID).
	DUPLICATE_DEVICE,
	## The device identity is not in the known-device universe.
	UNKNOWN_DEVICE,
	## The caller-selected slot is already occupied by another device.
	SLOT_OCCUPIED,
	## The slot index is outside 0..`MAX_PLAYERS` - 1.
	INVALID_SLOT,
	## The slot is valid but empty.
	EMPTY_SLOT,
	## The device does not currently own a slot.
	DEVICE_NOT_OWNED,
	## Reassignment or replacement would take a slot, or a device, owned
	## elsewhere; refusing to steal.
	DEVICE_ALREADY_OWNED,
	## The mapping id is neither built in nor a `remap_<index>` id.
	UNKNOWN_MAPPING,
	## The remap index is outside 0..`MAX_REMAPS` - 1.
	OUT_OF_RANGE_REMAP,
	## The deadzone is nonfinite or outside [0, 1).
	INVALID_DEADZONE,
	## The preference object itself is null.
	INVALID_PREFERENCE,
	## The device's routing key is owned by a slot whose recorded GUID differs:
	## a reused index presented by a different controller.
	FINGERPRINT_MISMATCH,
	## The slot settings are null or hold an unknown or out-of-range value.
	INVALID_SETTINGS,
}

const REFUSAL_NAMES := {
	Refusal.NONE: "none",
	Refusal.ROSTER_FULL: "roster_full",
	Refusal.DUPLICATE_DEVICE: "duplicate_device",
	Refusal.UNKNOWN_DEVICE: "unknown_device",
	Refusal.SLOT_OCCUPIED: "slot_occupied",
	Refusal.INVALID_SLOT: "invalid_slot",
	Refusal.EMPTY_SLOT: "empty_slot",
	Refusal.DEVICE_NOT_OWNED: "device_not_owned",
	Refusal.DEVICE_ALREADY_OWNED: "device_already_owned",
	Refusal.UNKNOWN_MAPPING: "unknown_mapping",
	Refusal.OUT_OF_RANGE_REMAP: "out_of_range_remap",
	Refusal.INVALID_DEADZONE: "invalid_deadzone",
	Refusal.INVALID_PREFERENCE: "invalid_preference",
	Refusal.FINGERPRINT_MISMATCH: "fingerprint_mismatch",
	Refusal.INVALID_SETTINGS: "invalid_settings",
}

var _slots: Array[Slot] = []
var _preferences: Dictionary = {}
var _host_slot := NO_HOST


func _init() -> void:
	for index in range(MAX_PLAYERS):
		var slot := Slot.new()
		slot.index = index
		_slots.append(slot)


## Stable readable name for a refusal code.
static func refusal_name(p_refusal: int) -> String:
	return String(REFUSAL_NAMES.get(p_refusal, "unknown"))


## True when `p_text` has at most `p_max_length` characters and no control
## characters.
static func _is_bounded_text(p_text: String, p_max_length: int) -> bool:
	if p_text.length() > p_max_length:
		return false
	for position in range(p_text.length()):
		var code := p_text.unicode_at(position)
		if code < 0x20 or code == 0x7f:
			return false
	return true


# --- Device identity --------------------------------------------------------


## One physical local input device. Keyboard is a single device at index 0;
## gamepads are distinct devices at their own indices.
class Device extends RefCounted:
	## Device kinds. The keyboard is one device; each gamepad index is distinct.
	enum DeviceKind { KEYBOARD, GAMEPAD }

	var kind: DeviceKind
	# Defaults describe no known device; use the keyboard()/gamepad() factories.
	var index := -1
	## Platform GUID (for gamepads, `Input.get_joy_guid()`); empty for keyboard.
	var guid := ""
	## Display name (for gamepads, `Input.get_joy_name()`). Informational only.
	var name := ""

	static func keyboard() -> Device:
		var device := Device.new()
		device.kind = DeviceKind.KEYBOARD
		device.index = 0
		device.name = PlayerRoster.KEYBOARD_NAME
		return device

	static func gamepad(p_index: int, p_guid: String = "", p_name: String = "") -> Device:
		var device := Device.new()
		device.kind = DeviceKind.GAMEPAD
		device.index = p_index
		device.guid = p_guid
		device.name = p_name
		return device

	## True when this identity is in the roster's known-device universe.
	func is_valid() -> bool:
		if not PlayerRoster._is_bounded_text(guid, PlayerRoster.MAX_GUID_LENGTH):
			return false
		if not PlayerRoster._is_bounded_text(name, PlayerRoster.MAX_DEVICE_NAME_LENGTH):
			return false
		match kind:
			DeviceKind.KEYBOARD:
				return index == 0 and guid.is_empty()
			DeviceKind.GAMEPAD:
				return index >= 0 and index < PlayerRoster.MAX_GAMEPADS
		return false

	## Stable routing key. Two devices with the same id arrive on the same
	## platform input channel; `matches()` decides whether they can be the same
	## controller.
	func id() -> String:
		match kind:
			DeviceKind.KEYBOARD:
				return "keyboard" if index == 0 else "keyboard:%d" % index
			DeviceKind.GAMEPAD:
				return "gamepad:%d" % index
		return "invalid"

	## True when `p_other` has the same routing key and GUID. Names are not
	## compared.
	func matches(p_other: Device) -> bool:
		return p_other != null and id() == p_other.id() and guid == p_other.guid

	## The (kind, index, GUID, name) fingerprint.
	func fingerprint() -> Dictionary:
		return {
			"kind": "keyboard" if kind == DeviceKind.KEYBOARD else "gamepad",
			"index": index,
			"guid": guid,
			"name": name,
		}

	func copy() -> Device:
		var device := Device.new()
		device.kind = kind
		device.index = index
		device.guid = guid
		device.name = name
		return device

	## Provisional default mapping for a newly joined device of this kind.
	func default_mapping_id() -> String:
		return (
			PlayerRoster.KEYBOARD_WASD
			if kind == DeviceKind.KEYBOARD
			else PlayerRoster.GAMEPAD_DEFAULT
		)

	func to_dictionary() -> Dictionary:
		return {
			"kind": kind,
			"index": index,
			"id": id(),
			"guid": guid,
			"name": name,
			"valid": is_valid(),
		}

	func _to_string() -> String:
		return id()


# --- Per-device control preference ------------------------------------------


## A device's preferred control mapping and steering deadzone. Mapping ids are
## validated by `PlayerRoster.set_preference()`.
class ControlPreference extends RefCounted:
	var mapping_id := PlayerRoster.GAMEPAD_DEFAULT
	var deadzone := PlayerRoster.DEFAULT_DEADZONE

	static func built_in(
		p_mapping_id: String,
		p_deadzone: float = PlayerRoster.DEFAULT_DEADZONE
	) -> ControlPreference:
		var preference := ControlPreference.new()
		preference.mapping_id = p_mapping_id
		preference.deadzone = p_deadzone
		return preference

	static func remap(
		p_index: int,
		p_deadzone: float = PlayerRoster.DEFAULT_DEADZONE
	) -> ControlPreference:
		var preference := ControlPreference.new()
		preference.mapping_id = "remap_%d" % p_index
		preference.deadzone = p_deadzone
		return preference

	func copy() -> ControlPreference:
		var preference := ControlPreference.new()
		preference.mapping_id = mapping_id
		preference.deadzone = deadzone
		return preference

	func to_dictionary() -> Dictionary:
		return {"mapping_id": mapping_id, "deadzone": deadzone}


# --- Per-slot settings ------------------------------------------------------


## Gameplay, camera and HUD settings that belong to a player slot rather than a
## device. Values are validated by `PlayerRoster.set_slot_settings()`.
class SlotSettings extends RefCounted:
	var stability_assist := PlayerRoster.STABILITY_STANDARD
	var auto_accelerate := false
	var steering_smoothing := PlayerRoster.DEFAULT_STEERING_SMOOTHING
	var camera_mode := PlayerRoster.CAMERA_CHASE
	var fov_deg := PlayerRoster.DEFAULT_FOV_DEG
	var hud_scale := PlayerRoster.DEFAULT_HUD_SCALE

	## Settings from the six-field dictionary shape used by profiles and the
	## lobby handoff, or null when a field is missing, extra, mistyped or out
	## of range. Integer numbers are accepted because JSON has one number type.
	static func from_dictionary(p_value: Variant) -> SlotSettings:
		if not p_value is Dictionary or (p_value as Dictionary).size() != PlayerRoster.SETTINGS_KEYS.size():
			return null
		var value: Dictionary = p_value
		for key in PlayerRoster.SETTINGS_KEYS:
			if not value.has(key):
				return null
		if not value["stability_assist"] is String or not value["camera_mode"] is String or not value["auto_accelerate"] is bool:
			return null
		for key in ["steering_smoothing", "fov_deg", "hud_scale"]:
			if not (value[key] is float or value[key] is int):
				return null
		var settings := SlotSettings.new()
		settings.stability_assist = value["stability_assist"]
		settings.auto_accelerate = value["auto_accelerate"]
		settings.steering_smoothing = float(value["steering_smoothing"])
		settings.camera_mode = value["camera_mode"]
		settings.fov_deg = float(value["fov_deg"])
		settings.hud_scale = float(value["hud_scale"])
		return settings if PlayerRoster._settings_valid(settings) else null

	## Stable assist label for record identities: the stability level, plus
	## `+auto_accelerate` when that assist is on, plus the assist tuning
	## revision for anything but Standard (`strong.r1`,
	## `standard+auto_accelerate.r1`). Default settings give exactly
	## `standard`, the label every record used before slot assists applied.
	## Steering smoothing is an input ramp preference, not an assist, and is
	## deliberately absent.
	func assists_identity() -> String:
		var label := stability_assist + (PlayerRoster.AUTO_ACCELERATE_SUFFIX if auto_accelerate else "")
		if label == PlayerRoster.STABILITY_STANDARD:
			return label
		return label + PlayerRoster.ASSIST_REVISION_SEPARATOR + str(PlayerRoster.ASSIST_TUNING_REVISION)

	func copy() -> SlotSettings:
		var settings := SlotSettings.new()
		settings.stability_assist = stability_assist
		settings.auto_accelerate = auto_accelerate
		settings.steering_smoothing = steering_smoothing
		settings.camera_mode = camera_mode
		settings.fov_deg = fov_deg
		settings.hud_scale = hud_scale
		return settings

	func to_dictionary() -> Dictionary:
		return {
			"stability_assist": stability_assist,
			"auto_accelerate": auto_accelerate,
			"steering_smoothing": steering_smoothing,
			"camera_mode": camera_mode,
			"fov_deg": fov_deg,
			"hud_scale": hud_scale,
		}


# --- Slot state -------------------------------------------------------------


## One local player slot. `device == null` means the slot is free.
class Slot extends RefCounted:
	var index := -1
	var device: Device = null
	var ready := false
	var settings := SlotSettings.new()
	# Incremented on every occupant change; never decreases.
	var generation := 0

	func is_empty() -> bool:
		return device == null

	func to_dictionary() -> Dictionary:
		return {
			"index": index,
			"device": device.id() if device != null else "",
			"fingerprint": device.fingerprint() if device != null else {},
			"ready": ready,
			"settings": settings.to_dictionary(),
			"generation": generation,
		}


# --- Read-only views --------------------------------------------------------


func slot_count() -> int:
	return _slots.size()


func player_count() -> int:
	var count := 0
	for slot in _slots:
		if not slot.is_empty():
			count += 1
	return count


func free_slot_count() -> int:
	return slot_count() - player_count()


func is_slot_index_valid(p_index: int) -> bool:
	return p_index >= 0 and p_index < _slots.size()


## A copy of the device owning `p_index`, or null when the slot is free or
## invalid. Mutating the copy cannot change roster state.
func device_at(p_index: int) -> Device:
	if not is_slot_index_valid(p_index):
		return null
	var device := _slots[p_index].device
	return device.copy() if device != null else null


func is_ready(p_index: int) -> bool:
	if not is_slot_index_valid(p_index):
		return false
	return _slots[p_index].ready


## The slot whose owner has `p_device`'s routing key, or -1 when none does or
## the device is unknown. This is a routing lookup that ignores GUIDs; compare
## with `Device.matches()` against `device_at()` to detect a reused index.
func slot_index_for_device(p_device: Device) -> int:
	if p_device == null or not p_device.is_valid():
		return -1
	var identity := p_device.id()
	for slot in _slots:
		if slot.device != null and slot.device.id() == identity:
			return slot.index
	return -1


## A copy of the slot's settings, or null when the slot is free or invalid.
func slot_settings(p_index: int) -> SlotSettings:
	if not is_slot_index_valid(p_index) or _slots[p_index].is_empty():
		return null
	return _slots[p_index].settings.copy()


## Occupant-change counter for `p_index`, or -1 for an invalid slot.
func slot_generation(p_index: int) -> int:
	if not is_slot_index_valid(p_index):
		return -1
	return _slots[p_index].generation


## The host slot, or `NO_HOST` when the roster is empty.
func host_slot() -> int:
	return _host_slot


## True only when at least one slot is occupied and every occupied slot is
## ready. An empty roster is not all-ready.
func all_ready() -> bool:
	if player_count() == 0:
		return false
	for slot in _slots:
		if not slot.is_empty() and not slot.ready:
			return false
	return true


# --- Ownership mutations ----------------------------------------------------


## Join `p_device` into the lowest free slot, or into `p_slot` when it is not
## `SLOT_ANY`. Refuses an unknown device, a device that already owns a slot, a
## reused index whose owner has a different GUID, a full roster, an invalid slot
## or an occupied target slot.
func join(p_device: Device, p_slot: int = SLOT_ANY) -> Refusal:
	if p_device == null or not p_device.is_valid():
		return Refusal.UNKNOWN_DEVICE
	var owner_index := slot_index_for_device(p_device)
	if owner_index != -1:
		if _slots[owner_index].device.matches(p_device):
			return Refusal.DUPLICATE_DEVICE
		return Refusal.FINGERPRINT_MISMATCH
	if p_slot == SLOT_ANY:
		var free_index := _first_free_slot()
		if free_index == -1:
			return Refusal.ROSTER_FULL
		return _occupy(free_index, p_device)
	if not is_slot_index_valid(p_slot):
		return Refusal.INVALID_SLOT
	if not _slots[p_slot].is_empty():
		return Refusal.SLOT_OCCUPIED
	return _occupy(p_slot, p_device)


## Free the slot owned by `p_device`. The device's preference is preserved and
## the slot's settings reset to defaults. Refuses an unknown or unowned device
## and a reused index whose owner has a different GUID.
func leave(p_device: Device) -> Refusal:
	var refusal := _owner_refusal(p_device)
	if refusal != Refusal.NONE:
		return refusal
	return _clear_slot(slot_index_for_device(p_device))


## Free `p_index` directly. Refuses an invalid or already-empty slot.
func leave_slot(p_index: int) -> Refusal:
	if not is_slot_index_valid(p_index):
		return Refusal.INVALID_SLOT
	if _slots[p_index].is_empty():
		return Refusal.EMPTY_SLOT
	return _clear_slot(p_index)


## Move an owned device, with its slot settings and host status, to a free
## slot. Refuses an unknown or unowned device, a GUID mismatch, an invalid slot,
## and a target owned by a different device. Moving to the device's current
## slot is a successful no-op. A move clears the destination slot's ready state
## and leaves the source slot free with default settings.
func reassign(p_device: Device, p_slot: int) -> Refusal:
	var refusal := _owner_refusal(p_device)
	if refusal != Refusal.NONE:
		return refusal
	var from_index := slot_index_for_device(p_device)
	if not is_slot_index_valid(p_slot):
		return Refusal.INVALID_SLOT
	if p_slot == from_index:
		return Refusal.NONE
	if not _slots[p_slot].is_empty():
		return Refusal.DEVICE_ALREADY_OWNED
	var source := _slots[from_index]
	var target := _slots[p_slot]
	target.device = source.device
	target.settings = source.settings
	target.ready = false
	target.generation += 1
	source.device = null
	source.settings = SlotSettings.new()
	source.ready = false
	source.generation += 1
	if _host_slot == from_index:
		_host_slot = p_slot
	return Refusal.NONE


## Explicitly put `p_device` into occupied slot `p_index` in place of its
## current device. The slot keeps its settings, host status and position; its
## ready state resets. The replaced device keeps its stored preference and owns
## nothing afterwards. Refuses an unknown device, an invalid or empty slot, the
## slot's own current device (`DUPLICATE_DEVICE`), a device that owns another
## slot (`DEVICE_ALREADY_OWNED`), and a device whose routing key another slot
## owns with a different GUID (`FINGERPRINT_MISMATCH`). A controller presenting
## the target slot's own routing key with a different GUID is accepted: that is
## the reused-index replacement.
func replace_device(p_index: int, p_device: Device) -> Refusal:
	if p_device == null or not p_device.is_valid():
		return Refusal.UNKNOWN_DEVICE
	if not is_slot_index_valid(p_index):
		return Refusal.INVALID_SLOT
	var slot := _slots[p_index]
	if slot.is_empty():
		return Refusal.EMPTY_SLOT
	var owner_index := slot_index_for_device(p_device)
	if owner_index == p_index and slot.device.matches(p_device):
		return Refusal.DUPLICATE_DEVICE
	if owner_index != -1 and owner_index != p_index:
		if _slots[owner_index].device.matches(p_device):
			return Refusal.DEVICE_ALREADY_OWNED
		return Refusal.FINGERPRINT_MISMATCH
	slot.device = p_device.copy()
	slot.ready = false
	slot.generation += 1
	_ensure_default_preference(slot.device)
	return Refusal.NONE


## Hand hosting to occupied slot `p_index`. Transferring to the current host is
## a successful no-op. Refuses an invalid or empty slot.
func transfer_host(p_index: int) -> Refusal:
	if not is_slot_index_valid(p_index):
		return Refusal.INVALID_SLOT
	if _slots[p_index].is_empty():
		return Refusal.EMPTY_SLOT
	_host_slot = p_index
	return Refusal.NONE


# --- Ready state ------------------------------------------------------------


## Set one slot's ready flag. Refuses an invalid or empty slot.
func set_ready(p_index: int, p_ready: bool) -> Refusal:
	if not is_slot_index_valid(p_index):
		return Refusal.INVALID_SLOT
	var slot := _slots[p_index]
	if slot.is_empty():
		return Refusal.EMPTY_SLOT
	slot.ready = p_ready
	return Refusal.NONE


# --- Slot settings ----------------------------------------------------------


## Store a copy of `p_settings` for occupied slot `p_index`. Refuses an invalid
## or empty slot and null or invalid settings: an unknown stability level or
## camera mode, or a nonfinite or out-of-range smoothing, FOV or HUD scale. A
## refused call leaves the stored settings unchanged.
func set_slot_settings(p_index: int, p_settings: SlotSettings) -> Refusal:
	if not is_slot_index_valid(p_index):
		return Refusal.INVALID_SLOT
	if _slots[p_index].is_empty():
		return Refusal.EMPTY_SLOT
	if not _settings_valid(p_settings):
		return Refusal.INVALID_SETTINGS
	_slots[p_index].settings = p_settings.copy()
	return Refusal.NONE


# --- Preferences ------------------------------------------------------------


## Store `p_preference` for `p_device`. The device need not currently own a
## slot, so a preference can be set before a first join and survives a later
## leave. Refuses an unknown device, a reused index whose owning slot recorded a
## different GUID, a null preference, an unknown or out-of-range mapping id,
## and a deadzone outside [0, 1). A refused call leaves the stored preference
## unchanged.
func set_preference(
	p_device: Device,
	p_preference: ControlPreference
) -> Refusal:
	if p_device == null or not p_device.is_valid():
		return Refusal.UNKNOWN_DEVICE
	var owner_index := slot_index_for_device(p_device)
	if owner_index != -1 and not _slots[owner_index].device.matches(p_device):
		return Refusal.FINGERPRINT_MISMATCH
	if p_preference == null:
		return Refusal.INVALID_PREFERENCE
	var mapping_refusal := _mapping_refusal(p_preference.mapping_id)
	if mapping_refusal != Refusal.NONE:
		return mapping_refusal
	if not _is_finite(p_preference.deadzone):
		return Refusal.INVALID_DEADZONE
	if p_preference.deadzone < 0.0 or p_preference.deadzone >= 1.0:
		return Refusal.INVALID_DEADZONE
	_preferences[p_device.id()] = p_preference.copy()
	return Refusal.NONE


## The stored preference for `p_device`, or null when it has none. The returned
## object is a copy, so a caller cannot mutate roster state through it.
func preference_for(p_device: Device) -> ControlPreference:
	if p_device == null or not p_device.is_valid():
		return null
	var identity := p_device.id()
	if not _preferences.has(identity):
		return null
	return (_preferences[identity] as ControlPreference).copy()


# --- Serialization ----------------------------------------------------------


## A deterministic view of the roster. Preference keys are sorted so the
## dictionary does not depend on insertion order.
func snapshot() -> Dictionary:
	var slot_records: Array[Dictionary] = []
	for slot in _slots:
		slot_records.append(slot.to_dictionary())
	var preference_records := {}
	var identities: Array = _preferences.keys()
	identities.sort()
	for identity in identities:
		var preference: ControlPreference = _preferences[identity]
		preference_records[identity] = preference.to_dictionary()
	return {
		"schema": SNAPSHOT_SCHEMA,
		"slots": slot_records,
		"preferences": preference_records,
		"player_count": player_count(),
		"all_ready": all_ready(),
		"host_slot": _host_slot,
	}


# --- Internals --------------------------------------------------------------


## Refusal for an operation that names `p_device` as a slot owner: unknown,
## unowned and GUID-mismatched devices are refused.
func _owner_refusal(p_device: Device) -> Refusal:
	if p_device == null or not p_device.is_valid():
		return Refusal.UNKNOWN_DEVICE
	var index := slot_index_for_device(p_device)
	if index == -1:
		return Refusal.DEVICE_NOT_OWNED
	if not _slots[index].device.matches(p_device):
		return Refusal.FINGERPRINT_MISMATCH
	return Refusal.NONE


func _first_free_slot() -> int:
	for slot in _slots:
		if slot.is_empty():
			return slot.index
	return -1


func _first_occupied_slot() -> int:
	for slot in _slots:
		if not slot.is_empty():
			return slot.index
	return NO_HOST


func _occupy(p_index: int, p_device: Device) -> Refusal:
	var slot := _slots[p_index]
	slot.device = p_device.copy()
	slot.ready = false
	slot.settings = SlotSettings.new()
	slot.generation += 1
	_ensure_default_preference(slot.device)
	if _host_slot == NO_HOST:
		_host_slot = p_index
	return Refusal.NONE


func _clear_slot(p_index: int) -> Refusal:
	var slot := _slots[p_index]
	slot.device = null
	slot.ready = false
	slot.settings = SlotSettings.new()
	slot.generation += 1
	if _host_slot == p_index:
		_host_slot = _first_occupied_slot()
	return Refusal.NONE


func _ensure_default_preference(p_device: Device) -> void:
	var identity := p_device.id()
	if _preferences.has(identity):
		return
	var preference := ControlPreference.new()
	preference.mapping_id = p_device.default_mapping_id()
	preference.deadzone = DEFAULT_DEADZONE
	_preferences[identity] = preference


func _mapping_refusal(p_mapping_id: String) -> Refusal:
	if String(p_mapping_id) in BUILTIN_MAPPING_IDS:
		return Refusal.NONE
	if p_mapping_id.begins_with("remap_"):
		var suffix := p_mapping_id.substr("remap_".length())
		if suffix.is_valid_int():
			var index := suffix.to_int()
			if index < 0 or index >= MAX_REMAPS:
				return Refusal.OUT_OF_RANGE_REMAP
			return Refusal.NONE
		return Refusal.UNKNOWN_MAPPING
	return Refusal.UNKNOWN_MAPPING


static func _settings_valid(p_settings: SlotSettings) -> bool:
	if p_settings == null:
		return false
	if not (String(p_settings.stability_assist) in STABILITY_LEVELS):
		return false
	if not (String(p_settings.camera_mode) in CAMERA_MODES):
		return false
	if not _in_closed_range(p_settings.steering_smoothing, 0.0, 1.0):
		return false
	if not _in_closed_range(p_settings.fov_deg, MIN_FOV_DEG, MAX_FOV_DEG):
		return false
	return _in_closed_range(p_settings.hud_scale, MIN_HUD_SCALE, MAX_HUD_SCALE)


static func _in_closed_range(p_value: float, p_min: float, p_max: float) -> bool:
	return _is_finite(p_value) and p_value >= p_min and p_value <= p_max


static func _is_finite(value: float) -> bool:
	return not is_nan(value) and not is_inf(value)
