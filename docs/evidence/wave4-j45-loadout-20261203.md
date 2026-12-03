# Garage loadout rules

A StepFun 5 Preview worker implemented the isolated loadout rules from
`725aca7`. The coordinator corrected the initial brief's level count to
match GAME_DESIGN and the saved profile schema. There are two paid levels
at 800 and 1,600 credits per category. A full three-category upgrade costs
7,200 credits. The maximum engine effect is +6% acceleration and +3% top
speed. Both rules and fixtures reuse the established upgrade definition.

Purchase, equip and paint operations return checked profile candidates.
Equipping uses purchased levels and computes effects from stock each time.
Exhibition stock uses any catalog loaner without profile progression. Solo
stock uses an unlocked car with levels zero. The stock motor copy is
bit-equivalent. The present motor adapter explicitly refuses a loadout
whose full effects it cannot represent.

Pinned Godot passed 67 assertions and the deliberate failure exited 3.
The runner caught five mutations covering the engine coefficient, the second
price, partial motor application, paid paint and stacking. The original
three-level candidate failed the corrected profile, price and maximum-effect
checks. This slice leaves runtime upgrade application, event transactions
and the garage UI open.
