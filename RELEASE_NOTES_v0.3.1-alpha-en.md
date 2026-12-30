# MFL DDZ v0.3.1-alpha

## Highlights

- Added automatic replay recording for completed rounds. Browse recent and favorite replays from the lobby, or open a round from the scoreboard.
- Added step-by-step replay controls, trick navigation, and seat switching. Each hand now reflects the selected move, including in older replays.
- Added a configurable local replay limit. Favorites are kept when older replays are cleared automatically.
- Added read-only spectating with seat switching. AI-only matches allow direct entry, while games with human players require unanimous approval.
- Fixed local server startup, room creation and joining, and returning to the lobby or live table after a replay.
- Improved V4 teammate coordination in six-player games.
- Expanded Android support to ARMv7 and x86-64 alongside ARM64 in a single APK.
- Fixed AI-only spectator matches so a new round starts automatically five seconds after the previous round ends.

## Validation

- Core tests passed.
- UI tests passed.
- ENet networking tests passed.
- Linux AppImage, Windows x86_64 ZIP, Android APK, and `SHA256SUMS.txt` were rebuilt.
