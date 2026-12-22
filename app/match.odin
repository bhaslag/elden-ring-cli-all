// SPDX-License-Identifier: GPL-3.0-or-later
package main

import "core:fmt"
import "core:slice"
import "core:strings"
import "core:unicode"
import "core:unicode/utf8"

// One searchable spelling of an entity: its name or one of its aliases,
// lowercased with punctuation removed ("malenias armor").
Search_Key :: struct {
	entity:   int,
	key:      string,
	is_alias: bool,
}

// Built once at startup; every keystroke ranks against it.
Search_Index :: struct {
	keys:       []Search_Key,
	references: []int, // how many references point at each entity: a popularity measure
}

build_search_index :: proc(entities: []Entity) -> Search_Index {
	keys: [dynamic]Search_Key
	for e, i in entities {
		append(&keys, Search_Key{i, search_form(e.name), false})
		for alias in e.aliases {
			append(&keys, Search_Key{i, search_form(alias), true})
		}
	}
	return Search_Index{keys[:], count_references(entities)}
}

destroy_search_index :: proc(index: Search_Index) {
	for k in index.keys {
		delete(k.key)
	}
	delete(index.keys)
	delete(index.references)
}

// Lowercase, "-" and "/" as spaces, other punctuation dropped, single spaces.
// Accented letters are kept ("Miséricorde" -> "miséricorde").
search_form :: proc(s: string, allocator := context.allocator) -> string {
	b := strings.builder_make(allocator)
	pending_space := false
	for r in s {
		switch {
		case unicode.is_letter(r) || unicode.is_digit(r):
			if pending_space && strings.builder_len(b) > 0 {
				strings.write_byte(&b, ' ')
			}
			pending_space = false
			strings.write_rune(&b, unicode.to_lower(r))
		case r == ' ' || r == '-' || r == '/' || r == '\t':
			pending_space = true
		}
	}
	return strings.to_string(b)
}

// How well a key matches the query; lower is better.
Match_Kind :: enum {
	Exact,       // "malenia blade of miquella"
	Prefix,      // "male" -> "malenia blade of miquella"
	Word_Prefix, // "blade" -> "malenia blade of miquella"
	Contains,    // "lenia" -> "malenia blade of miquella"
	Typo,        // "malena" -> "malenia blade of miquella"
	None,
}

match_kind :: proc(key, query: string) -> Match_Kind {
	if key == query {
		return .Exact
	}
	if strings.has_prefix(key, query) {
		return .Prefix
	}
	if strings.contains(key, strings.concatenate({" ", query}, context.temp_allocator)) {
		return .Word_Prefix
	}
	if strings.contains(key, query) {
		return .Contains
	}
	// a typo in what has been typed so far: compare against the same number
	// of letters from the start of the key and of each word, or the whole key
	query_runes := utf8.rune_count_in_string(query)
	if query_runes >= 3 {
		allowed := max(1, query_runes / 3)
		if strings.levenshtein_distance(key, query, context.temp_allocator) <= allowed {
			return .Typo
		}
		rest := key
		for len(rest) > 0 {
			start := rest[:rune_offset(rest, query_runes)]
			if strings.levenshtein_distance(start, query, context.temp_allocator) <= allowed {
				return .Typo
			}
			space := strings.index_byte(rest, ' ')
			if space < 0 {
				break
			}
			rest = rest[space + 1:]
		}
	}
	return .None
}

// Byte offset of the n-th rune, or len(s) if s is shorter.
rune_offset :: proc(s: string, n: int) -> int {
	count := 0
	for _, i in s {
		if count == n {
			return i
		}
		count += 1
	}
	return len(s)
}

// An entity's best match: how well, and whether through its name or an alias.
Match :: struct {
	kind:     Match_Kind,
	is_alias: bool,
}

better :: proc(a, b: Match) -> bool {
	if a.kind != b.kind {
		return a.kind < b.kind
	}
	return !a.is_alias && b.is_alias
}

// The best matches for what has been typed, best first, at most limit.
// Order: match kind, a name before an alias, more referenced entities
// (Malenia before Malenia's Gauntlet), shorter name, alphabetical.
rank_matches :: proc(entities: []Entity, index: Search_Index, typed: string, limit: int) -> []int {
	query := search_form(typed, context.temp_allocator)
	if query == "" {
		return nil
	}

	best := make([]Match, len(entities), context.temp_allocator)
	slice.fill(best, Match{.None, true})
	for k in index.keys {
		if best[k.entity].kind == .Exact && !best[k.entity].is_alias {
			continue
		}
		m := Match{match_kind(k.key, query), k.is_alias}
		if better(m, best[k.entity]) {
			best[k.entity] = m
		}
	}

	found: [dynamic]int
	found.allocator = context.temp_allocator
	for m, i in best {
		if m.kind != .None {
			append(&found, i)
		}
	}

	Ranking :: struct {
		entities:   []Entity,
		best:       []Match,
		references: []int,
	}
	context.user_ptr = &Ranking{entities, best, index.references}
	slice.sort_by(found[:], proc(a, b: int) -> bool {
		r := (^Ranking)(context.user_ptr)
		if r.best[a] != r.best[b] {
			return better(r.best[a], r.best[b])
		}
		if r.references[a] != r.references[b] {
			return r.references[a] > r.references[b]
		}
		name_a, name_b := r.entities[a].name, r.entities[b].name
		if len(name_a) != len(name_b) {
			return len(name_a) < len(name_b)
		}
		return name_a < name_b
	})

	return found[:min(limit, len(found))]
}

COMPLETION_OPTIONS :: [?]string{"--spoilers", "--help", "-s", "-h"}

// For the shell completion scripts: one name per line, alphabetical. Names
// whose start matches the word, ignoring case ("male" -> Malenia...); if
// there are none, ignoring punctuation too ("malenias" -> Malenia's Armor).
// Only true prefixes: shells insert the common start of all candidates, so
// an unrelated match would replace what was typed.
print_completions :: proc(entities: []Entity, word: string) {
	if strings.has_prefix(word, "-") {
		for option in COMPLETION_OPTIONS {
			if strings.has_prefix(option, word) {
				fmt.println(option)
			}
		}
		return
	}

	names: [dynamic]string
	defer delete(names)
	lower_word := strings.to_lower(word, context.temp_allocator)
	for e in entities {
		if strings.has_prefix(strings.to_lower(e.name, context.temp_allocator), lower_word) {
			append(&names, e.name)
		}
	}
	if len(names) == 0 {
		typed := search_form(word, context.temp_allocator)
		for e in entities {
			if strings.has_prefix(search_form(e.name, context.temp_allocator), typed) {
				append(&names, e.name)
			}
		}
	}
	slice.sort(names[:])
	for name in names {
		fmt.println(name)
	}
}

// The entity whose name (or else alias) equals what was typed once case and
// punctuation are ignored: "o flame" finds "O, Flame!". Not found when no
// entity, or more than one, matches that way.
find_loose :: proc(entities: []Entity, index: Search_Index, typed: string) -> (found: int, ok: bool) {
	query := search_form(typed, context.temp_allocator)
	if query == "" {
		return -1, false
	}
	by_name, by_alias := -1, -1
	names, aliases := 0, 0
	for k in index.keys {
		if k.key != query {
			continue
		}
		if !k.is_alias && k.entity != by_name {
			by_name = k.entity
			names += 1
		} else if k.is_alias && k.entity != by_alias {
			by_alias = k.entity
			aliases += 1
		}
	}
	if names == 1 {
		return by_name, true
	}
	if names == 0 && aliases == 1 {
		return by_alias, true
	}
	return -1, false
}
