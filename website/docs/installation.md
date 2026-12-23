---
sidebar_position: 2
title: Installation
---

# Installation

## What you need

- **Project Zomboid Build 42**, single player.
- **[ZombieBuddy](https://steamcommunity.com/sharedfiles/filedetails/?id=3619862853)**,
  installed as a Java agent: add `-javaagent:ZombieBuddy.jar --` to the game's
  launch options. The mod's Java half (the bridge to the sidecar, saving his
  body, map marks) runs through it.
- For the sidecar: **Python 3.12+** and **[uv](https://docs.astral.sh/uv/)**.
- For the mind: access to the **Claude API** (see [credentials](#credentials)).
- To build the Java half yourself: **JDK 25**.

## The mod

1. Copy the `ChildrenOfApocalypse` folder into your Zomboid mods folder
   (`~/Zomboid/mods/` on Linux).
2. Build the Java half once (and after each update of `java/`):

   ```bash
   java/build.sh          # writes ChildrenOfApocalypse/42/media/java/ChildrenOfApocalypse.jar
   ```

   It expects the game in `/media/games/steamapps/common/ProjectZomboid/projectzomboid`
   and JDK 25 in `/usr/lib/jvm/java-25-openjdk`; set `PZ_DIR` and `JAVA_HOME`
   if yours are elsewhere. The first build downloads one small library (it
   checks the save file) from Maven Central.
3. Enable **ZombieBuddy** and **Children of the Apocalypse** in the game's mod list.
4. Start the game. ZombieBuddy asks you to **approve the mod's jar**: approve
   it. After every rebuild of the jar it asks again; a full game restart is
   needed for a new jar.

:::tip Check it loaded
In `~/Zomboid/console.txt` look for `[COA] Java: ...`. If it says
`Java half not loaded`, ZombieBuddy is missing, disabled, or the jar was not
approved.
:::

## The sidecar

```bash
cd sidecar
uv sync                 # installs its dependencies into sidecar/.venv
```

### Credentials

The sidecar talks to Claude with the Anthropic SDK, which finds credentials
the usual ways, for example:

- `ant auth login` (the Anthropic CLI), or
- the `ANTHROPIC_API_KEY` environment variable.

Keep the key out of the mod: it is only ever read by the sidecar, on your PC.

Then [run it](sidecar/running.md).
