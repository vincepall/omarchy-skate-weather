# Skate Weather (`vince.skate-weather`)

An Omarchy shell bar widget and keyboard-driven panel that scores skating conditions (`0–100`) with dry-ground awareness, hourly drying & best-window forecasts, 7-day outlook, and ranked skate spots.

## Features

- **Dry-ground skate score (0–100):** Factors in today's rain, yesterday's rain, and how fast concrete dries based on temperature, sunshine, relative humidity, and wind.
- **Hourly drying & dynamic best skate window:** Simulates surface moisture hour-by-hour across all 7 days, respecting real local sunrise/sunset (DST-aware) plus optional per-spot floodlight cutoffs (e.g. lit until `23:00`).
- **Interactive 7-day forecast:** Click any day to switch the main view to that day's score, best window, breakdown, and spot rankings.
- **Ranked saved spots:** Save up to 12 spots, tag each as **Outdoor**, **Covered**, or **Indoor**, set floodlight hours, and rank them from best to lowest score.
- **Customizable preferences:** Choose `°C` or `°F`, set your preferred Min/Max skating temperatures, toggle 30-minute auto-refresh, and enable optional once-a-day Prime (`80+`) notifications.
- **Keyboard friendly:** `j`/`k` (or Up/Down) to switch spots, `r` to refresh, `s` for Settings, `h`/`l` (or Left/Right) to switch neighboring bar panels, `Esc` to go back/close. Summon via `omarchy-shell shell toggle vince.skate-weather`.

## Installation

```bash
omarchy plugin add https://github.com/vincepall/omarchy-skate-weather --enable
omarchy bar put vince.skate-weather --section center
```

## Removal

```bash
omarchy plugin remove vince.skate-weather
rm -f ~/.local/state/omarchy/skate-weather.json
```

## External Dependencies

- `curl` (included with Omarchy) — HTTPS requests to Open-Meteo and `geo.omarchy.org`
- `python3` (included with Omarchy) — atomic JSON writes to `~/.local/state/omarchy/skate-weather.json`
- `omarchy-notification-send` (included with Omarchy) — optional once-a-day Prime (`80+`) notifications when enabled in Settings
- [Open-Meteo Forecast & Geocoding APIs](https://open-meteo.com/) — free public HTTPS weather & location search APIs (no API key required)
- `https://geo.omarchy.org/` — Omarchy's IP-based location detection for the "Current location" button

## Network & Privacy

- Saves user spots and preferences locally in `~/.local/state/omarchy/skate-weather.json` without modifying Omarchy system configs.
- Periodic 30-minute auto-refresh can be enabled or disabled in Settings.
- All network responses use fixed HTTPS endpoints with strict timeouts and size limits; all dynamic text is rendered as plain text.

## Attribution & License

- Weather data by [Open-Meteo.com](https://open-meteo.com/) ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)).
- Licensed under the [MIT License](LICENSE).
