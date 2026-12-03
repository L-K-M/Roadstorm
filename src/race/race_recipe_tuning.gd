extends RefCounted
## Converts validated handling fields into a stock motor tuning.

const Motor = preload("res://src/simulation/arcade_motor.gd")


static func from_handling(handling: HandlingDefinition) -> Motor.MotorTuning:
	var tuning := Motor.MotorTuning.new()
	var fields := handling.to_motor_tuning_fields()
	for point: HandlingDefinition.AccelerationPoint in fields["acceleration_curve"]:
		tuning.acceleration_curve.append(Motor.SpeedAccelerationPoint.make(
			point.speed_m_s, point.acceleration_m_s2
		))
	fields.erase("acceleration_curve")
	for field: String in fields:
		tuning.set(field, fields[field])
	return tuning if tuning.is_valid() else null
