// SPDX-License-Identifier: GPL-3.0-or-later
package main

// Maps each entity id to its position in entities. Built once, after loading.
build_id_index :: proc(entities: []Entity) -> map[string]EntityHandle {
	index := make(map[string]EntityHandle, len(entities))
	for e, i in entities {
		index[e.id] = EntityHandle(i)
	}
	return index
}

Resolve_Counts :: struct {
	handles: int,
	texts:   int,
}

// Swaps every reference that names a known entity id for that entity's
// handle. Anything else stays a string: text with no entity page, which the
// card prints as-is. Handles are indexes, so they stay valid however the
// entities array was grown or moved while loading.
resolve_refs :: proc(entities: []Entity, index: map[string]EntityHandle) -> Resolve_Counts {
	counts: Resolve_Counts

	for &e in entities {
		resolve_ref_list(e.found_at, index, &counts)

		switch &v in e.variant {
		case LocationData:
			if v.region != nil {
				resolve_ref(&v.region, index, &counts)
			}
			resolve_ref_list(v.sub_regions, index, &counts)
			resolve_ref_list(v.bosses, index, &counts)
			resolve_ref_list(v.npcs, index, &counts)
			resolve_ref_list(v.notable_loot, index, &counts)
		case ItemData:
			resolve_ref_list(v.required_items, index, &counts)
		case CharacterData:
			// the facets are copies, but their slices share the stored arrays
			if combat, ok := v.combat_facet.?; ok {
				resolve_ref_list(combat.drops, index, &counts)
			}
			if quest, ok := v.quest_facet.?; ok {
				resolve_ref_list(quest.shop, index, &counts)
			}
			for refs in v.relations.kind {
				resolve_ref_list(refs, index, &counts)
			}
		case ArmorData, WeaponData:
		}
	}
	return counts
}

resolve_ref_list :: proc(refs: []Ref, index: map[string]EntityHandle, counts: ^Resolve_Counts) {
	for &r in refs {
		resolve_ref(&r, index, counts)
	}
}

resolve_ref :: proc(r: ^Ref, index: map[string]EntityHandle, counts: ^Resolve_Counts) {
	id, is_string := r.(string)
	if !is_string {
		counts.handles += 1 // already resolved
		return
	}
	if handle, found := index[id]; found {
		r^ = handle
		counts.handles += 1
	} else {
		counts.texts += 1
	}
}

// What to print for a reference: the entity's name, or the text itself.
ref_name :: proc(entities: []Entity, r: Ref) -> string {
	switch v in r {
	case EntityHandle:
		return entities[v].name
	case string:
		return v
	}
	return ""
}

// How many references point at each entity, across every reference field.
// Used to rank search results: often-mentioned entities first.
count_references :: proc(entities: []Entity) -> []int {
	counts := make([]int, len(entities))
	count :: proc(counts: []int, refs: []Ref) {
		for r in refs {
			if h, ok := r.(EntityHandle); ok {
				counts[h] += 1
			}
		}
	}
	for e in entities {
		count(counts, e.found_at)
		switch v in e.variant {
		case LocationData:
			count(counts, {v.region})
			count(counts, v.sub_regions)
			count(counts, v.bosses)
			count(counts, v.npcs)
			count(counts, v.notable_loot)
		case ItemData:
			count(counts, v.required_items)
		case CharacterData:
			if combat, ok := v.combat_facet.?; ok {
				count(counts, combat.drops)
			}
			if quest, ok := v.quest_facet.?; ok {
				count(counts, quest.shop)
			}
			for refs in v.relations.kind {
				count(counts, refs)
			}
		case ArmorData, WeaponData:
		}
	}
	return counts
}
