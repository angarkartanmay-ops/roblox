# Higanbana Battlegrounds

## The five standing rules

1. **Disk is the only source of truth.** Studio connects via `rojo serve`. Never
   edit scripts inside Studio, never `set_script_source` over MCP. MCP is for
   building geometry, inspection and screenshots only.
2. **Pure logic lives in `src/shared/Core/`, Instances live at the edges.** If a
   function can be written without touching an Instance, it must be. That is
   what makes it testable when play mode cannot be inspected.
3. **Gameplay and cross-client paths use `src/shared/Net.luau`** (plain
   RemoteEvents). Knit is lifecycle and DI scaffolding, not transport.
4. **Cosmetics can never break gameplay.** Effects resolve async, fail inert,
   and every one is pcall-isolated.
5. **Every tunable lives in `src/shared/Config/`.** Never hardcode a number in a
   Service or Controller.

## Layout

```
src/shared/Core/        pure Luau, headless-tested   - no Instances
src/shared/Config/      every design tunable         - data only
src/shared/Net.luau     the one networking module    - plain RemoteEvents
src/server/Services/    server-authoritative logic   - Knit Services
src/client/Controllers/ input, camera, rendering     - Knit Controllers
tests/                  *.spec.luau, headless        - `lune run test`
```

## Commands

```sh
aftman install                 # pinned tools
wally install                  # Knit, Promise, Signal, Trove -> Packages/
rojo serve                     # live-sync to Studio (the ONLY sync path)
lune run test                  # headless test suite
selene src                     # lint
stylua src lune                # format
python check.py                # all gates in order
```

## Path of the Six Gods (2026-11-26)

The progression layer on top of the Far Shore brawler.

| System | Shared data (Lune-tested) | Server | Client |
|---|---|---|---|
| Save | `Profile.luau` | `DataService` (session-locked DataStore, memory fallback) | `Lib/Soul.luau` mirror |
| Loadout: Tao Energy x weapon (25 pairs) | `Loadout.luau` | `FighterService` | `ArsenalController` (B) |
| Gear tiers, Forge | `Gear.luau` | `EconomyService`, `Lib/Weapons.luau` (tier looks) | `ArsenalController` |
| Robux shop | `Products.luau` | `ShopService` (idempotent ProcessReceipt) | `ArsenalController` SHOP tab |
| 2-min ranked rounds, boards | `Rounds.luau` | `RoundService`, `LeaderboardService` | `LeaderboardController` (L) |
| Six god islands, Elixir pieces | `Wilds.luau` (`GODS`, `RIFT`) | `WildsService` (Ascended gate) | `WildsController` |
| The Rift and the Master God | `Wilds.luau` (`Yomotsu`) | `RiftService` | `RiftController`, `Lib/Godlike.luau` |

All requests from the UI go through the one `Request` remote (`equipEnergy`, `equipWeapon`,
`upgrade`, `tierUp`, `buy`, `riftCombine`, `riftInvite`, `riftAccept`, `riftLaunch`, `riftJoinFar`);
the server checks every price, piece and party rule.

Server debug (`ServerScriptService.Server.Debug:Invoke(...)`, Studio command bar on the server):
`round` (end the fight now), `round("kills", name, n)`, `round("peek")`, `ascend(name)`,
`profile(name)`, `give(name, "soulPoints"|"ichor", n)`, `give(name, gearKey, tier)`, `elixir(name)`,
`forge(name, key)`, `forge(name, key, "tier")`, `godkill(specId, name)`, `rift`, `riftState`, `loadout(name, energy, weapon)` (sets the loadout and respawns). Phone layout check (Studio, client): set Workspace attributes `DebugViewport = Vector2.new(844, 390)` and `DebugTouch = true`; every layout then builds for an iPhone-landscape screen with `UiKit.DEBUG_INSETS`.

Set before launch: developer product ids and `GOLDEN_BADGE_ID` in `src/shared/Products.luau`
(id 0 = Studio-only mock purchase), and Studio Access to API Services on the published place.
