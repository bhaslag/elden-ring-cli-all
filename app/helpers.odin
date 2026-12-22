// SPDX-License-Identifier: GPL-3.0-or-later
package main

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:reflect"
import "core:strings"


unpack :: proc(j: json.Value, $T: typeid) -> (T, bool) {
	value, ok := j.(T)
	if !ok {
		fmt.printf(
			"%v is not %v, it is %v. Fix it.",
			j,
			typeid_of(T),
			reflect.union_variant_typeid(j),
		)
		os.exit(1)
	}
	return value, ok
}

unpack_string_array :: proc(obj: json.Object, key: string) -> [dynamic]string {
	array_of_strings: [dynamic]string
	key_ok := key in obj
	if key_ok {
		values, _ := unpack(obj[key], json.Array)

		for value in values {
			value, _ := unpack(value, json.String)

			string_value: string
			string_value = value
			append(&array_of_strings, string_value)
		}
	}

	return array_of_strings
}

unpack_ref_array :: proc(obj: json.Object, key: string) -> []Ref {
	strings: [dynamic]string
	strings = unpack_string_array(obj, key)
	array_of_refs := make([]Ref, len(strings))

	for string, index in strings {
		ref: Ref
		ref = string
		array_of_refs[index] = ref
	}

	return array_of_refs
}

unpack_string :: proc(obj: json.Object, key: string) -> string {
	val: string
	key_ok := key in obj

	if key_ok {
		value, _ := unpack(obj[key], json.String)
		val = value
	}

	return val
}

unpack_int :: proc(obj: json.Object, key: string) -> int {
	val: int
	key_ok := key in obj

	if key_ok {
		value, _ := unpack(obj[key], json.Integer)
		val = int(value)
	}

	return val
}

unpack_f32 :: proc(obj: json.Object, key: string) -> f32 {
	val: f32
	key_ok := key in obj

	if key_ok {
		value, _ := unpack(obj[key], json.Float)
		val = f32(value)
	}

	return val
}

// Data names to enum member spelling: "Colossal Sword" -> "Colossal_Sword",
// "Hand-to-Hand" -> "Hand_to_Hand". Caller deletes the result.
to_enum_name :: proc(s: string) -> string {
	buf := transmute([]u8)strings.clone(s)
	for c, i in buf {
		if c == ' ' || c == '-' {
			buf[i] = '_'
		}
	}
	return string(buf)
}

// Reads a spoiler tier ("Basic", "Lore", "LateGame"). A missing or unknown
// tier stops the program: guessing would show spoilers at the wrong level.
unpack_tier :: proc(obj: json.Object, key: string, id: string) -> SpoilerTier {
	if key not_in obj {
		fmt.printf("%v: missing %q. Fix it.\n", id, key)
		os.exit(1)
	}
	tier_string, _ := unpack(obj[key], json.String)
	tier, tier_ok := reflect.enum_from_name(SpoilerTier, tier_string)
	if !tier_ok {
		fmt.printf("%v: unknown tier %q. Fix it.\n", id, tier_string)
		os.exit(1)
	}
	return tier
}

// Reads a string every entity must have (id, name, description, a section's
// heading or body). Missing, not a string, or empty stops the program.
// who says which entity it was: its id, or its position if the id is the problem.
unpack_required_string :: proc(obj: json.Object, key: string, who: any) -> string {
	if key not_in obj {
		fmt.printf("%v: missing %q. Fix it.\n", who, key)
		os.exit(1)
	}
	value, is_string := obj[key].(json.String)
	if !is_string {
		fmt.printf("%v: %q is %v, not a string. Fix it.\n", who, key, obj[key])
		os.exit(1)
	}
	if value == "" {
		fmt.printf("%v: %q is empty. Fix it.\n", who, key)
		os.exit(1)
	}
	return value
}

// Reads a true/false every entity of a kind must have. Missing stops the program.
unpack_required_bool :: proc(obj: json.Object, key: string, who: any) -> bool {
	if key not_in obj {
		fmt.printf("%v: missing %q. Fix it.\n", who, key)
		os.exit(1)
	}
	value, is_bool := obj[key].(json.Boolean)
	if !is_bool {
		fmt.printf("%v: %q is %v, not true/false. Fix it.\n", who, key, obj[key])
		os.exit(1)
	}
	return bool(value)
}
