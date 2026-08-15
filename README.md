# Party HUD Switcher

A retro pixel-art party HUD and controller lead switcher for Pokémon Red in
**Gen1Recomp Android 0.1.62**.

The HUD is drawn in Gen1Recomp's final present pass. That means it anchors to
the literal lower-left corner of the device display instead of the centred
160×144 Game Boy area.

## Features

- Press **L2** for the previous party member or **R2** for the next one.
  The selected Pokémon becomes the actual party lead, not just a HUD highlight.
- When **Wilds of Kanto** v1.12.2 or later is enabled, the same L2/R2 switch
  immediately makes the new lead the selected overworld follower. Party HUD
  Switcher continues to work normally without Wilds.
- Lead name and level, a current/maximum HP bar, and compact HP cards for the
  remaining five party slots.
- Pokémon Red's extracted in-game font, with no gender field.
- Gen 1 Red, Gen 2 Crystal, Gen 3 Emerald, Gen 4 Platinum, and Gen 5
  Black/White front-sprite display sets for National Dex #001–151.
- Final-screen lower-left placement for any device aspect ratio.
- Adjustable sprite set, HUD visibility, HUD scale, and panel opacity.

## Compatibility

- **Game:** Pokémon Red
- **Runtime:** Gen1Recomp 0.1.62 for Android
- **Controller:** L2/R2 switching needs a paired controller; Gen1Recomp's
  Android touch overlay has only the original Game Boy buttons.
- **Optional follower integration:** Wilds of Kanto v1.12.2 or newer.

## Install

1. Download the latest Android ZIP from this project's
   GitHub release.
2. In Gen1Recomp, choose **MODS → Import mod .zip** and select the download.
3. In the game's standard **OPTIONS** menu, set **PARTY HUD** to `ON`.
4. Open **MODS → Party HUD Switcher → OPTIONS** to tune the HUD.

## Options

| Option | Choices / range |
| --- | --- |
| Sprite Set | Gen 1 Red, Gen 2 Crystal, Gen 3 Emerald, Gen 4 Platinum, Gen 5 Black/White |
| HUD View | Auto or Always |
| HUD Scale | 1×, 1.5×, 2×, 2.5×, 3× |
| Panel Opacity | 25–100%; default 85% black |

Each panel/card uses a black fill at 86% of the selected panel opacity and a
four-native-pixel cream border at 95%. All HUD text is solid white and is
rendered at a larger 10px-equivalent size for readability.

## Development

The Android import ZIP contains only the mod runtime files. The repository also
includes a small LuaJIT behaviour test:

```sh
luajit tests/party_hud_switcher_test.lua .
```

## Artwork and trademarks

The bundled alternate sprite sheets were assembled from the
[PokeAPI sprite archive](https://github.com/PokeAPI/sprites) for runtime use;
the game never downloads artwork. Pokémon and related names are trademarks and
copyrights of their respective owners. This is an unofficial fan project, is
not affiliated with or endorsed by Nintendo, Game Freak, or Creatures, and
does not include a Pokémon Red ROM.

See [NOTICE](NOTICE) for attribution details. The source code is available
under the [MIT License](LICENSE).
