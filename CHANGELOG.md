# NgcFinances changelog

## 1.3.1 — Clearer texts (2026-12-21)
- Settings: shorter *Use now* tooltip and defaults note; TOC note in plain words ("transfers between
  your characters"). No behaviour changes.

## 1.3.0 — Renamed to NgcFarm Finances (2026-12-20)
- **Addon folder and TOC `NgcFarm_Finances`** (was `NgcFinances`), title *NgcFarm Finances*, like the
  other NgcFarm modules. `/ngcfin`, `NgcFinancesAPI` and the saved variable `NgcFinancesDB` keep
  their names, so other modules and old data work unchanged.
- The game keeps saved variables per addon folder: the data moves from
  `WTF\Account\<account>\SavedVariables\NgcFinances.lua` to `NgcFarm_Finances.lua`. The NGC updater
  copies it (WoW closed) and moves the old folder to its backups. Safety: when the new file is empty
  and the old `NgcFinances` folder is still installed, nothing is recorded or saved (read only, chat
  note and status line), so the old data can still be moved.
- MIT license (LICENSE) and a GitHub release built for every commit on main.

## 1.2.0 — Shorter tooltips (2026-12-10)
- Grey notes are grey again: `UI.tip` now uses the positional colour of `{text, r, g, b}` (they
  showed white before).
- Details **under Shift** ("Shift: details"; Shift redraws the open tooltip): chart bars (imports,
  what Balance means), period tiles (imports, not tracked changes, item values), Daily average
  (base and what is not counted), Savings goal (forecast base and scope).
- Shorter: Account gold, Balance / Income & expenses, In totals, Share, Tracking, Assign.

## 1.1.1 — Taint fix (2026-12-04)
- `UI.lua` no longer assigns the global `SlashCmdList` (`SlashCmdList = SlashCmdList or {}`), only
  adds the `NGCFINANCES` key. The global write tainted Blizzard's macro handling of non-secure slash
  commands (e.g. `/tm` from RestedXP's Active Targets buttons): "has been blocked from an action
  only available to the Blizzard UI". Same fix as NgcDestroyer 1.3.0.

## 1.1.0 — Session window shortcut (2026-12-04)
- Shortcut for NgcFarm 3.4's session window ("Finances — Open account finances"): opens the
  finances window (`/ngcfin`), nothing else. TOC fields `X-NgcFarm-Module: finances`,
  `X-NgcFarm-Name`, `X-NgcFarm-Action` (older NgcFarm versions ignore them).

## 1.0.0 — First release (2026-12-04)
- New NgcFarm module (Modules → Finances, `/ngcfin`) with its own window, settings and
  SavedVariables (`NgcFinancesDB`); works without NgcFarm too.
- Account-wide balance: characters keyed by GUID (name, realm, faction, class, last balance, last
  update); account gold = sum of last known balances; stale balances shown as "as of", never live.
- Income and expenses from real balance changes only; categories Loot gold, Vendor sales, Purchases,
  Repairs, Auction House, Mail, Trade, Own transfer, Other; unrecognised changes are Other.
- Own transfers between characters: in transit / settled / returned, matched by sender, recipient,
  realm, amount and subject; no time limit; manual mark, link and resolve without balance changes.
- Tabs Overview (tiles, Balance / Income & expenses chart, categories, top characters, daily average,
  goal), Characters (sort, exclude from totals, open History), History (filters, paging, transfer
  details), Settings (tracking, defaults, retention with daily totals, excluded characters, goal,
  imported data).
- Savings goal with a forecast from the average daily external net (at least 7 full days).
- Migration of the Mailer 0.8–0.9 Finances: versioned, idempotent, no guessing of first-name-only keys
  (assigned in Settings), old table removed after a full import.
- `NgcFinancesAPI` for other modules: Available, Open, Describe, FindCharacter, AccountGold.
- Icon: the NgcFarm logo with a small pile of gold coins.
