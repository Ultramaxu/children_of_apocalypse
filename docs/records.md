# Saved records: versioned, with migrations

Everything the mod saves, in the game (ModData) or in the sidecar (files),
is a record in an envelope, after Kubernetes objects:

```json
{ "apiVersion": "coa/v1",
  "kind": "ChildMood",
  "metadata": { "savedAt": 1797772882583 },
  "spec": { "alert": 12.5, "hope": 50, "hopeDay": { "day": 3, "seen": 2.5, "done": 0, "up": 4, "down": 0 }, "hardshipMs": 90000, "clearings": 2, "tired": 35 } }
```

- `apiVersion`: `coa/vN`. Each kind has a current version.
- `kind`: what it is. Each kind has its own versions and migrations.
- `metadata`: about the record, not its content (`savedAt`: wall-clock ms).
- `spec`: the content.

## Reading: migrations

Each kind registers its current version and the migrations up to it, one
step per version: `coa/v0 -> coa/v1 -> coa/v2 ...`. Reading a record:

1. Data with no `apiVersion` was saved before records existed: it is
   `coa/v0`, and the whole table is its spec.
2. Each migration step runs in order until the current version.
3. A version newer than the code knows (a save from a newer mod) is refused:
   reading fails, and the caller must not overwrite it.
4. In the sidecar and in Java, the spec is then checked against the kind's JSON
   Schema. One that does not fit (damaged, or edited by hand) is refused the
   same way, and the error says where. Unknown fields are refused too, not
   skipped: writing the record back would lose them.

Migrations are pure functions of the spec, tested like the rest.

## Where

- Game (Lua): `COA/lib/Records.lua`; kinds in the adapters that save them
  (`COA/adapters/PZStore.lua`).
- Game (Java): `Records.java` (org.json, shipped with the game); the body
  file in `NpcFile.java`, saved by `NpcStore.java`. Tests: `java/build.sh test`.
  The schema: `java/resources/childrenofapocalypse/schemas/NpcBodies.v1.json`,
  checked by `Schema.java` with a library that goes into the mod's jar
  (`java/deps.sh`: dev.harrel:json-schema, MIT).
- Sidecar (Python): `coa_sidecar/records.py`; the schemas are in
  `coa_sidecar/schemas/<kind>.v<N>.json`. A new field goes in the schema and in
  the dataclass (a test compares them for `ChildMemory`). The kinds in the
  game's ModData have none: they are inside the game's own save.

## Kinds

| Kind | Where | Current | Migrations |
|---|---|---|---|
| `ChildOrders` | game ModData | `coa/v1` | v0 (bare orders table) -> v1 |
| `ChildMood` | game ModData | `coa/v1` | v0 (bare mood table) -> v1; `tired` added within v1: optional, without it worked out from the hour |
| `NpcBodies` | `coa_npcs.json` in the save folder | `coa/v1` | v0 (the binary `coa_npcs.bin`, left in place) -> v1; bodies are `IsoPlayer.save` bytes in base64, each with the `worldVersion` of the game that wrote it (added within v1: optional, read as the file's) |
| `ChildMemory` | sidecar: `~/.local/share/coa-sidecar/saves/<save id>/memory.json` | `coa/v1` | (none yet) `{ facts, episodes, transcript, recent, long_ago, folded, died_at, child_sex }`, each stamped with world hours (`recent`, `long_ago`, `folded` added within v1: optional, read as empty; `child_sex`: `boy` or `girl`, whose memories they are, likewise, read as `boy`) |
| `ChildPlaces` | game ModData | `coa/v1` | (none yet) `{ home = { name, x, y, z, bounds }, avoid = { { name, x, y, z, radius } } }` |
| `ChildIdentity` | game ModData | `coa/v1` | v0 (loose `name`, `town` fields) -> v1; adds `saveId`, and `sex` (`boy` or `girl`; optional, a son before the choice) |
| `ChildMom` | game ModData | `coa/v1` | (none yet) `{ id, body, name, looks, look, house, placed, last, away, lost, dead, met, mourned }` (`COA/domain/Mom.lua`). She herself is in the game's own `reanimated.bin` |
