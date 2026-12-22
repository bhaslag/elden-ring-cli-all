# Data

`entities.json` holds every entry eldr shows. It is built by
`tools/extract.py` from the [Elden Ring Wiki](https://eldenring.fandom.com)
on Fandom, whose text is licensed under
[CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/).

- **Licence:** `entities.json`, `SOURCES.txt` and the cached wiki pages in
  `tools/cache/` are under CC BY-SA 3.0 ([LICENSE](LICENSE) in this folder),
  not the GPL that covers the code. If you share them, or a changed version,
  keep this licence and the credit below.
- **Credit:** the authors of the Elden Ring Wiki. `SOURCES.txt` links every
  entry to the page it came from; each page's history lists its authors.
- **Changes from the wiki:** pages were converted from wiki markup into
  structured records: infobox fields became typed values, text was cleaned
  of markup, tables were removed, links between pages became references,
  and some missing boss HP and rune numbers were filled in from
  eldenring.wiki.gg and Fextralife (noted in `tools/extract.py`). Pages only about Elden
  Ring Nightreign were left out.
- The `eldr` program has this data built in, so copies of the program carry
  this licence for the data part; `eldr --help` says so.

Elden Ring is a trademark of FromSoftware and Bandai Namco. This project is
not affiliated with them or with Fandom.
