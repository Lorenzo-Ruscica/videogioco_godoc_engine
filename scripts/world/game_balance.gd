class_name GameBalance
extends RefCounted

# --- Electrical Grid & Cables ---
const MAIN_GEN_WATTS: float = 2500.0
const OVERLOAD_GRACE_SEC: float = 2.8
const HUB_RELAY_WATTS: float = 120.0
const SUBSTATION_BASE_WATTS: float = 620.0
const SUBSTATION_VARIANT_STEP_WATTS: float = 50.0
const AUX_SECTOR_WATTS: float = 580.0
const COOLANT_RELAY_WATTS: float = 420.0
const MAIN_TURBINE_WATTS: float = 1100.0

const STARTER_CABLE_LENGTH: float = 17.0
const SECTOR_CABLE_LENGTH: float = 16.5
const HAZARD_CABLE_LENGTH: float = 13.0

# --- Gear, Stamina & Solo Defib ---
const FLASHLIGHT_MAX_SEC: float = 54.0
const FLASHLIGHT_START_RATIO: float = 0.80
const FLASHLIGHT_CRANK_RATE: float = 15.5
const SOLO_AUTO_DEFIB_CHARGES: int = 1
const SOLO_DEFIB_DELAY_SEC: float = 4.5

# Entity codes: 0=OMBRA, 1=MANGIACAVI, 2=PARASSITA
static func get_entity_spawn_plan(round_num: int, player_count: int) -> Array[int]:
	var plan: Array[int] = [0, 0, 1, 2] # Round 1 Solo baseline: 2 Ombra, 1 Mangiacavi, 1 Parassita
	if round_num >= 2 or player_count >= 2:
		plan.append(1) # 2nd Mangiacavi
	if round_num >= 3 or player_count >= 3:
		plan.append(0) # 3rd Ombra
	if round_num >= 4 and player_count >= 2:
		plan.append(2) # 2nd Parassita in deep co-op shifts
	return plan


static func get_round_speed_multiplier(round_num: int) -> float:
	return clampf(1.0 + float(maxi(round_num - 1, 0)) * 0.055, 1.0, 1.24)


static func get_extraction_duration(round_num: int) -> float:
	return maxf(78.0, 95.0 - float(maxi(round_num - 1, 0)) * 3.5)


static func get_frenzy_reinforcements(player_count: int) -> int:
	if player_count <= 1:
		return 1
	if player_count <= 3:
		return 2
	return 3
