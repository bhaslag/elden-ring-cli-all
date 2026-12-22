// SPDX-License-Identifier: GPL-3.0-or-later
package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:terminal"

CARD_WIDTH :: 80
LABEL_WIDTH :: 15

// ANSI styles. Empty when output is not a terminal or NO_COLOR is set,
// so piped output stays plain text.
Style :: enum {
	Reset,
	Bold,
	Dim,
	Red,
	Green,
	Yellow,
	Blue,
	Magenta,
	Cyan,
}

STYLE_CODES := [Style]string {
	.Reset   = "\x1b[0m",
	.Bold    = "\x1b[1m",
	.Dim     = "\x1b[2m",
	.Red     = "\x1b[31m",
	.Green   = "\x1b[32m",
	.Yellow  = "\x1b[33m",
	.Blue    = "\x1b[34m",
	.Magenta = "\x1b[35m",
	.Cyan    = "\x1b[36m",
}

use_color: bool

// Color only on a terminal, and never when NO_COLOR is set.
color_wanted :: proc() -> bool {
	return terminal.color_enabled && terminal.is_terminal(os.stdout)
}

style :: proc(b: ^strings.Builder, s: Style) {
	if use_color {
		strings.write_string(b, STYLE_CODES[s])
	}
}

// Prints everything known about one entity. Sections and relations above
// max_tier are not printed; the footer names what was held back.
print_card :: proc(entities: []Entity, e: Entity, max_tier: SpoilerTier) {
	use_color = color_wanted()

	b := strings.builder_make()
	defer strings.builder_destroy(&b)

	hidden: [dynamic]string
	defer delete(hidden)

	kind_label, color := kind_of(e)
	questline: []string // printed after the facts when spoilers are shown
	relations := strings.builder_make() // a character's relations, when shown
	defer strings.builder_destroy(&relations)

	// header: name, kind, description
	style(&b, .Bold)
	style(&b, color)
	strings.write_string(&b, e.name)
	style(&b, .Reset)
	strings.write_string(&b, "\n")
	style(&b, color)
	strings.write_string(&b, kind_label)
	style(&b, .Reset)
	strings.write_string(&b, "\n\n")
	write_wrapped(&b, e.description, 0)

	// type-specific facts, printed as one block after the description
	facts := strings.builder_make()
	defer strings.builder_destroy(&facts)
	switch v in e.variant {
	case WeaponData:
		write_field(&facts, "Damage type", attack_types_text(v.attack_type))
		write_field(&facts, "Attack", stat_line({
			{"Physical", f32(v.attack.physical)},
			{"Magic", f32(v.attack.magic)},
			{"Fire", f32(v.attack.fire)},
			{"Lightning", f32(v.attack.lightning)},
			{"Holy", f32(v.attack.holy)},
			{"Critical", f32(v.attack.critical)},
		}))
		write_field(&facts, "Guard", stat_line({
			{"Physical", v.guard.physical_guarded},
			{"Magic", v.guard.magic_guarded},
			{"Fire", v.guard.fire_guarded},
			{"Lightning", v.guard.lightning_guarded},
			{"Holy", v.guard.holy_guarded},
			{"Boost", v.guard.guard_boost},
		}))
		write_field(&facts, "Scaling", scaling_text(v.scaling))
		write_field(&facts, "Requires", requirements_text(v.requirements))
		write_field(&facts, "Weight", number_text(v.weight))
		write_field(&facts, "Skill", v.skill)
		write_field(&facts, "Effects", strings.join(v.passive_effects, ", ", context.temp_allocator))

	case ArmorData:
		write_field(&facts, "Weight", number_text(v.weight))
		write_field(&facts, "Defense", stat_line({
			{"Physical", v.defense.physical},
			{"Magic", v.defense.magic},
			{"Fire", v.defense.fire},
			{"Lightning", v.defense.lightning},
			{"Holy", v.defense.holy},
		}))
		write_field(&facts, "Absorption", stat_line({
			{"Slash", v.resistance.slash},
			{"Strike", v.resistance.strike},
			{"Pierce", v.resistance.pierce},
		}))
		write_field(&facts, "Resistance", stat_line({
			{"Immunity", f32(v.resistance.immunity)},
			{"Robustness", f32(v.resistance.robustness)},
			{"Focus", f32(v.resistance.focus)},
			{"Vitality", f32(v.resistance.vitality)},
			{"Poise", f32(v.resistance.poise)},
		}))
		write_field(&facts, "Effects", strings.join(v.passive_effects, ", ", context.temp_allocator))
		if v.has_altered {
			write_field(&facts, "Altered", "Has an altered version")
		}

	case ItemData:
		write_field(&facts, "Effect", v.effect)
		write_field(&facts, "FP cost", count_text(v.fp_cost))
		write_field(&facts, "Slots", count_text(v.slots_used))
		write_field(&facts, "Requires", requirements_text(v.spell_reqs))
		write_field(&facts, "Weight", number_text(v.weight))
		write_field(&facts, "Made from", refs_text(entities, v.required_items))
		write_field(&facts, "Buy price", price_text(v.buy_price, v.buy_currency))
		write_field(&facts, "Sell price", count_text(v.sell_price))

	case LocationData:
		if v.region != nil {
			write_field(&facts, "Region", ref_name(entities, v.region))
		}
		write_field(&facts, "Areas", refs_text(entities, v.sub_regions))
		write_field(&facts, "Bosses", refs_text(entities, v.bosses))
		write_field(&facts, "NPCs", refs_text(entities, v.npcs))
		write_field(&facts, "Graces", strings.join(v.graces, ", ", context.temp_allocator))
		write_field(&facts, "Notable loot", refs_text(entities, v.notable_loot))
		write_field(&facts, "Map fragment", v.map_fragment)

	case CharacterData:
		if v.title != e.name {
			write_field(&facts, "Title", v.title)
		}
		write_field(&facts, "Also known as", strings.join(v.aka, ", ", context.temp_allocator))
		write_field(&facts, "Role", one_line(v.role))
		write_field(&facts, "Race", one_line(v.race))
		write_field(&facts, "Affiliation", one_line(v.affiliation))
		write_field(&facts, "Class", one_line(v.classification))
		write_field(&facts, "Voice", v.voice)

		if combat, ok := v.combat_facet.?; ok {
			write_field(&facts, "HP", count_text(combat.hp))
			write_field(&facts, "Poise", count_text(combat.poise))
			write_field(&facts, "Phases", count_text(combat.phases))
			write_field(&facts, "Runes", count_text(combat.runes))
			write_field(&facts, "Weak to", strings.join(combat.weaknesses, ", ", context.temp_allocator))
			write_field(&facts, "Moveset", strings.join(combat.moveset, ", ", context.temp_allocator))
			write_field(&facts, "Drops", refs_text(entities, combat.drops))
		}

		if quest, ok := v.quest_facet.?; ok {
			write_field(&facts, "Shop", refs_text(entities, quest.shop))
			// a quest walkthrough is a spoiler (Lore tier). Most pages also
			// have a "Questline" section, which prints instead of this list.
			if len(quest.questline) > 0 && !has_quest_section(e.sections) {
				if max_tier >= .Lore {
					questline = quest.questline
				} else {
					append(&hidden, "Questline")
				}
			}
		}

		has_relations := false
		for refs in v.relations.kind {
			if len(refs) > 0 {
				has_relations = true
			}
		}
		if has_relations {
			if v.relations.tier <= max_tier {
				for refs, kind in v.relations.kind {
					write_field(&relations, fmt.tprint(kind), refs_text(entities, refs))
				}
			} else {
				append(&hidden, "Relations")
			}
		}
	}

	write_field(&facts, "Found at", refs_text(entities, e.found_at))
	if strings.builder_len(facts) > 0 {
		strings.write_string(&b, "\n")
		strings.write_string(&b, strings.to_string(facts))
	}
	if strings.builder_len(relations) > 0 {
		strings.write_string(&b, "\n")
		style(&b, .Bold)
		strings.write_string(&b, "Relations")
		style(&b, .Reset)
		strings.write_string(&b, "\n")
		strings.write_string(&b, strings.to_string(relations))
	}

	if len(questline) > 0 {
		strings.write_string(&b, "\n")
		style(&b, .Bold)
		strings.write_string(&b, "Questline")
		style(&b, .Reset)
		strings.write_string(&b, "\n")
		for step in questline {
			write_wrapped(&b, step, 0)
		}
	}

	for section in e.sections {
		if section.tier > max_tier {
			append(&hidden, section.heading)
			continue
		}
		strings.write_string(&b, "\n")
		style(&b, .Bold)
		strings.write_string(&b, section.heading)
		style(&b, .Reset)
		strings.write_string(&b, "\n")
		write_wrapped(&b, section.body, 0)
	}

	if len(hidden) > 0 {
		strings.write_string(&b, "\n")
		style(&b, .Dim)
		write_wrapped(&b, fmt.tprintf("Hidden (spoilers): %s", strings.join(hidden[:], ", ", context.temp_allocator)), 0)
		write_wrapped(&b, fmt.tprintf("To see them: eldr --spoilers %s", shell_quote(e.name)), 0)
		style(&b, .Reset)
	}

	fmt.print(strings.to_string(b))
}

// The second header line ("Boss", "Weapon · Colossal Sword") and its color.
kind_of :: proc(e: Entity) -> (label: string, color: Style) {
	switch v in e.variant {
	case WeaponData:
		return fmt.tprintf("Weapon · %s", enum_text(v.class)), .Yellow
	case ArmorData:
		return fmt.tprintf("Armor · %s", enum_text(v.slot)), .Blue
	case ItemData:
		return fmt.tprintf("Item · %s", enum_text(v.category)), .Green
	case LocationData:
		if v.is_legacy_dungeon {
			return "Location · Legacy dungeon", .Cyan
		}
		return "Location", .Cyan
	case CharacterData:
		if v.is_boss {
			return "Boss", .Red
		}
		if v.combat_facet != nil && v.quest_facet == nil { // an NPC with a quest is a character, even if it can be fought
			return "Enemy", .Red
		}
		return "Character", .Magenta
	}
	return "Lore", .Dim
}

// The name as it can be pasted into a shell. bash, zsh, fish: bare if it
// is plain words, else in double quotes, else in single quotes when it holds
// characters double quotes don't protect (" ! $ `). Windows (PowerShell and
// cmd): bare or in double quotes; a bare comma splits arguments in PowerShell.
shell_quote :: proc(name: string) -> string {
	plain := true
	for r in name {
		if !(r == ' ' || r == ',' || r == '.' || r == '-' || r == ':' || r == '+' ||
			   (r >= 'a' && r <= 'z') || (r >= 'A' && r <= 'Z') || (r >= '0' && r <= '9') || r > 127) {
			plain = false
		}
	}
	when ODIN_OS == .Windows {
		if plain && !strings.contains_rune(name, ',') {
			return name
		}
		if !strings.contains_rune(name, '"') {
			return fmt.tprintf("\"%s\"", name)
		}
		// PowerShell only; cmd has no way to quote this
		doubled, _ := strings.replace_all(name, "'", "''", context.temp_allocator)
		return fmt.tprintf("'%s'", doubled)
	}
	if plain {
		return name
	}
	if !strings.contains_any(name, "\"!$`\\") {
		return fmt.tprintf("\"%s\"", name)
	}
	escaped, _ := strings.replace_all(name, "'", "'\\''", context.temp_allocator)
	return fmt.tprintf("'%s'", escaped)
}

has_quest_section :: proc(sections: []Section) -> bool {
	for s in sections {
		if strings.contains(strings.to_lower(s.heading, context.temp_allocator), "quest") {
			return true
		}
	}
	return false
}

// "Label         value", with long values wrapped under the value column.
// Empty values are skipped, so callers can pass every field.
write_field :: proc(b: ^strings.Builder, label, value: string) {
	if value == "" {
		return
	}
	style(b, .Dim)
	strings.write_string(b, label)
	style(b, .Reset)
	for _ in strings.rune_count(label) ..< LABEL_WIDTH {
		strings.write_byte(b, ' ')
	}
	write_wrapped(b, value, LABEL_WIDTH, first_line_indented = true)
}

// Word-wraps text to CARD_WIDTH, keeping its own line breaks. Lines after
// the first start at indent; the first does too unless it is already
// positioned (first_line_indented).
write_wrapped :: proc(b: ^strings.Builder, text: string, indent: int, first_line_indented := false) {
	first := true
	text := text
	for paragraph in strings.split_lines_iterator(&text) {
		if !(first && first_line_indented) {
			for _ in 0 ..< indent {
				strings.write_byte(b, ' ')
			}
		}
		first = false

		column := indent
		line_start := true
		words := paragraph
		for word in strings.split_iterator(&words, " ") {
			if word == "" {
				continue
			}
			word_len := strings.rune_count(word)
			if !line_start && column + 1 + word_len > CARD_WIDTH {
				strings.write_byte(b, '\n')
				for _ in 0 ..< indent {
					strings.write_byte(b, ' ')
				}
				column = indent
				line_start = true
			}
			if !line_start {
				strings.write_byte(b, ' ')
				column += 1
			}
			strings.write_string(b, word)
			column += word_len
			line_start = false
		}
		strings.write_byte(b, '\n')
	}
}

Stat :: struct {
	name:  string,
	value: f32,
}

// "Physical 141 · Critical 100"; zero stats are left out.
stat_line :: proc(stats: []Stat) -> string {
	parts: [dynamic]string
	parts.allocator = context.temp_allocator
	for s in stats {
		if s.value != 0 {
			// no-break space: a stat name never wraps away from its value
			append(&parts, fmt.tprintf("%s\u00a0%s", s.name, number_text(s.value)))
		}
	}
	return strings.join(parts[:], " · ", context.temp_allocator)
}

scaling_text :: proc(s: Scaling) -> string {
	grades := [5]struct {
		name:  string,
		grade: Grade,
	}{{"Str", s.str}, {"Dex", s.dex}, {"Int", s.int_scale}, {"Fai", s.fai}, {"Arc", s.arc}}
	parts: [dynamic]string
	parts.allocator = context.temp_allocator
	for g in grades {
		if g.grade != .None {
			append(&parts, fmt.tprintf("%s\u00a0%v", g.name, g.grade))
		}
	}
	return strings.join(parts[:], " · ", context.temp_allocator)
}

requirements_text :: proc(r: Requirements) -> string {
	return stat_line({
		{"Str", f32(r.str)},
		{"Dex", f32(r.dex)},
		{"Int", f32(r.int_req)},
		{"Fai", f32(r.fai)},
		{"Arc", f32(r.arc)},
	})
}

// "Slash/Pierce"; an empty set means the weapon does no physical damage.
attack_types_text :: proc(types: AttackTypes) -> string {
	if types == {} {
		return "None"
	}
	parts: [dynamic]string
	parts.allocator = context.temp_allocator
	for t in AttackType {
		if t in types {
			append(&parts, fmt.tprint(t))
		}
	}
	return strings.join(parts[:], "/", context.temp_allocator)
}

// Reference names joined with commas: an entity's name, or the stored text.
refs_text :: proc(entities: []Entity, refs: []Ref) -> string {
	names := make([]string, len(refs), context.temp_allocator)
	for r, i in refs {
		names[i] = ref_name(entities, r)
	}
	return strings.join(names, ", ", context.temp_allocator)
}

// Enum member name as words: Colossal_Sword -> "Colossal Sword".
enum_text :: proc(value: any) -> string {
	name, _ := strings.replace_all(fmt.tprint(value), "_", " ", context.temp_allocator)
	return name
}

// Multi-line wiki values ("Volcano Manor\nRya") on one line.
one_line :: proc(s: string) -> string {
	joined, _ := strings.replace_all(s, "\n", ", ", context.temp_allocator)
	return joined
}

// 0 means "not in the data" for these fields, so it prints nothing.
// Thousands get commas: 33251 -> "33,251".
// "4,500", or "2 Dragon Hearts" for a price paid in an item.
price_text :: proc(n: int, currency: string) -> string {
	if n == 0 || currency == "" {
		return count_text(n)
	}
	return fmt.tprintf("%s %s%s", count_text(n), currency, n == 1 ? "" : "s")
}

count_text :: proc(n: int) -> string {
	if n == 0 {
		return ""
	}
	digits := fmt.tprint(abs(n))
	b := strings.builder_make(context.temp_allocator)
	if n < 0 {
		strings.write_byte(&b, '-')
	}
	for i in 0 ..< len(digits) {
		if i > 0 && (len(digits) - i) % 3 == 0 {
			strings.write_byte(&b, ',')
		}
		strings.write_byte(&b, digits[i])
	}
	return strings.to_string(b)
}

// 7.7 stays 7.7, 15.0 prints as 15.
number_text :: proc(n: f32) -> string {
	if n == 0 {
		return ""
	}
	if n == f32(int(n)) {
		return fmt.tprint(int(n))
	}
	return fmt.tprintf("%.1f", n)
}
