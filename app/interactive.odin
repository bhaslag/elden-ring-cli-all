// SPDX-License-Identifier: GPL-3.0-or-later
package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:unicode/utf8"

PICKER_ROWS :: 8
SUGGESTIONS :: 8 // "Did you mean" list for a name not found
PICKER_WIDTH :: 78 // a row never wraps on an 80-column terminal

Picker_Result :: enum {
	Chosen,
	Cancelled,   // Esc or Ctrl-D
	Interrupted, // Ctrl-C
}

// Type-as-you-go search: the matches update with every key, arrows move the
// selection, Enter returns the selected entity. The terminal is put in raw
// mode (keys arrive one at a time, not echoed) and always restored.
run_picker :: proc(entities: []Entity) -> (chosen: int, result: Picker_Result) {
	saved, ok := raw_mode_on() // keys_posix.odin / keys_windows.odin
	if !ok {
		fmt.eprintln("Can't switch the terminal to read single keys.")
		return -1, .Cancelled
	}
	defer raw_mode_off(saved)

	use_color = color_wanted()
	index := build_search_index(entities)
	defer destroy_search_index(index)

	typed := strings.builder_make()
	defer strings.builder_destroy(&typed)
	selected := 0
	matches: []int

	for {
		free_all(context.temp_allocator)
		matches = rank_matches(entities, index, strings.to_string(typed), PICKER_ROWS)
		selected = clamp(selected, 0, max(len(matches) - 1, 0))
		draw_picker(entities, strings.to_string(typed), matches, selected)

		buf: [128]byte // read_keys on Windows needs 128
		n := read_keys(buf[:])
		if n <= 0 {
			clear_picker()
			return -1, .Cancelled
		}
		input := buf[:n]

		switch {
		case string(input) == "\x1b[A" || string(input) == "\x1bOA": // up
			selected -= 1
		case string(input) == "\x1b[B" || string(input) == "\x1bOB": // down
			selected += 1
		case input[0] == 0x1b: // Esc, or a key we don't use (left/right, F-keys)
			if len(input) == 1 {
				clear_picker()
				return -1, .Cancelled
			}
		case input[0] == 3: // Ctrl-C
			clear_picker()
			return -1, .Interrupted
		case input[0] == 4: // Ctrl-D
			if strings.builder_len(typed) == 0 {
				clear_picker()
				return -1, .Cancelled
			}
		case input[0] == '\r' || input[0] == '\n': // Enter
			if len(matches) > 0 {
				clear_picker()
				return matches[selected], .Chosen
			}
		case input[0] == '\t': // Tab: take the selected name
			if len(matches) > 0 {
				strings.builder_reset(&typed)
				strings.write_string(&typed, entities[matches[selected]].name)
			}
		case input[0] == 127 || input[0] == 8: // Backspace: one letter, even é
			_, size := utf8.decode_last_rune(typed.buf[:])
			resize(&typed.buf, len(typed.buf) - size)
			selected = 0
		case input[0] == 21: // Ctrl-U: clear
			strings.builder_reset(&typed)
			selected = 0
		case:
			// typed or pasted text; control bytes (a newline in a paste) are dropped
			for c in input {
				if c >= 32 && c != 127 {
					strings.write_byte(&typed, c)
				}
			}
			selected = 0
		}
	}
}

// Redraws the prompt and the match list below it, then puts the cursor back
// at the end of the prompt. One write per frame, so it doesn't flicker.
draw_picker :: proc(entities: []Entity, typed: string, matches: []int, selected: int) {
	b := strings.builder_make(context.temp_allocator)
	strings.write_string(&b, "\r\x1b[J") // back to the prompt line, clear it and below
	style(&b, .Bold)
	strings.write_string(&b, "eldr> ")
	style(&b, .Reset)
	strings.write_string(&b, typed)

	rows := 0
	if typed == "" {
		strings.write_string(&b, "\n")
		style(&b, .Dim)
		strings.write_string(&b, "  Type a name. ↑↓ choose, Enter show, Tab fill in, Esc quit.")
		style(&b, .Reset)
		rows = 1
	} else if len(matches) == 0 {
		strings.write_string(&b, "\n")
		style(&b, .Dim)
		strings.write_string(&b, "  No matches")
		style(&b, .Reset)
		rows = 1
	}
	for m, i in matches {
		e := entities[m]
		label, color := kind_of(e)
		label_width := strings.rune_count(label)
		name := truncate(e.name, PICKER_WIDTH - 4 - label_width - 2)

		strings.write_string(&b, "\n")
		if i == selected {
			style(&b, .Bold)
			strings.write_string(&b, "> ")
		} else {
			strings.write_string(&b, "  ")
		}
		strings.write_string(&b, name)
		style(&b, .Reset)
		strings.write_string(&b, "  ")
		style(&b, color)
		strings.write_string(&b, label)
		style(&b, .Reset)
		rows += 1
	}

	// back up to the prompt, cursor after what was typed
	fmt.sbprintf(&b, "\x1b[%dA\r\x1b[%dC", rows, 6 + strings.rune_count(typed))
	os.write_string(os.stdout, strings.to_string(b))
}

// Clears the prompt and the list, leaving the cursor where the prompt was.
clear_picker :: proc() {
	os.write_string(os.stdout, "\r\x1b[J")
}

// Shortens to at most width characters, ending in "…" when cut.
truncate :: proc(s: string, width: int) -> string {
	if strings.rune_count(s) <= width {
		return s
	}
	return strings.concatenate({s[:rune_offset(s, width - 1)], "…"}, context.temp_allocator)
}
