# `dev_guide.burl` — burl-ui refuses/crashes on write, depending on which build opens it

## The file

`dev_guide.burl` in this directory is a real personal database (93
notes), copied verbatim from `/home/paulscoder/Documents/dev_guide.burl`
on 2026-09-27. Schema version 26 (`PRAGMA user_version`).

## Symptom

New notes could not be added through `burl-ui`. In practice this did
not surface as a clean refusal — it crashed the app outright, twice,
under two different exceptions, on two different `burl-ui` builds, all
against this same file:

### 2026-09-24, `burl-ui 1.55.0` — `Burl::Merkle::Error`

```
808fb0d3f1d4feb0c31784f04d91af7cc3730c12c06b8c332bb67d56af625cd1 is not
a burl-note-v7 object (tag "burl-note-v5")
```

All 93 notes' backing hash-objects in this file are tagged
`burl-note-v5`; `merkle.cr`'s `NOTE_TAG` is `burl-note-v7` as of #525.
There is no reader for the older tag (see the long comment on
`Merkle::Store#restated` around `backend/src/burl/merkle.cr:1600-1659`
— filed as a known gap, not fixed). Confirmed independently in this
session: `burl-backend stats` built from `~/repos/burl` master
(1.55.0-equivalent, schema v25) reports all 93 note objects
`"status":"unreadable"`, `tag: burl-note-v5`, `expected: burl-note-v7`.

### 2026-09-27, `burl-ui 1.52.0` — `Burl::UnknownSchemaRefused`

```
this file's schema includes 7 objects this build does not recognise
(column merge_conflicts.block_set, column notes.archived, table
bindings, table guidance_acceptance, table guidance_blocks and 2
more). Writing could silently apply this build's rules to structure
it was not written for. Reading is unaffected -- open it with a build
that understands this schema to write.
```

Reproduced live in this session by running
`/home/paulscoder/.nix-profile/bin/burl-ui /home/paulscoder/Documents/dev_guide.burl`
— see `crashes/20260927T152602-901707.md`.

## The actual bug, as far as this session got

**`burl-ui` is resolving to inconsistent, stale versions across
invocations on this machine**, independent of what's on the file:

- `~/.nix-profile/bin/burl-ui` and `~/.nix-profile/bin/burl` both
  currently resolve (`readlink -f`) to
  `/nix/store/.../burl-ui-1.59.0/bin/burl-ui`.
- Crash reports from actually running it show `1.55.0` (2026-09-24)
  and `1.52.0` (2026-09-27, including *after* confirming the profile
  symlink pointed at 1.59.0) — both older than what the symlink
  resolves to right now, and older than the schema of the file
  they're crashing on.
- `burl-mcp` (also `.nix-profile`, also nominally 1.59.0) opens and
  **writes to this exact file successfully** — a probe note (id 94)
  was created and deleted against it with no error, in this session,
  while the profile-resolved `burl-ui` was crashing on the same file.
- A `burl-backend` built directly from the exact commit that produced
  the installed `burl-mcp` (`git+https://git.sr.ht/~ninjapanzer/burl?
  rev=331716e1bca6ed7a1cd57c2b473b9df2b4d4e5ae`, i.e. 1.59.0) reports
  **zero tag mismatches, zero body mismatches** on this file.

So: the data is fine, at least one installed build (`burl-mcp`
1.59.0) handles it correctly, and whatever `burl-ui` actually launches
as on this machine is not consistently the same build the
`~/.nix-profile/bin/burl-ui` symlink points to. That inconsistency —
not file corruption — is what made new notes impossible to add.
**Not root-caused further in this session**; worth checking whatever
launches `burl-ui` day-to-day (desktop entry, launcher script, a
second profile/PATH entry ahead of `~/.nix-profile/bin`) for a pinned
older store path.

## Reproduction

```
burl-backend stats bug-reports/dev-guide-unknown-schema-refused/dev_guide.burl
```

with a build older than the file's schema/tag version reproduces
either exception depending on exactly how old.

## `crashes/`

Every crash report burl itself wrote for this file, in order, exactly
as produced (each already had "no note body was open" / n/a personal
content — see each report's own privacy note at the top).
