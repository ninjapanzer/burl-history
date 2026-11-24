# 0060. Format v38: a picks table for contested imports, and a content hash in the attachment listing index

## Status

**Parked 2026-11-24: v38 is deferred by Paul (1.78.0 ships at v37). Picks waits for REVIEW 1029's review-UI design, which should shape the `picks` table; the sqlar index (plan 418, residual A) waits with it. Nothing here is merged. The branch `lane-v38` holds the built migration and its specs as WIP.**

**Proposed — 2026-11-24.** Drafted by routerpair (lane-v38) for burl-coordinator, against master `e8bbddd33`, at Paul's rulings on REVIEW 1739: Q3 (plan 1029 starts recording in v38, scoped to what REVIEW 1029 already ruled) and Q4 (plan 418's residual A rides v38). Nothing here is built. The design questions it needs are ruled; the acceptance is the coordinator's.

This record is for whoever builds the v38 migration, and for anyone who upgrades burl after it merges, because it moves the notebook format from 37 to 38.

## Context and Problem Statement

The next release carries one format step, 37 to 38. REVIEW 1739 named four items for it. Two of them are not schema work on master:

- Plan 280's forget on a drained copy or fork was fixed in v30 by `d7a67ed3b` (`Migrate#to_v30` drops the key from `imports` to `published_copies`; `backend/spec/forget_drained_spec.cr` holds the examples). v38 changes nothing for it.
- Plan 1509's covering index `notes(archived, id, stable_id)` shipped in v36 as `notes_archived_idx` (`backend/db/schema.sql:248`; plan 1509 records it as `90f49ee0`, merged `14c8f583`). `Migrate#to_v36` guards on that name, so a v38 file keeps it and a step that created it again would do nothing.

That leaves two changes, and this record fixes their shape so the step is written once:

1. **A record of contested imports.** An import has shapes where today's rule picks one answer and a person might have picked the other. REVIEW 1029 ruled that the notebook should keep a record of each such item, so the rule can later be decided from use. Paul's answer on item 3 was *"In the notebook: a new table"*, and on item 4 that serve's receive and `burl-backend merge` take today's rule, record the item as not shown, and name it in their result.
2. **The attachment cache key needs the content hash cheaply.** `InlineImages::Key` (`ui/src/burl_ui/inline_images.cr:62`) has no content digest, so a remove followed by an add in the same millisecond that reuses the last `sqlar` rowid keys alike (plan 418, residual A). `sqlar.content_hash` is declared after `data`, so reading it walks the blob's overflow chain: ticket #65 measured 44 ms per 60 MB attachment. It has to come from an index.

## Decision Outcome

### 1. The `picks` table

One row per contested item of each drain. It records what the rule would have done, what was done, and who decided. The columns are chosen so the unruled review design (REVIEW 1029's follow-up: a merge-request pane, imports held pending, rules from trusted identities, agents resolving at home) fits without a second migration.

```sql
CREATE TABLE picks (
    id           INTEGER PRIMARY KEY,
    import_id    TEXT NOT NULL REFERENCES imports(import_id) ON DELETE CASCADE,
    shape        TEXT NOT NULL,
    note_id      TEXT NOT NULL,
    rule_answer  TEXT NOT NULL,
    applied      TEXT,
    decided_by   TEXT NOT NULL CHECK (decided_by IN ('rule', 'person', 'agent')),
    decider      TEXT,
    state        TEXT NOT NULL CHECK (state IN ('applied', 'pending')),
    recorded_at  TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
) STRICT;

CREATE INDEX picks_import_idx ON picks (import_id);
```

- **`shape`** is free text, not a `CHECK` list, so a shape added later needs no migration. The only shape built in v38 is `reorder-both`: both sides reordered a note's lines, differently, and home's order stands (`Pass#adopt_theirs_order?`, `import.cr:4025`; today's `Result#reorders_declined`). The other shape REVIEW 1029 named, a deletion against a move or reorder, was ruled afterwards (Paul, 2026-10-31, *"Deletion wins"*), and a ruled shape keeps its ruling, so it is not recorded as contested.
- **`note_id`** is the note's `stable_id`. It is text with no foreign key, because a recorded item must outlive a note that is later deleted.
- **`rule_answer`** and **`applied`** are short words the shape defines (for `reorder-both`: `mine` and `theirs`). They are equal when the rule was followed. `applied` is NULL while `state` is `pending`.
- **`decided_by`** is who chose the applied answer: `rule` (nobody was asked; serve's receive and `merge` write only this), `person`, or `agent`. A person who looked and agreed with the rule is `person` with `applied = rule_answer`, so "shown and agreed" and "not shown" stay apart without a separate column.
- **`decider`** names the person or agent when there is one. v38 writes NULL; the pane that fills it is not designed.
- **`state`** is `applied` for every row v38 writes. `pending` is reserved for the held-import design, so that design does not migrate this table again.
- **`import_id`** references `imports`, which has outlived `forget` since v30, so the record survives forgetting a copy.

The table is outside the Merkle hash, so no rehash. It travels with any copy or fork of the file and no drain merges it: each notebook's rows say what that notebook's imports did, as `recipe_acceptance` does.

### 2. The attachment listing index carries the content hash

`sqlar_list_idx` becomes `(note_id, filename, mime_type, sz, created_at, content_hash)`. It keeps its name and gains one trailing column. `Attachments#list` (the covering arm, `attachments.cr:478`) selects the hash too, and `attachments_spec.cr`'s plan assertion (`USING COVERING INDEX`) stays the guard. The cache key gains the hash, so same-size, same-time, same-rowid replacements key apart.

The index keeps its name for two reasons. `Migrate`'s earlier step recreates `sqlar_list_idx` only when the name is missing (`migrate.cr:2097`), so an older build that opens a v38 file leaves it alone. And ADR-0025's write guard compares object and column names, not index definitions (`schema_knowledge.cr`), so the changed index alone refuses nothing. Cost: 64 bytes per attachment row.

### 3. One migration step, 37 to 38

`CURRENT_VERSION` moves to 38. `to_v38` has two parts, each guarded on its own, `#to_v15`'s lesson:

- create `picks` and `picks_import_idx` when `picks` is missing;
- when `sqlar_list_idx` exists without `content_hash` among its columns (`PRAGMA index_info`), drop it and create it from `schema.sql`'s text.

The DDL is `schema.sql`'s, literally, so a migrated file lands on exactly the schema a fresh one has (`migrate_spec`, "lands on exactly the schema a fresh database has"). Nothing hashed moves. The step does not touch `notes_archived_idx` or `imports`.

### 4. Older builds, and the order of upgrade

The new table is structure a v37 build does not declare, so **every burl at 37 or older opens a v38 notebook read-only** (ADR-0025): it reads, it cannot save. This is the shape of v37 (ADR-0059 §3), and the upgrade order is the same: stop the router, upgrade every desktop `burl-ui`, `burl-mcp` and `burl-backend` from one flake input, open each notebook once, start the router, update the phone straight after. The refusal comes from `picks` alone; the `sqlar_list_idx` change adds none, and §2 relies on that being the only difference an older build could meet there.

LINK-1's lesson applies: the migration's spec repeats the two refusal rows from ADR-0059's measurement on a real migrated file, a v37 build drained into by a v38 copy, and a v37 build writing into a v38 file, and quotes the sentence it prints.

### 5. What writes `picks`, and what reads it

- **`Import::Pass`** notes each `reorder-both` item where it sets `@declined_reorders` today, and `Import.apply!` writes one `picks` row per item in the drain's own transaction, with `decided_by = 'rule'`, `applied = rule_answer`, `state = 'applied'`. A dry run (`report`) writes nothing.
- **Serve's receive and `burl-backend merge`** name each item in their result: receive's JSON and result page gain `picks_defaulted` (the note, the shape, what the rule did), and `merge` prints one line per item. Exit codes do not change.
- **`burl-backend picks PATH`** prints the counts per shape and per `decided_by`, read-only (opened read-only as `report` is, through `with_source`), for example `reorder-both: rule 4, person 0, agent 0`.
- **No tool picks.** The window does not pick yet, and no MCP tool may drain or resolve (Work guidance, *The MCP server*).

### 6. Goldens

The footer prints the file size, so a new table and a larger index change every render golden's footer, as v36 did (1,216 re-recorded, with a per-frame bounding-box proof). The migration lane checks first whether any golden names the format number itself, then records once, after the final rebase, with the box's `just box-goldens`.

## Consequences

- One migration, two schema changes, one upgrade in the order ADR-0059 §3 gives. The phone still goes straight after home.
- v38 does not carry plan 280 or plan 1509's index. REVIEW 1739's Q1 and Q2 were answered "yes" on the premise that both were open; the build plan should say they are not, so nobody looks for them in the migration.
- A notebook gains no UI for picks. Until the held-import design is ruled, every row reads `decided_by = 'rule'`, and `picks PATH` shows how often the rule decided without anyone asked.
- `shape` as free text means a typo is a new shape. The writer holds the list of shapes as constants, and `picks PATH` prints a shape it does not know as itself.

## Not decided here

- **Which shapes are contested, once the review UI exists.** v38 as drafted records only `reorder-both`, because the other shape 1029 named (a deletion against a move) was ruled "Deletion wins" afterward and a ruled shape keeps its ruling. The review-UI design may add shapes or rule differently; decide the contested set then, before the table is built.

- The review pane for contested items: its frames, its words, who may pick (REVIEW 1029's follow-up). The columns leave room for it; the design does not exist.
- Any shape beyond `reorder-both`. Adding one is a code change and no migration.
- What a copy's `picks` rows mean to the home that drains it. They stay in the copy's file, and a drain does not read them.
