# CurseForge project page

Text to paste into the CurseForge project form. Not part of the addon download.

## Name
Blood Tithe

## Summary
Guild PvP kill quotas: every member owes a tithe of kills each period. Track who has paid and who still owes.

## Suggested categories
- Main: PvP
- Additional: Guild, Chat & Communication

## License
MIT License

## Logo
`media/logo.png` (400×400)

## Description (paste below this line)

---

# Blood Tithe

**Your guild demands blood.** Blood Tithe sets a PvP kill quota for every member of your guild: the *tithe*. Each period, members pay it with honorable kills or killing blows, and the whole guild can see who has paid and who still owes.

## Features

- **Automatic kill tracking**: honorable kills and killing blows on enemy players are counted for you. Both are always recorded, so officers can switch which one counts without anyone losing progress.
- **Guild roster**: every member's progress for the current period, with paid and owing status.
- **Kill popup**: an alert card whenever your tithe goes up, naming the player you killed in their class colour, with a progress bar filling toward your quota. When you finish, a gold *Tithe Paid!* version appears.
- **Officer-controlled rules**: quota, period (daily, weekly or monthly), counted kill type, reset day and hour, which ranks may edit the rules, and which ranks are exempt.
- **Automatic guild sync**: progress and rules are shared through hidden addon messages. Members who log in later catch up from a guildmate, including missed history.
- **Wall of Shame and leaderboards**: see who missed the last tithe and who leads this period, last period and all time.
- **Reminders**: a reminder at login, plus warnings 24 hours and 2 hours before the reset if you still owe.
- **Officer reports**: post current standings or last period's results to officer or guild chat with one command.
- **Minimap button**: your progress, time until reset, and how many guildmates have paid at a glance.

## Getting started

Everyone in the guild who should be tracked needs the addon installed. Officers set the rules with `/tithe config`. The default is 25 honorable kills per week, resetting Monday 00:00 UTC.

## Commands

| Command | What it does |
|---|---|
| `/tithe` | Open the roster |
| `/tithe status` | Your progress and time until reset |
| `/tithe config` | Edit the guild rules (officers) |
| `/tithe sync` | Ask online guildmates to resend their data |
| `/tithe shame` | Open the Wall of Shame |
| `/tithe top` | Open the leaderboards |
| `/tithe report` | Post standings to officer chat (add `guild` for guild chat) |
| `/tithe report last` | Post last period's results (add `guild` for guild chat) |
| `/tithe popup` | Turn the kill popup on or off (`/tithe popup test` to preview it) |
| `/tithe minimap` | Show or hide the minimap button |

## Notes

- Killing blows are counted from the combat log. If the game client restricts combat log access, Blood Tithe falls back to honorable kills only and tells you so.
- Source code and issue tracker: https://github.com/georgievgabe/BloodTithe
