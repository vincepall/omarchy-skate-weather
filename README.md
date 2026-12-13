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

- **Explicit location choice first:** When no spots are saved, the plugin makes **no automatic network or geolocation requests** on startup. Network lookups begin only after you either add a spot in Settings or explicitly click **Detect location / Use current location (`󰆤`)**.
- **Destinations and data sent:**
  - `https://geo.omarchy.org/` — contacted **only** when you click **Detect location** or **Use current location (`󰆤`)**; receives your network IP address to return an approximate city name and coordinates.
  - `https://api.open-meteo.com/v1/forecast` — receives your chosen spot coordinates (`latitude`, `longitude`) to fetch daily and hourly weather forecasts.
  - `https://geocoding-api.open-meteo.com/v1/search` — contacted **only** when you type in the Settings spot search box; receives the place search text you enter.
- Saves user spots and preferences locally in `~/.local/state/omarchy/skate-weather.json` without modifying Omarchy system configs.
- Periodic 30-minute auto-refresh can be enabled or disabled in Settings.
- All network responses use fixed HTTPS endpoints with strict timeouts and size limits; all dynamic text is rendered as plain text.

## Attribution & License

- Weather data by [Open-Meteo.com](https://open-meteo.com/) ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)).
- Licensed under the [MIT License](LICENSE).
