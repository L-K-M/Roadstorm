class_name PlayerRoster
extends RefCounted
## Pure, deterministic local-player roster for one to four players (M3.1 slice).
##
## This component owns device-to-player-slot ownership, per-device control
## preference and per-slot ready state for local play. It is the ownership and
## preference half of the input seam described by docs/TECHNICAL_DESIGN.md:139
## and PLAN.md M3.1; it performs no device discovery, no scene or UI wiring, no
## keyboard/gamepad event routing and no persistence beyond the lifetime of the
## roster instance. A future input router supplies real devices and saves
## preferences; this roster only decides what is legal and remembers it.
##
## Devices. `Device.keyboard()` is the single keyboard device. `Device.gamepad(i)`
## identifies gamepad `i`; gamepads are distinct devices. A device is known only
## when its kind is valid and its index is in range (keyboard index 0, gamepad
## index 0..`MAX_GAMEPADS` - 1). Anything else is refused as `UNKNOWN_DEVICE`.
##
## Slots and ownership. There are `MAX_PLAYERS` slots, indexed 0..3. A device
## owns at most one slot and a slot at most one device. `join()` places a device
## in the lowest free slot, or in a caller-selected free slot. `leave()` frees
## the device's slot. `reassign()` moves an owned device to another slot; a
## target occupied by a different device is refused as `DEVICE_ALREADY_OWNED`
## rather than stealing it. Joining and reassigning reset that slot's ready
## state. Leaving preserves the device's control preference.
##
## Preferences. Each device has at most one `ControlPreference`: a mapping id
## (`keyboard_wasd`, `keyboard_arrows`, `gamepad_default`, or `remap_<index>`
## with `0 <= index < MAX_REMAPS`) and a steering deadzone in [0, 1). Joining a
## device with no stored preference assigns the provisional per-kind default
## (keyboard `keyboard_wasd`, gamepad `gamepad_default`, deadzone
## `DEFAULT_DEADZONE`). Preferences survive leave and rejoin, and follow the
## device across reassignment. `set_preference()` validates the mapping and
## deadzone atomically and stores a copy.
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
## global state. The same operation sequence applied to two fresh instances
## produces identical `snapshot()` dictionaries, so a recorded operation log
## can be replayed exactly. `snapshot()` sorts preference keys so serialization
## does not depend on insertion order.
##
## Scope limits: no real device enumeration or hotplug, no scene/UI wiring, no
## keyboard/gamepad event routing, no save/load, no car selection, no assists,
## and no `OneSlotControls` integration. `OneSlotControls` is unchanged and
## remains the per-slot normalization seam. This is not M3.1 acceptance;
## rendering, real device discovery and the integrated menu flow are separate.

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
## Serialization tag for `snapshot()`.
const SNAPSHOT_SCHEMA := "roadstorm.player_roster.snapshot.v1"
## Sentinel for "join into the lowest free slot".
const SLOT_ANY := -1

## Stable refusal codes returned by every mutating method.
enum Refusal {
	NONE = 0,
	## No free slot: the roster already holds `MAX_PLAYERS` devices.
	ROSTER_FULL,
	## The device already owns a slot.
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
	## Reassignment target is owned by a different device; refusing to steal.
	DEVICE_ALREADY_OWNED,
	## The mapping id is neither built in nor a `remap_<index>` id.
	UNKNOWN_MAPPING,
	## The remap index is outside 0..`MAX_REMAPS` - 1.
	OUT_OF_RANGE_REMAP,
	## The deadzone is nonfinite or outside [0, 1).
	INVALID_DEADZONE,
	## The preference object itself is null.
	INVALID_PREFERENCE,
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
}

var _slots: Array[Slot] = []
var _preferences: Dictionary = {}


func _init() -> void:
	for index in range(MAX_PLAYERS):
		var slot := Slot.new()
		slot.index = index
		_slots.append(slot)


## Stable readable name for a refusal code.
static func refusal_name(p_refusal: int) -> String:
	return String(REFUSAL_NAMES.get(p_refusal, "unknown"))


# --- Device identity --------------------------------------------------------


## One physical local input device. Keyboard is a single device at index 0;
## gamepads are distinct devices at their own indices.
class Device extends RefCounted:
	## Device kinds. The keyboard is one device; each gamepad index is distinct.
	enum DeviceKind { KEYBOARD, GAMEPAD }

	var kind: DeviceKind
	# Defaults describe no known device; use the keyboard()/gamepad() factories.
	var index := -1

	static func keyboard() -> Device:
		var device := Device.new()
		device.kind = DeviceKind.KEYBOARD
		device.index = 0
		return device

	static func gamepad(p_index: int) -> Device:
		var device := Device.new()
		device.kind = DeviceKind.GAMEPAD
		device.index = p_index
		return device

	## True when this identity is in the roster's known-device universe.
	func is_valid() -> bool:
		match kind:
			DeviceKind.KEYBOARD:
				return index == 0
			DeviceKind.GAMEPAD:
				return index >= 0 and index < PlayerRoster.MAX_GAMEPADS
		return false

	## Stable identity key. Two devices with the same id are the same device.
	func id() -> String:
		match kind:
			DeviceKind.KEYBOARD:
				return "keyboard" if index == 0 else "keyboard:%d" % index
			DeviceKind.GAMEPAD:
				return "gamepad:%d" % index
		return "invalid"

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


# --- Slot state -------------------------------------------------------------


## One local player slot. `device == null` means the slot is free.
class Slot extends RefCounted:
	var index := -1
	var device: Device = null
	var ready := false

	func is_empty() -> bool:
		return device == null

	func to_dictionary() -> Dictionary:
		return {
			"index": index,
			"device": device.id() if device != null else "",
			"ready": ready,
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


## The device owning `p_index`, or null when the slot is free or invalid.
func device_at(p_index: int) -> Device:
	if not is_slot_index_valid(p_index):
		return null
	return _slots[p_index].device


func is_ready(p_index: int) -> bool:
	if not is_slot_index_valid(p_index):
		return false
	return _slots[p_index].ready


## The slot index owned by `p_device`, or -1 when it owns none or is unknown.
func slot_index_for_device(p_device: Device) -> int:
	if p_device == null or not p_device.is_valid():
		return -1
	var identity := p_device.id()
	for slot in _slots:
		if slot.device != null and slot.device.id() == identity:
			return slot.index
	return -1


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
## full roster, an invalid slot or an occupied target slot.
func join(p_device: Device, p_slot: int = SLOT_ANY) -> Refusal:
	if p_device == null or not p_device.is_valid():
		return Refusal.UNKNOWN_DEVICE
	if slot_index_for_device(p_device) != -1:
		return Refusal.DUPLICATE_DEVICE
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


## Free the slot owned by `p_device`. The device's preference is preserved.
func leave(p_device: Device) -> Refusal:
	if p_device == null or not p_device.is_valid():
		return Refusal.UNKNOWN_DEVICE
	var index := slot_index_for_device(p_device)
	if index == -1:
		return Refusal.DEVICE_NOT_OWNED
	return _clear_slot(index)


## Free `p_index` directly. Refuses an invalid or already-empty slot.
func leave_slot(p_index: int) -> Refusal:
	if not is_slot_index_valid(p_index):
		return Refusal.INVALID_SLOT
	if _slots[p_index].is_empty():
		return Refusal.EMPTY_SLOT
	return _clear_slot(p_index)


## Move an owned device to another slot. Refuses an unknown or unowned device,
## an invalid slot, and a target owned by a different device. Moving to the
## device's current slot is a successful no-op. A move clears the destination
## slot's ready state.
func reassign(p_device: Device, p_slot: int) -> Refusal:
	if p_device == null or not p_device.is_valid():
		return Refusal.UNKNOWN_DEVICE
	var from_index := slot_index_for_device(p_device)
	if from_index == -1:
		return Refusal.DEVICE_NOT_OWNED
	if not is_slot_index_valid(p_slot):
		return Refusal.INVALID_SLOT
	if p_slot == from_index:
		return Refusal.NONE
	if not _slots[p_slot].is_empty():
		return Refusal.DEVICE_ALREADY_OWNED
	_slots[p_slot].device = p_device
	_slots[p_slot].ready = false
	_slots[from_index].device = null
	_slots[from_index].ready = false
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


# --- Preferences ------------------------------------------------------------


## Store `p_preference` for `p_device`. The device need not currently own a
## slot, so a preference can be set before a first join and survives a later
## leave. Refuses an unknown device, a null preference, an unknown or
## out-of-range mapping id, and a deadzone outside [0, 1). A refused call
## leaves the stored preference unchanged.
func set_preference(
	p_device: Device,
	p_preference: ControlPreference
) -> Refusal:
	if p_device == null or not p_device.is_valid():
		return Refusal.UNKNOWN_DEVICE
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
	}


# --- Internals --------------------------------------------------------------


func _first_free_slot() -> int:
	for slot in _slots:
		if slot.is_empty():
			return slot.index
	return -1


func _occupy(p_index: int, p_device: Device) -> Refusal:
	var slot := _slots[p_index]
	slot.device = p_device
	slot.ready = false
	var identity := p_device.id()
	if not _preferences.has(identity):
		var preference := ControlPreference.new()
		preference.mapping_id = p_device.default_mapping_id()
		preference.deadzone = DEFAULT_DEADZONE
		_preferences[identity] = preference
	return Refusal.NONE


func _clear_slot(p_index: int) -> Refusal:
	var slot := _slots[p_index]
	slot.device = null
	slot.ready = false
	return Refusal.NONE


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


static func _is_finite(value: float) -> bool:
	return not is_nan(value) and not is_inf(value)
