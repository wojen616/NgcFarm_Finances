# NgcFarm Finances

An [NgcFarm](../NgcFarm) module (sidebar → **Modules → Finances**, or `/ngcfin`) for the finances of
your whole account: gold on every character, income and expenses by category, transfers between your
characters and a savings goal. Its own window, settings and SavedVariables (`NgcFinancesDB`).
NgcFarm is optional: without it NgcFarm Finances still works through `/ngcfin`.

## Principles

- **The balance is the truth.** Every recorded change is a real change of `GetMoney()` on a
  character. Events (loot, vendor, repair, mail, Auction House, trade, flight, trainer, quest,
  modules through `NgcFinancesAPI.Describe`) only describe and attribute a change; they never add
  money. A change nothing describes is **Other / Unknown source**, never guessed as AH income or a
  purchase.
- **One writer.** Only NgcFarm Finances records gold changes. Mailer (1.0.0) records nothing any more, so a
  mail take is never counted twice.
- **Gold, not item value.** Loot value and AH valuation are NgcFarm's estimates; they never enter the
  balance, the charts or income. NgcFarm keeps its session and farm statistics (Coins, Loot, Total,
  gold/h) unchanged.
- **First login = starting state.** The first balance seen on a character is recorded as its start
  (a scope change on the chart), not as income. A balance that changed while NgcFarm Finances was not
  running (another computer, addon off) is a neutral *Not tracked* adjustment.

## Characters

Each character is keyed by `UnitGUID('player')` and keeps name, full name ("First Surname" on WoW
Forever), realm, faction, class, last balance, last update and tracking start. The same name on two
realms is two characters. **Account gold** = the sum of the last known balances; characters not logged
in show their balance "as of" the last update, never as live. A character appears after its first
login with NgcFinances.

Scope (Overview, History): **All / Current / Selected** characters, **current realm / all realms**,
with a label saying what is counted. Excluding a character (Characters → *In totals*) removes it from
every summary and chart; its history stays.

## Categories

Loot gold, Vendor sales, Purchases, Repairs, Auction House, Mail, Trade, Own transfer, Other.
Attribution uses only what the client reliably shows:

| Category | Source |
|---|---|
| Loot gold | `CHAT_MSG_MONEY` (YOU_LOOT_MONEY / LOOT_MONEY_SPLIT) |
| Vendor / Purchases | merchant window open (plus 3 s): increase = vendor, decrease = purchase |
| Repairs | `RepairAllItems` / repair mode with the cost read before (guild bank repairs ignored) |
| Auction House | AH window (deposits, bids, buyouts); AH mail (sold, outbid refund) from the inbox |
| Mail | money taken from mail (confirmed by balance + mailbox), postage, COD paid, money sent to others |
| Trade | trade window accepted by both sides |
| Own transfer | mail with money between your own characters (see below) |
| Other | flight, trainer, quest reward (described), anything not recognised (*Unknown source*) |

Hints that arrive after the balance changed (mail confirmations) correct a provisional entry instead of
adding one. Entries are in whole copper.

## Own transfers

Money mailed to one of your characters (recipient resolved exactly: full name and realm) starts a
transfer: **In transit**, excluded from income and expenses; postage stays an expense. When the
recipient takes it (sender, recipient, realm, amount and subject must fit; amount alone is not enough),
it is **Settled**. Returned mail settles it as *Returned* on the sender. A transfer never expires by
time. History lets you resolve one by hand (*Mark received*, *Not my character*), mark a mail entry as
an own transfer, link it to a matching one, or undo the mark: none of these changes any balance.
Account gold shows **On characters**, **In transit** and the **total** separately.

## Window

Dark NgcFarm look, gold accents, short labels with details in tooltips; fits UI scale, small screens
(640 × 480 minimum) and long names.

- **Overview**: Account gold (now), Income, Expenses, Net (period). Chart: *Balance* (with transit,
  markers for new characters) or *Income & expenses* (bars), hover for date and amounts; hourly for
  Today, daily, weekly for long ranges. Right: by category, most gold, daily average and the goal.
- **Characters**: class icon, name, realm, gold, share of known wealth, last update; sort by gold,
  name, update; *In totals* switch; click a row for its History.
- **History**: date, character, category, description, signed amount (green income, red expense,
  neutral transfer); filters for period, character, realm, type, category and text; paged (mouse
  wheel); details and transfer actions for the selected entry.
- **Settings**: tracking on/off, default scope and period, detail retention (90 / 180 / 365 days /
  forever; older entries are kept as daily totals, transfers in transit and starting states are
  always kept), excluded characters, savings goal, imported data.

**Savings goal** (optional): name and amount, progress from the real account gold. The forecast uses
the average daily external net (no transfers, starting states or adjustments) of up to 28 full days,
needs at least 7 and a positive average; otherwise it says why there is none.

## Migration from Mailer (0.8–0.9 Finances)

Runs at login, versioned (`migrations.mailer`), safe to run again (every old entry is remembered by its
key and id; nothing is imported twice). Old entries become *imported* history (income by their old
kind: AH sale → Auction House, transfer → Own transfer, …) and are counted only with *All characters*,
never in the daily average or forecast. Old daily totals of trimmed entries are kept as totals.
Entries after the first import are not taken from the old table (Mailer 1.0.0 no longer writes it).
An old key with a full name is assigned to that character when it logs in; a key with only a first
name ("Ngc-" from WoW Forever) is **never guessed**: Settings → Imported data lets you assign it.
When everything is imported, `NgcFarmDB.modules.mailer.finance` is removed and `financeMoved` notes
where it went. The old period setting is carried over; the old per-character goal is not (it was AH
sales per week or month, a different measure).

## Module interface

```lua
if NgcFinancesAPI and NgcFinancesAPI.Available() then
    NgcFinancesAPI.Describe({amount = -500, category = 'purchase', description = 'Bought X', source = 'mymodule'})
end
NgcFinancesAPI.Open('history', {char = guid})       -- 'overview' | 'characters' | 'history' | 'settings'
NgcFinancesAPI.FindCharacter('Ada Bank', realm)     -- {name, full, realm, faction, class, exact} or nil
NgcFinancesAPI.AccountGold()                        -- on characters, in transit (copper)
```

A module describes a change it causes; it never keeps a copy of the history. Nothing breaks when
NgcFarm Finances is not installed.

## Saved data

`NgcFinancesDB` (account): `schema`, `settings`, `chars[guid]`, `tx` (details), `days[guid][day]`
(daily totals by category, transfers, adjustments, closing balance), `transfers`, `excluded`,
`selected`, `legacy` (imported keys not assigned yet), `migrations`, `ui`. Days are realm days.
No per-frame work: events, hooks and cached reports.

## Installation

Copy the `NgcFarm Finances` folder (from the release zip) into
`World of Warcraft/_forever_/Interface/AddOns/` and restart the game.

## Development

- Tests (mocked client, Python `lupa`): `python tools/test_finances.py` (module) and
  `python tools/test_with_ngcfarm.py` (the page inside NgcFarm's window; needs `../NgcFarm`).
- Icon: `python tools/make_icon.py <NgcFarm>/curseforge/logo.png`.
- Release zip: `python tools/build_release.py` → `release/NgcFarm_Finances-<version>.zip`.
