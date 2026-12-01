# Blood Tithe

A World of Warcraft addon for guild PvP kill quotas. Every member owes the guild a set number of kills each period: the **tithe**. Blood Tithe tracks each member's progress, shares it across the guild automatically, and shows who has paid and who still owes.

## Features

- **Automatic kill tracking**: counts honorable kills and killing blows on enemy players. Both are always recorded, so officers can switch which one counts without anyone losing progress.
- **Guild-wide roster**: see every member's progress for the current period, with paid / owing status.
- **Officer-controlled rules**: quota, period length (daily, weekly or monthly), counted kill type, reset day and hour (UTC), which ranks can edit the rules, and which ranks are exempt.
- **Guild sync**: progress and rules are shared over hidden addon messages. Members who log in later catch up from one online guildmate, including missed history.
- **History, Wall of Shame and leaderboards**: finished periods are archived so you can see who missed the tithe and who topped the charts this period, last period and all time.
- **Kill popup**: an alert card in the style of the game's achievement and loot toasts whenever your count goes up. It names the player you killed (in their class colour) and shows a tithe progress bar filling up, with a gold version when your tithe is paid. Hover over it to keep it on screen, or click to dismiss it.
- **Reminders**: a reminder at login, and warnings 24 hours and 2 hours before the period resets if you still owe.
- **Officer reports**: post current standings or last period's results to officer or guild chat.
- **Optional announcements**: officers can turn on an automatic guild chat message when someone pays their tithe.
- **Minimap button**: shows your progress, time until reset and how many guildmates have paid. The icon turns red while you still owe.

## Installation

1. Go to the [**latest release**](https://github.com/georgievgabe/BloodTithe/releases/latest) and download `BloodTithe-<version>.zip` under **Assets**.
2. Extract it into your WoW AddOns directory. You should end up with:
   ```
   World of Warcraft/<game version>/Interface/AddOns/BloodTithe/BloodTithe.toc
   ```
3. Restart the game, then enable **Blood Tithe** in the AddOns list on the character select screen.

> **Don't use the green "Code → Download ZIP" button.** It gives you a folder called `BloodTithe-main`, and WoW ignores any addon whose folder name doesn't match its `.toc` file, so the addon won't show up at all. If you already did this, rename the folder to `BloodTithe`.

Every guild member who should be tracked needs the addon installed.

## Usage

| Command | What it does |
|---|---|
| `/tithe` | Open the roster window |
| `/tithe status` | Show your progress and time until the period resets |
| `/tithe config` | Edit the guild rules (officers) |
| `/tithe sync` | Ask online guildmates to resend their data |
| `/tithe shame` | Open the Wall of Shame |
| `/tithe top` | Open the leaderboards |
| `/tithe report` | Post current standings to officer chat (`/tithe report guild` for guild chat) |
| `/tithe report last` | Post last period's results (`/tithe report last guild` for guild chat) |
| `/tithe minimap` | Show or hide the minimap button |
| `/tithe popup` | Turn the kill popup on or off |
| `/tithe popup test` | Preview the kill popup (`/tithe popup test paid` for the "Tithe Paid!" version) |

`/bloodtithe` works as an alias for `/tithe`.

**Minimap button:** left-click opens the roster, right-click opens the guild rules, and dragging moves the button around the minimap.

## Guild rules

By default, only the Guild Master and the rank directly below can change the rules. The defaults are:

| Setting | Default |
|---|---|
| Quota | 25 kills |
| Period | Weekly |
| Counted kills | Honorable kills |
| Weekly reset | Monday, 00:00 UTC |
| Exempt ranks | None |
| Guild chat announcements | Off |

Rules changes spread to everyone in the guild through sync, and the most recent edit wins. Periods are based on server time (UTC), so every member agrees on when a period starts and ends.

## Notes

- Killing blows are counted from the combat log. If a client restricts combat log access for addons, Blood Tithe falls back to honorable kills only and tells you so.
- Data is saved in `BloodTitheDB` (shared by your account, per guild) and `BloodTitheCharDB` (per character).

## License

MIT. See [LICENSE](LICENSE).

## Version

0.4.0
