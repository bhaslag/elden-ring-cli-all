// SPDX-License-Identifier: GPL-3.0-or-later
package main

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:reflect"
import "core:strings"
import "core:terminal"

EntityHandle :: distinct int

Ref :: union {
	EntityHandle,
	string,
}

SpoilerTier :: enum {
	Basic,
	Lore,
	LateGame,
}

WeaponClass :: enum {
	Axe,
	Backhand_Blade,
	Ballista,
	Beast_Claw,
	Bow,
	Claw,
	Colossal_Sword,
	Colossal_Weapon,
	Crossbow,
	Curved_Greatsword,
	Curved_Sword,
	Dagger,
	Fist,
	Flail,
	Glintstone_Staff,
	Great_Hammer,
	Great_Katana,
	Great_Spear,
	Greataxe,
	Greatbow,
	Greatshield,
	Greatsword,
	Halberd,
	Hammer,
	Hand_to_Hand,
	Heavy_Thrusting_Sword,
	Katana,
	Light_Bow,
	Light_Greatsword,
	Medium_Shield,
	Perfume_Bottle,
	Reaper,
	Sacred_Seal,
	Small_Shield,
	Spear,
	Straight_Sword,
	Throwing_Blade,
	Thrusting_Shield,
	Thrusting_Sword,
	Torch,
	Twinblade,
	Whip,
}

AttackType :: enum {
	Standard,
	Strike,
	Slash,
	Pierce,
}

// A weapon can deal several damage types ("Standard/Pierce"); the empty set
// means no physical damage.
AttackTypes :: bit_set[AttackType]

ArmorSlot :: enum {
	Head,
	Chest,
	Arms,
	Legs,
}

ItemCategory :: enum {
	Key_Item,
	Tool,
	Talisman,
	Incantation,
	Sorcery,
	Crafting_Material,
	Bolstering_Material,
	Ash_of_War,
	Spirit_Ashes,
	Ammo,
}

RelationKind :: enum {
	Ancestors,
	Affiliation,
	Allegiance,
	Relatives,
	Children,
	Parents,
	Siblings,
	Successors,
	Predecessors,
	Descendants,
	Partners,
}

LocationData :: struct {
	region:            Ref,
	sub_regions:       []Ref,
	graces:            []string,
	is_legacy_dungeon: bool,
	is_optional:       bool,
	map_fragment:      string,
	bosses:            []Ref,
	npcs:              []Ref,
	notable_loot:      []Ref,
}

WeaponData :: struct {
	class:           WeaponClass,
	attack_type:     AttackTypes,
	weight:          f32,
	attack:          Attack,
	guard:           Guard,
	scaling:         Scaling,
	requirements:    Requirements,
	skill:           string,
	passive_effects: []string,
}

Section :: struct {
	heading: string,
	tier:    SpoilerTier,
	body:    string,
}

Entity :: struct {
	id:          string,
	name:        string,
	description: string,
	sections:    []Section,
	found_at:    []Ref,
	variant:     Variant,
	aliases:     []string,
}

Attack :: struct {
	physical, magic, fire, lightning, holy, critical: int,
}

Guard :: struct {
	physical_guarded,
	magic_guarded,
	fire_guarded,
	lightning_guarded,
	holy_guarded,
	guard_boost: f32,
}

Scaling :: struct {
	str, dex, int_scale, fai, arc: Grade,
}

Grade :: enum {
	None,
	S,
	A,
	B,
	C,
	D,
	E,
}

Requirements :: struct {
	str, dex, int_req, fai, arc: int,
}

DefenseType :: struct {
	physical, magic, fire, lightning, holy: f32,
}

ResistanceType :: struct {
	immunity, robustness, focus, vitality, poise: int,
	slash, strike, pierce:                        f32,
}

ArmorData :: struct {
	slot:            ArmorSlot,
	weight:          f32,
	defense:         DefenseType,
	resistance:      ResistanceType,
	has_altered:     bool,
	passive_effects: []string,
}

ItemData :: struct {
	category:              ItemCategory,
	effect:                string,
	fp_cost:               int,
	slots_used:            int,
	spell_reqs:            Requirements,
	weight:                f32,
	required_items:        []Ref,
	buy_price, sell_price: int,
	buy_currency:          string, // what buy_price is paid in when not runes: "Dragon Heart"
}

Resistances :: struct {
	res_standard,
	res_slash,
	res_strike,
	res_pierce,
	res_magic,
	res_fire,
	res_lightning,
	res_holy,
	res_poison,
	res_rot,
	res_frost,
	res_bleed,
	res_sleep,
	res_madness,
	res_death: int,
}

Combat :: struct {
	hp:          int,
	poise:       int,
	resistances: Resistances,
	weaknesses:  []string,
	phases:      int,
	moveset:     []string,
	drops:       []Ref,
	runes:       int,
}

Quest :: struct {
	questline: []string,
	shop:      []Ref,
}

CharacterData :: struct {
	title:                             string,
	aka:                               []string,
	role:                              string,
	race, affiliation, classification: string,
	voice:                             string,
	relations:                         RelationType,
	combat_facet:                      Maybe(Combat),
	quest_facet:                       Maybe(Quest),
	is_boss:                           bool, // separates bosses from regular enemies; both have combat_facet
}

RelationType :: struct {
	tier: SpoilerTier,
	kind: [RelationKind][]Ref,
}

Variant :: union {
	ArmorData,
	LocationData,
	WeaponData,
	ItemData,
	CharacterData,
}

// Exit codes: 0 found (or --help), 1 nothing found, 2 bad usage.
USAGE :: `Usage: eldr [options] <name>

Look up anything in Elden Ring: bosses, weapons, armor, items, places, lore.
Case and punctuation don't matter: "malenias armor" finds Malenia's Armor.

Run eldr with no name to search as you type.

Options:
  -s, --spoilers     Show lore and story sections (hidden by default)
  -h, --help         Show this help
  --complete WORD    Print the names starting with WORD (for shell completion)

Game data from the Elden Ring Wiki (eldenring.fandom.com), by its authors,
under CC BY-SA 3.0; sources in data/SOURCES.txt. eldr itself is free
software under the GNU GPL version 3 or later, with no warranty.
`

main :: proc() {
	args := command_line() // platform_posix.odin / platform_windows.odin
	eldr_file := #load("../data/entities.json")
	json_data, err := json.parse(eldr_file, parse_integers = true)

	if err != .None {
		fmt.eprintln("Failed to parse the json file.")
		fmt.eprintln("Error:", err)
	}

	defer json.destroy_value(json_data)

	root := json_data

	json_array, array_ok := root.(json.Array)

	if !array_ok {
		fmt.println("JSON is not an array. Assuming bad data.")
		os.exit(1)
	}

	entities: [dynamic]Entity
	defer delete(entities)

	for obj, position in json_array {
		obj, obj_ok := obj.(json.Object)

		if !obj_ok {
			fmt.println("JSON element is not an object. Assuming bad data.")
			os.exit(1)
		}

		id := unpack_required_string(obj, "id", fmt.tprintf("entity #%d", position))

		// not freed here: the Entity appended below keeps a slice of it
		sections: [dynamic]Section

		sections_ok := "sections" in obj
		if sections_ok {
			obj_sections, sections_is_json_obj_ok := obj["sections"].(json.Array)
			if !sections_is_json_obj_ok {
				fmt.println("Sections is not an object. Assuming bad data.")
				os.exit(1)
			}


			for obj_section in obj_sections {
				obj_section, obj_section_ok := obj_section.(json.Object)
				if !obj_section_ok {
					fmt.println("Section value is not a JSON object. Assuming bad data")
					os.exit(1)
				}

				what_tier := unpack_tier(obj_section, "tier", id)

				section := Section {
					unpack_required_string(obj_section, "heading", id),
					what_tier,
					unpack_required_string(obj_section, "body", id),
				}

				append(&sections, section)
			}
		}

		found_at: [dynamic]Ref
		found_at_ok := "found_at" in obj
		if found_at_ok {
			obj_found_at_values, found_at_is_json_obj_ok := obj["found_at"].(json.Array)
			if !found_at_is_json_obj_ok {
				fmt.println("found_at is not an object. Assuming bad data.")
				os.exit(1)
			}

			for found_at_value in obj_found_at_values {
				found_at_value, found_at_value_ok := found_at_value.(json.String)

				if !found_at_value_ok {
					fmt.println("found_at value is not a string. Assuming bad data")
					os.exit(1)
				}

				found_where: Ref
				found_where = found_at_value
				append(&found_at, found_where)
			}
		}

		variant: Variant
		// a null variant is a lore page: keep the entity, leave variant nil
		variant_ok := "variant" in obj
		_, variant_is_null := obj["variant"].(json.Null)
		if variant_ok && !variant_is_null {
			obj_variant_values, obj_variant_values_is_json_obj_ok := obj["variant"].(json.Object)
			if !obj_variant_values_is_json_obj_ok {
				fmt.println("variant is not an object. Assuming bad data.")
				os.exit(1)
			}

			variant_kind_value, variant_kind_ok := obj_variant_values["kind"]
			if !variant_kind_ok {
				fmt.println("variant_kind is not there. Assuming bad data.")
				os.exit(1)
			}

			variant_kind, variant_kind_is_string := variant_kind_value.(json.String)
			if !variant_kind_is_string {
				fmt.printf("%v: variant kind is %v, not a string. Fix it.\n", id, variant_kind_value)
				os.exit(1)
			}

			switch variant_kind {
			case "Armor":
				slot: ArmorSlot
				slot_exists := "slot" in obj_variant_values
				if slot_exists {
					slot_value, slot_value_is_string := obj_variant_values["slot"].(json.String)
					if !slot_value_is_string {
						fmt.println("slot_value is not a string. Assuming bad data. Fix it.")
						os.exit(1)
					}

					e_slot, e_slot_ok := reflect.enum_from_name(ArmorSlot, slot_value)
					if !e_slot_ok {
						fmt.printf("%v: unknown armor slot %q. Fix it.\n", id, slot_value)
						os.exit(1)
					}

					slot = e_slot
				}

				weight: f32
				weight_exists := "weight" in obj_variant_values
				if weight_exists {
					weight_value, weight_is_f64 := obj_variant_values["weight"].(json.Float)
					if !weight_is_f64 {
						fmt.println("weight_value is not f64. Fix it.")
						os.exit(1)
					}

					weight = f32(weight_value)
				}

				defense: DefenseType
				defense_exists := "defense" in obj_variant_values
				if defense_exists {
					defense_object, _ := unpack(
						obj_variant_values["defense"],
						json.Object,
					)

					for key in defense_object {
						d_val, _ := unpack(defense_object[key], json.Float)

						if key == "physical" {
							defense.physical = f32(d_val)
						}

						if key == "magic" {
							defense.magic = f32(d_val)
						}

						if key == "fire" {
							defense.fire = f32(d_val)
						}

						if key == "lightning" {
							defense.lightning = f32(d_val)
						}

						if key == "holy" {
							defense.holy = f32(d_val)
						}
					}
				}

				resistance: ResistanceType
				res_exists := "resistance" in obj_variant_values

				if res_exists {
					res_obj, _ := unpack(obj_variant_values["resistance"], json.Object)

					for key in res_obj {
						if key == "slash" {
							resistance.slash = unpack_f32(res_obj, "slash")
						}

						if key == "strike" {
							resistance.strike = unpack_f32(res_obj, "strike")
						}

						if key == "pierce" {
							resistance.pierce = unpack_f32(res_obj, "pierce")
						}

						if key == "immunity" {
							resistance.immunity = unpack_int(res_obj, "immunity")
						}

						if key == "robustness" {
							resistance.robustness = unpack_int(res_obj, "robustness")
						}

						if key == "focus" {
							resistance.focus = unpack_int(res_obj, "focus")
						}

						if key == "vitality" {
							resistance.vitality = unpack_int(res_obj, "vitality")
						}

						if key == "poise" {
							resistance.poise = unpack_int(res_obj, "poise")
						}
					}
				}

				has_altered: bool
				has_alt := "has_altered" in obj_variant_values
				if has_alt {
					has_altered = has_alt
				}

				passive_effects: [dynamic]string
				passive_effects = unpack_string_array(obj_variant_values, "passive_effects")

				variant = ArmorData {
					slot,
					weight,
					defense,
					resistance,
					has_altered,
					passive_effects[:],
				}

			case "Location":
				region: Ref
				region_is_ok := "region" in obj_variant_values
				if region_is_ok {
					region_value, region_value_ok := obj_variant_values["region"].(json.String)
					if !region_value_ok {
						fmt.println("region_value is not a string. Assuming bad data")
					}

					region = region_value
				}

				sub_regions: []Ref
				sub_regions = unpack_ref_array(obj_variant_values, "sub_regions")

				graces: [dynamic]string
				graces = unpack_string_array(obj_variant_values, "graces")

				is_legacy_dungeon, is_optional: bool
				legacy_dung := "is_legacy_dungeon" in obj_variant_values
				if legacy_dung {
					is_legacy_dungeon = legacy_dung
				}

				dung_optional := "is_optional" in obj_variant_values
				if dung_optional {
					is_optional = dung_optional
				}

				map_fragment: string
				frag_ok := "map_fragment" in obj_variant_values
				if frag_ok {
					obj_frag_value, obj_frag_value_ok := obj_variant_values["map_fragment"].(json.String)

					if !obj_frag_value_ok {
						fmt.println("Map fragment value is not a string. Assuming bad data")
						os.exit(1)
					}

					map_fragment = obj_frag_value
				}

				bosses: []Ref
				bosses = unpack_ref_array(obj_variant_values, "bosses")

				npcs: []Ref
				npcs = unpack_ref_array(obj_variant_values, "npcs")

				notable_loot: []Ref
				notable_loot = unpack_ref_array(obj_variant_values, "notable_loot")

				variant = LocationData {
					region,
					sub_regions[:],
					graces[:],
					is_legacy_dungeon,
					is_optional,
					map_fragment,
					bosses[:],
					npcs[:],
					notable_loot[:],
				}

			case "Weapon":
				class: WeaponClass
				class_exists := "weapon_class" in obj_variant_values
				if class_exists {
					wep_val, _ := unpack(obj_variant_values["weapon_class"], string)
					wep_enum_name := to_enum_name(wep_val)
					defer delete(wep_enum_name)

					e_wep_class, e_wep_class_ok := reflect.enum_from_name(WeaponClass, wep_enum_name)
					if !e_wep_class_ok {
						fmt.printf("unknown weapon class %q. Fix it.\n", wep_val)
						os.exit(1)
					}

					class = e_wep_class
				}

				attack_type: AttackTypes
				attack_t_exists := "attack_type" in obj_variant_values
				if attack_t_exists {
					attack_t_val, _ := unpack(obj_variant_values["attack_type"], string)

					// "None" leaves the set empty
					if attack_t_val != "None" {
						remaining := attack_t_val
						for part in strings.split_iterator(&remaining, "/") {
							e_attack_t, e_attack_t_ok := reflect.enum_from_name(AttackType, part)
							if !e_attack_t_ok {
								fmt.printf("unknown attack type %q in %q. Fix it.\n", part, attack_t_val)
								os.exit(1)
							}
							attack_type += {e_attack_t}
						}
					}
				}

				weight: f32
				weight_exists := "weight" in obj_variant_values
				if weight_exists {
					weight_val, _ := unpack(obj_variant_values["weight"], json.Float)
					weight = f32(weight_val)
				}

				attack: Attack
				attack_exists := "attack" in obj_variant_values
				if attack_exists {
					attack_obj, _ := unpack(obj_variant_values["attack"], json.Object)

					for key in attack_obj {
						if key == "physical" {
							attack.physical = unpack_int(attack_obj, "physical")
						}

						if key == "magic" {
							attack.magic = unpack_int(attack_obj, "magic")
						}

						if key == "fire" {
							attack.fire = unpack_int(attack_obj, "fire")
						}

						if key == "lightning" {
							attack.lightning = unpack_int(attack_obj, "lightning")
						}

						if key == "holy" {
							attack.holy = unpack_int(attack_obj, "holy")
						}

						if key == "critical" {
							attack.critical = unpack_int(attack_obj, "critical")
						}
					}
				}

				guard: Guard
				guard_exists := "guard" in obj_variant_values
				if guard_exists {
					guard_obj, _ := unpack(obj_variant_values["guard"], json.Object)

					for key, value in guard_obj {
						guard_val, _ := unpack(value, json.Float)

						if key == "physical" {
							guard.physical_guarded = f32(guard_val)
						}

						if key == "magic" {
							guard.magic_guarded = f32(guard_val)
						}

						if key == "fire" {
							guard.fire_guarded = f32(guard_val)
						}

						if key == "lightning" {
							guard.lightning_guarded = f32(guard_val)
						}

						if key == "holy" {
							guard.holy_guarded = f32(guard_val)
						}

						if key == "boost" {
							guard.guard_boost = f32(guard_val)
						}
					}
				}

				scaling: Scaling
				scaling_exists := "scaling" in obj_variant_values

				if scaling_exists {
					scaling_obj, _ := unpack(obj_variant_values["scaling"], json.Object)
					for key, value in scaling_obj {
						scaling_val, _ := unpack(value, string)

						grade: Grade // "-" (no scaling) stays Grade.None
						if scaling_val != "-" {
							e_grade, grade_ok := reflect.enum_from_name(Grade, scaling_val)
							if !grade_ok {
								fmt.printf("unknown scaling grade %q. Fix it.\n", scaling_val)
								os.exit(1)
							}
							grade = e_grade
						}

						if key == "str" {
							scaling.str = grade
						}

						if key == "dex" {
							scaling.dex = grade
						}

						if key == "int" {
							scaling.int_scale = grade
						}

						if key == "fai" {
							scaling.fai = grade
						}

						if key == "arc" {
							scaling.arc = grade
						}
					}
				}

				requirements: Requirements
				req_exists := "requirements" in obj_variant_values

				if req_exists {
					req_obj, _ := unpack(obj_variant_values["requirements"], json.Object)

					for key in req_obj {
						if key == "str" {
							requirements.str = unpack_int(req_obj, "str")
						}

						if key == "dex" {
							requirements.dex = unpack_int(req_obj, "dex")
						}

						if key == "int" {
							requirements.int_req = unpack_int(req_obj, "int")
						}

						if key == "fai" {
							requirements.fai = unpack_int(req_obj, "fai")
						}

						if key == "arc" {
							requirements.arc = unpack_int(req_obj, "arc")
						}
					}
				}

				skill: string
				skill_exists := "skill" in obj_variant_values

				if skill_exists {
					skill_val, _ := unpack(obj_variant_values["skill"], json.String)
					skill = skill_val
				}

				passive_effects: [dynamic]string
				passive_effects = unpack_string_array(obj_variant_values, "passive_effects")

				variant = WeaponData {
					class,
					attack_type,
					weight,
					attack,
					guard,
					scaling,
					requirements,
					skill,
					passive_effects[:],
				}

			case "Item":
				category: ItemCategory
				cat_exists := "category" in obj_variant_values
				if cat_exists {
					cat_val, _ := unpack(obj_variant_values["category"], string)
					cat_enum_name := to_enum_name(cat_val)
					defer delete(cat_enum_name)

					e_cat, e_cat_ok := reflect.enum_from_name(ItemCategory, cat_enum_name)
					if !e_cat_ok {
						fmt.printf("unknown item category %q. Fix it.\n", cat_val)
						os.exit(1)
					}

					category = e_cat
				}

				effect: string
				effect_exists := "effect" in obj_variant_values

				if effect_exists {
					eff_val, _ := unpack(obj_variant_values["effect"], json.String)
					effect = eff_val
				}

				fp_cost, slots_used: int

				fp_cost = unpack_int(obj_variant_values, "fp_cost")
				slots_used = unpack_int(obj_variant_values, "slots_used")

				spell_reqs: Requirements
				spell_r_exists := "spell_reqs" in obj_variant_values

				if spell_r_exists {
					spell_r_obj, _ := unpack(obj_variant_values["spell_reqs"], json.Object)

					for key in spell_r_obj {
						if key == "str" {
							spell_reqs.str = unpack_int(spell_r_obj, "str")
						}

						if key == "dex" {
							spell_reqs.dex = unpack_int(spell_r_obj, "dex")
						}

						if key == "int" {
							spell_reqs.int_req = unpack_int(spell_r_obj, "int")
						}

						if key == "fai" {
							spell_reqs.fai = unpack_int(spell_r_obj, "fai")
						}

						if key == "arc" {
							spell_reqs.arc = unpack_int(spell_r_obj, "arc")
						}
					}
				}

				weight: f32
				weight_exists := "weight" in obj_variant_values

				if weight_exists {
					weight_val, _ := unpack(obj_variant_values["weight"], json.Float)
					weight = f32(weight_val)
				}

				required_items: []Ref
				required_items = unpack_ref_array(obj_variant_values, "required_items")

				buy_price, sell_price: int
				price_exists := "buy_price" in obj_variant_values
				sell_exists := "sell_price" in obj_variant_values

				if price_exists {
					price_val, _ := unpack(obj_variant_values["buy_price"], json.Integer)
					buy_price = int(price_val)
				}

				if sell_exists {
					sell_val, _ := unpack(obj_variant_values["sell_price"], json.Integer)
					sell_price = int(sell_val)
				}

				buy_currency := unpack_string(obj_variant_values, "buy_currency")

				variant = ItemData {
					category,
					effect,
					fp_cost,
					slots_used,
					spell_reqs,
					weight,
					required_items,
					buy_price,
					sell_price,
					buy_currency,
				}

			case "Character":
				title, role, race, affiliation, classification, voice: string

				title = unpack_string(obj_variant_values, "title")

				role = unpack_string(obj_variant_values, "role")

				race = unpack_string(obj_variant_values, "race")

				affiliation = unpack_string(obj_variant_values, "affiliation")

				classification = unpack_string(obj_variant_values, "classification")

				voice = unpack_string(obj_variant_values, "voice")

				aka: [dynamic]string
				aka = unpack_string_array(obj_variant_values, "aka")

				relations: RelationType
				rel_exists := "relations" in obj_variant_values

				if rel_exists {
					relations_obj, _ := unpack(obj_variant_values["relations"], json.Object)

					for key in relations_obj {
						if key == "tier" {
							relations.tier = unpack_tier(relations_obj, "tier", id)
						} else {
							upper_case_key := strings.to_pascal_case(key)
							defer delete(upper_case_key)
							rel_type, rel_type_ok := reflect.enum_from_name(
								RelationKind,
								upper_case_key,
							)

							if !rel_type_ok {
								fmt.printf("%v: unknown relation kind %q. Fix it.\n", id, key)
								os.exit(1)
							}

							relations.kind[rel_type] = unpack_ref_array(relations_obj, key)
						}
					}
				}

				// nil unless the JSON has a combat block: facet presence = can be fought
				combat_facet: Maybe(Combat)
				combat_exists := "combat" in obj_variant_values
				if combat_exists {
					combat_obj, _ := unpack(obj_variant_values["combat"], json.Object)

					hp, poise, phases, runes: int
					hp = unpack_int(combat_obj, "hp")

					poise = unpack_int(combat_obj, "poise")

					phases = unpack_int(combat_obj, "phases")

					runes = unpack_int(combat_obj, "runes")

					resistances: Resistances
					res_exists := "resistances" in combat_obj

					if res_exists {
						res_object, res_object_ok := unpack(combat_obj["resistances"], json.Object)

						if res_object_ok {
							res_standard, res_slash, res_strike, res_pierce, res_magic, res_fire, res_lightning, res_holy, res_poison, res_rot, res_frost, res_bleed, res_sleep, res_madness, res_death: int

							for key in res_object {
								switch key {
								case "standard":
									res_standard = unpack_int(res_object, key)
								case "slash":
									res_slash = unpack_int(res_object, key)
								case "strike":
									res_strike = unpack_int(res_object, key)
								case "pierce":
									res_pierce = unpack_int(res_object, key)
								case "magic":
									res_magic = unpack_int(res_object, key)
								case "fire":
									res_fire = unpack_int(res_object, key)
								case "lightning":
									res_lightning = unpack_int(res_object, key)
								case "holy":
									res_holy = unpack_int(res_object, key)
								case "poison":
									res_poison = unpack_int(res_object, key)
								case "rot":
									res_rot = unpack_int(res_object, key)
								case "frost":
									res_frost = unpack_int(res_object, key)
								case "bleed":
									res_bleed = unpack_int(res_object, key)
								case "sleep":
									res_sleep = unpack_int(res_object, key)
								case "madness":
									res_madness = unpack_int(res_object, key)
								case "death":
									res_death = unpack_int(res_object, key)
								}
							}

							resistances = Resistances {
								res_standard,
								res_slash,
								res_strike,
								res_pierce,
								res_magic,
								res_fire,
								res_lightning,
								res_holy,
								res_poison,
								res_rot,
								res_frost,
								res_bleed,
								res_sleep,
								res_madness,
								res_death,
							}
						}
					}

					weaknesses: [dynamic]string
					weaknesses = unpack_string_array(combat_obj, "weaknesses")

					moveset: [dynamic]string
					moveset = unpack_string_array(combat_obj, "moveset")

					drops: []Ref
					drops = unpack_ref_array(combat_obj, "drops")

					combat_facet = Combat {
						hp,
						poise,
						resistances,
						weaknesses[:],
						phases,
						moveset[:],
						drops,
						runes,
					}
				}

				// nil unless the JSON has a quest block
				quest_facet: Maybe(Quest)

				quest_exists := "quest" in obj_variant_values

				if quest_exists {
					quest_obj, _ := unpack(obj_variant_values["quest"], json.Object)

					// both helpers return empty when the key is absent
					questline := unpack_string_array(quest_obj, "questline")
					quest_facet = Quest {
						questline = questline[:],
						shop      = unpack_ref_array(quest_obj, "shop"),
					}
				}
				is_boss := unpack_required_bool(obj_variant_values, "is_boss", id)

				variant = CharacterData {
					title,
					aka[:],
					role,
					race,
					affiliation,
					classification,
					voice,
					relations,
					combat_facet,
					quest_facet,
					is_boss,
				}
			case:
				fmt.printf("%v: unknown variant kind %q. Fix it.\n", id, variant_kind)
				os.exit(1)
			}
		}

		aliases: [dynamic]string
		aliases = unpack_string_array(obj, "aliases")

		eldr_entity := Entity {
			id,
			unpack_required_string(obj, "name", id),
			unpack_required_string(obj, "description", id),
			sections[:],
			found_at[:],
			variant,
			aliases[:],
		}

		append(&entities, eldr_entity)
	}


	// second pass: reference strings that name an entity become handles
	id_index := build_id_index(entities[:])
	defer delete(id_index)
	resolve_refs(entities[:], id_index)

	// flags start with "-"; every other argument is part of the query
	max_tier := SpoilerTier.Basic
	query_words: [dynamic]string
	defer delete(query_words)
	for arg, i in args[1:] {
		switch arg {
		case "--complete":
			// used by the shell completion scripts: everything after it is
			// the word being completed, even if it starts with "-"
			word := strings.join(args[i + 2:], " ", context.temp_allocator)
			print_completions(entities[:], word)
			os.exit(0)
		case "--spoilers", "-s":
			max_tier = .LateGame // show every tier
		case "--help", "-h":
			fmt.print(USAGE)
			os.exit(0)
		case:
			if strings.has_prefix(arg, "-") {
				fmt.eprintf("Unknown option %q.\n\n%s", arg, USAGE)
				os.exit(2)
			}
			append(&query_words, arg)
		}
	}

	exit_code := 0 // set below; exiting early would skip the deferred cleanup
	if len(query_words) > 0 {
		joined := strings.join(query_words[:], " ")
		defer delete(joined)
		query := strings.trim_space(joined) // "Malenia, " from a half-finished Tab

		answer := -1 // index of the matched entity
		str_build := strings.builder_make()
		defer strings.builder_destroy(&str_build)

		for entity, i in entities {
			if strings.equal_fold(query, entity.name) {
				answer = i
				break
			}
		}

		// an alias finds the entity too
		if answer == -1 {
			alias_search: for entity, i in entities {
				for alias in entity.aliases {
					if strings.equal_fold(alias, query) {
						answer = i
						break alias_search
					}
				}
			}
		}

		// the same, ignoring punctuation: "O, Flame" finds "O, Flame!"
		index := build_search_index(entities[:])
		defer destroy_search_index(index)
		if answer == -1 {
			answer, _ = find_loose(entities[:], index, query)
		}

		if answer == -1 {
			// the best matches, ranked the same way as the picker
			suggestions := rank_matches(entities[:], index, query, SUGGESTIONS)
			if len(suggestions) > 0 {
				strings.write_string(&str_build, "No results. Did you mean:")
				for i in suggestions {
					strings.write_string(&str_build, "\n")
					strings.write_string(&str_build, entities[i].name)
				}
				fmt.eprintln(strings.to_string(str_build))
			} else {
				fmt.eprintln("No results")
			}
			exit_code = 1
		} else {
			print_card(entities[:], entities[answer], max_tier)
		}
	} else if terminal.is_terminal(os.stdin) && terminal.is_terminal(os.stdout) {
		// no name in a terminal: search as you type
		chosen, result := run_picker(entities[:])
		switch result {
		case .Chosen:
			print_card(entities[:], entities[chosen], max_tier)
		case .Cancelled:
			exit_code = 1
		case .Interrupted:
			exit_code = 130 // the shell convention for Ctrl-C
		}
	} else {
		fmt.eprint(USAGE)
		exit_code = 2
	}

	if exit_code != 0 {
		os.exit(exit_code)
	}
}
