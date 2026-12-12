.pragma library

var MAX_SPOTS = 12
var MAX_NAME_LEN = 64
var MAX_REGION_LEN = 80
var MAX_SEARCH_RESULTS = 6
var VALID_SPOT_TYPES = { outdoor: true, covered: true, indoor: true }

function clamp(v, lo, hi) {
  var n = Number(v)
  if (!isFinite(n)) return lo
  return Math.max(lo, Math.min(hi, n))
}

// Neutralizes markup-shaped text before passing dynamic strings to shared
// Omarchy components whose internal Text.textFormat the plugin cannot set,
// or before displaying notifications.
function sanitizeText(value, maxLen) {
  var limit = maxLen || 120
  var s = String(value === undefined || value === null ? "" : value)
  s = s.replace(/[\x00-\x1F\x7F]/g, " ")
  s = s.replace(/[<>]/g, "")
  s = s.replace(/\s+/g, " ").replace(/^\s+|\s+$/g, "")
  if (s.length > limit) s = s.slice(0, limit)
  return s
}

function normalizeSpotType(value) {
  var t = String(value || "outdoor").toLowerCase()
  return VALID_SPOT_TYPES[t] ? t : "outdoor"
}

// Accepts "" (daylight only) or "HH:MM" between 17:00 and 24:00 (e.g. "23:00").
function normalizeLightsUntil(value) {
  var s = String(value || "").replace(/^\s+|\s+$/g, "")
  if (!s) return ""
  var m = /^(\d{1,2})(?::(\d{2}))?$/.exec(s)
  if (!m) return ""
  var h = parseInt(m[1], 10)
  var min = m[2] !== undefined ? parseInt(m[2], 10) : 0
  if (!isFinite(h) || !isFinite(min) || h < 17 || h > 24 || min < 0 || min > 59) return ""
  if (h === 24 && min > 0) min = 0
  return (h < 10 ? "0" : "") + h + ":" + (min < 10 ? "0" : "") + min
}

function hhmmToMinutes(hhmm) {
  var m = /^(\d{1,2}):(\d{2})$/.exec(String(hhmm || ""))
  if (!m) return -1
  return parseInt(m[1], 10) * 60 + parseInt(m[2], 10)
}

function validCoord(lat, lon) {
  var la = Number(lat)
  var lo = Number(lon)
  return isFinite(la) && isFinite(lo) && Math.abs(la) <= 90 && Math.abs(lo) <= 180
}

function spotIdFor(lat, lon) {
  return Number(lat).toFixed(4) + "," + Number(lon).toFixed(4)
}

function normalizeTempRange(minC, maxC) {
  var lo = isFinite(Number(minC)) ? Math.round(clamp(Number(minC), -5, 35)) : 15
  var hi = isFinite(Number(maxC)) ? Math.round(clamp(Number(maxC), 5, 45)) : 28
  if (hi < lo + 2) hi = Math.min(45, lo + 2)
  if (lo > hi - 2) lo = Math.max(-5, hi - 2)
  return { minTempC: lo, maxTempC: hi }
}

function defaultState() {
  return {
    unit: "C",
    autoRefresh: true,
    notifyPrime: false,
    idealTempMinC: 15,
    idealTempMaxC: 28,
    activeSpotId: "",
    spots: []
  }
}

function parseStateFile(raw) {
  var fallback = defaultState()
  if (!raw || String(raw).length > 65536) return fallback
  try {
    var data = JSON.parse(String(raw))
    if (!data || typeof data !== "object") return fallback

    var unit = String(data.unit || "C").toUpperCase() === "F" ? "F" : "C"
    var autoRefresh = data.autoRefresh !== false
    var notifyPrime = data.notifyPrime === true
    var range = normalizeTempRange(data.idealTempMinC, data.idealTempMaxC)
    var spots = []
    var seen = {}
    if (Array.isArray(data.spots)) {
      for (var i = 0; i < data.spots.length && spots.length < MAX_SPOTS; i++) {
        var s = data.spots[i]
        if (!s || typeof s !== "object") continue
        if (!validCoord(s.latitude, s.longitude)) continue
        var lat = Math.round(Number(s.latitude) * 10000) / 10000
        var lon = Math.round(Number(s.longitude) * 10000) / 10000
        var id = spotIdFor(lat, lon)
        if (seen[id]) continue
        seen[id] = true
        var name = sanitizeText(s.name, MAX_NAME_LEN)
        if (!name) continue
        spots.push({
          id: id,
          name: name,
          region: sanitizeText(s.region || "", MAX_REGION_LEN),
          latitude: lat,
          longitude: lon,
          spotType: normalizeSpotType(s.spotType),
          lightsUntil: normalizeLightsUntil(s.lightsUntil)
        })
      }
    }

    var activeSpotId = sanitizeText(data.activeSpotId || "", 40)
    if (activeSpotId && !seen[activeSpotId]) {
      activeSpotId = spots.length > 0 ? spots[0].id : ""
    }

    return {
      unit: unit,
      autoRefresh: autoRefresh,
      notifyPrime: notifyPrime,
      idealTempMinC: range.minTempC,
      idealTempMaxC: range.maxTempC,
      activeSpotId: activeSpotId,
      spots: spots
    }
  } catch (e) {
    return fallback
  }
}

function serializeState(state) {
  var range = normalizeTempRange(state ? state.idealTempMinC : 15, state ? state.idealTempMaxC : 28)
  var safe = {
    unit: (state && state.unit === "F") ? "F" : "C",
    autoRefresh: !(state && state.autoRefresh === false),
    notifyPrime: !!(state && state.notifyPrime === true),
    idealTempMinC: range.minTempC,
    idealTempMaxC: range.maxTempC,
    activeSpotId: state && state.activeSpotId ? String(state.activeSpotId) : "",
    spots: []
  }
  var list = (state && Array.isArray(state.spots)) ? state.spots : []
  for (var i = 0; i < list.length && safe.spots.length < MAX_SPOTS; i++) {
    var s = list[i]
    if (!s || !validCoord(s.latitude, s.longitude)) continue
    safe.spots.push({
      id: spotIdFor(s.latitude, s.longitude),
      name: sanitizeText(s.name, MAX_NAME_LEN),
      region: sanitizeText(s.region || "", MAX_REGION_LEN),
      latitude: Math.round(Number(s.latitude) * 10000) / 10000,
      longitude: Math.round(Number(s.longitude) * 10000) / 10000,
      spotType: normalizeSpotType(s.spotType),
      lightsUntil: normalizeLightsUntil(s.lightsUntil)
    })
  }
  return JSON.stringify(safe, null, 2)
}

function parseDetectedLocation(raw) {
  if (!raw || String(raw).length > 16384) return null
  try {
    var data = JSON.parse(String(raw))
    if (!data || typeof data !== "object") return null
    if (!validCoord(data.latitude, data.longitude)) return null
    var lat = Math.round(Number(data.latitude) * 10000) / 10000
    var lon = Math.round(Number(data.longitude) * 10000) / 10000
    var name = sanitizeText(data.name || data.city || "Current location", MAX_NAME_LEN)
    var region = sanitizeText(data.country || "", MAX_REGION_LEN)
    return {
      id: spotIdFor(lat, lon),
      name: name,
      region: region,
      latitude: lat,
      longitude: lon,
      spotType: "outdoor",
      lightsUntil: "",
      isAuto: true
    }
  } catch (e) {
    return null
  }
}

function parseGeocodingResults(raw) {
  if (!raw || String(raw).length > 131072) return []
  try {
    var data = JSON.parse(String(raw))
    var results = data && Array.isArray(data.results) ? data.results : []
    var out = []
    var seen = {}
    for (var i = 0; i < results.length && out.length < MAX_SEARCH_RESULTS; i++) {
      var r = results[i]
      if (!r || !validCoord(r.latitude, r.longitude)) continue
      var name = sanitizeText(r.name, MAX_NAME_LEN)
      if (!name) continue
      var lat = Math.round(Number(r.latitude) * 10000) / 10000
      var lon = Math.round(Number(r.longitude) * 10000) / 10000
      var id = spotIdFor(lat, lon)
      if (seen[id]) continue
      seen[id] = true
      var parts = []
      if (r.admin1) parts.push(sanitizeText(r.admin1, 40))
      if (r.country) parts.push(sanitizeText(r.country, 40))
      out.push({
        id: id,
        name: name,
        region: parts.join(", "),
        latitude: lat,
        longitude: lon,
        spotType: "outdoor",
        lightsUntil: ""
      })
    }
    return out
  } catch (e) {
    return []
  }
}

function celsiusToFahrenheit(c) {
  return (Number(c) * 9 / 5) + 32
}

function displayTempValue(c, unit) {
  var n = Number(c)
  if (!isFinite(n)) return null
  return Math.round(unit === "F" ? celsiusToFahrenheit(n) : n)
}

function formatTemp(c, unit, fmt) {
  var val = displayTempValue(c, unit)
  if (val === null) return "--"
  var numStr = typeof fmt === "function" ? fmt(val) : String(val)
  return numStr + "°" + (unit === "F" ? "F" : "C")
}

function formatBareTemp(c, unit, fmt) {
  var val = displayTempValue(c, unit)
  if (val === null) return "--"
  var numStr = typeof fmt === "function" ? fmt(val) : String(val)
  return numStr + "°"
}

function formatMm(mm, fmt) {
  var n = Number(mm)
  if (!isFinite(n) || n < 0) n = 0
  var rounded = Math.round(n * 10) / 10
  var numStr = typeof fmt === "function" ? fmt(rounded, rounded % 1 === 0 ? 0 : 1) : String(rounded)
  return numStr + " mm"
}

function formatWind(kmh, unit, fmt) {
  var n = Number(kmh)
  if (!isFinite(n) || n < 0) n = 0
  var val = Math.round(unit === "F" ? (n * 0.621371) : n)
  var numStr = typeof fmt === "function" ? fmt(val) : String(val)
  return numStr + (unit === "F" ? " mph" : " km/h")
}

// WMO weather code to Nerd Font Material Design icon glyph
function iconForWeatherCode(code) {
  var c = Number(code)
  if (!isFinite(c)) return "󰖕"
  if (c === 0) return "󰖙"
  if (c === 1 || c === 2) return "󰖕"
  if (c === 3) return "󰖐"
  if (c === 45 || c === 48) return "󰖑"
  if ((c >= 51 && c <= 65) || (c >= 80 && c <= 81)) return "󰖗"
  if (c === 66 || c === 67 || c === 82) return "󰖖"
  if ((c >= 71 && c <= 77) || c === 85 || c === 86) return "󰖘"
  if (c >= 95 && c <= 99) return "󰖓"
  return "󰖕"
}

function spotTypeIcon(spotType) {
  var t = normalizeSpotType(spotType)
  if (t === "indoor") return "󰾁"
  if (t === "covered") return "󱄫"
  return "󰍎"
}

function tierForScore(score) {
  if (score >= 80) return "prime"
  if (score >= 60) return "good"
  if (score >= 40) return "fair"
  return "poor"
}

function tempComfortPenalty(skateTemp, minTempC, maxTempC) {
  var range = normalizeTempRange(minTempC, maxTempC)
  var lo = range.minTempC
  var hi = range.maxTempC
  if (skateTemp >= lo && skateTemp <= hi) return 0
  if (skateTemp < lo) {
    var below = lo - skateTemp
    if (below <= 5) return below * 2.5
    if (below <= 10) return 12.5 + (below - 5) * 4.0
    return 32.5 + (below - 10) * 5.0
  }
  var above = skateTemp - hi
  if (above <= 5) return above * 3.0
  return 15.0 + (above - 5) * 5.0
}

function windComfortPenalty(windMaxKmh, windGustsKmh) {
  var w = Math.max(0, Number(windMaxKmh) || 0)
  var g = Math.max(w, Number(windGustsKmh) || w)
  var p = 0
  if (w > 22) p += (w - 22) * 0.8
  if (g > 32) p += (g - 32) * 0.45
  return clamp(p, 0, 22)
}

// Computes the 0-100 Skate Weather score for a single day.
// Supports spotType: "outdoor" | "covered" | "indoor".
function computeSkateScore(params) {
  var spotType = normalizeSpotType(params.spotType)
  var precipToday = Math.max(0, Number(params.precipToday) || 0)
  var precipProbToday = clamp(params.precipProbToday || 0, 0, 100)
  var precipYesterday = Math.max(0, Number(params.precipYesterday) || 0)
  var tempMax = isFinite(Number(params.tempMax)) ? Number(params.tempMax) : 20
  var tempMin = isFinite(Number(params.tempMin)) ? Number(params.tempMin) : tempMax - 6
  var sunshineHours = clamp(Number(params.sunshineHours) || 0, 0, 16)
  var humidityMean = isFinite(Number(params.humidityMean)) ? clamp(Number(params.humidityMean), 5, 100) : 60
  var windMaxKmh = Math.max(0, Number(params.windMaxKmh) || 0)
  var windGustsKmh = Math.max(windMaxKmh, Number(params.windGustsKmh) || windMaxKmh)
  var weatherCode = isFinite(Number(params.weatherCode)) ? Number(params.weatherCode) : 0
  var skateTemp = tempMax * 0.75 + tempMin * 0.25

  // Indoor skateparks stay dry & sheltered regardless of weather outside.
  if (spotType === "indoor") {
    var travelPenalty = (weatherCode >= 95 || precipToday >= 20 || windGustsKmh >= 65) ? 6 : 0
    var indoorScore = Math.round(clamp(96 - travelPenalty, 0, 100))
    return {
      score: indoorScore,
      tier: tierForScore(indoorScore),
      ground: "dry",
      skateTemp: Math.round(skateTemp * 10) / 10,
      dryingPower: 1.0,
      windPenalty: 0
    }
  }

  // Wind penalty applies to both outdoor and covered spots (slightly reduced under cover).
  var windPenalty = windComfortPenalty(windMaxKmh, windGustsKmh) * (spotType === "covered" ? 0.6 : 1.0)
  var tempPenalty = tempComfortPenalty(skateTemp, params.idealTempMinC, params.idealTempMaxC)

  // Covered spots (bridges, roofs, parking decks) avoid direct rain and yesterday's puddles,
  // with only a small splash penalty during heavy wind-driven rain.
  if (spotType === "covered") {
    var splashPenalty = (precipToday >= 8.0 && windGustsKmh >= 35) ? 10 : (precipToday >= 4.0 && windGustsKmh >= 40 ? 6 : 0)
    var coveredScore = Math.round(clamp(100 - splashPenalty - tempPenalty - windPenalty, 0, 100))
    return {
      score: coveredScore,
      tier: tierForScore(coveredScore),
      ground: splashPenalty > 0 ? "drying" : "dry",
      skateTemp: Math.round(skateTemp * 10) / 10,
      dryingPower: 1.0,
      windPenalty: Math.round(windPenalty)
    }
  }

  // Outdoor spot scoring:
  // 1. Today's rain penalty
  var todayRainPenalty = 0
  if (precipToday >= 5.0) {
    todayRainPenalty = clamp(75 + (precipToday - 5.0) * 1.5, 75, 92)
  } else if (precipToday >= 1.5) {
    todayRainPenalty = 55 + ((precipToday - 1.5) / 3.5) * 20
  } else if (precipToday >= 0.3) {
    todayRainPenalty = 35 + ((precipToday - 0.3) / 1.2) * 20
  } else if (precipToday > 0.05) {
    todayRainPenalty = 12 + ((precipToday - 0.05) / 0.25) * 23
  } else if (precipProbToday >= 50) {
    todayRainPenalty = ((precipProbToday - 50) / 50) * 15
  }

  if (weatherCode >= 95) {
    todayRainPenalty = Math.max(todayRainPenalty, 78)
  } else if ((weatherCode >= 71 && weatherCode <= 77) || weatherCode === 85 || weatherCode === 86 || weatherCode === 66 || weatherCode === 67) {
    todayRainPenalty = Math.max(todayRainPenalty, 70)
  }

  // 2. Yesterday's rain (wet ground) modulated by heat, sun, humidity, and breeze
  var baseYesterdayPenalty = 0
  if (precipYesterday >= 8.0) {
    baseYesterdayPenalty = clamp(48 + (precipYesterday - 8.0) * 1.0, 48, 62)
  } else if (precipYesterday >= 2.0) {
    baseYesterdayPenalty = 32 + ((precipYesterday - 2.0) / 6.0) * 16
  } else if (precipYesterday > 0.15) {
    baseYesterdayPenalty = 14 + ((precipYesterday - 0.15) / 1.85) * 18
  }

  var tempDry = clamp((tempMax - 10) / 20, 0, 1)
  var sunDry = clamp(sunshineHours / 8, 0, 1)
  var rhDry = clamp((95 - humidityMean) / 55, 0, 1)
  var windDry = clamp((windMaxKmh - 5) / 20, 0, 1)
  var dryingPower = 0.35 * tempDry + 0.20 * sunDry + 0.30 * rhDry + 0.15 * windDry
  if (humidityMean > 85) {
    dryingPower *= clamp((105 - humidityMean) / 20, 0.2, 1.0)
  }
  var yesterdayRainPenalty = baseYesterdayPenalty * (1 - 0.78 * dryingPower)

  var score = Math.round(clamp(100 - todayRainPenalty - yesterdayRainPenalty - tempPenalty - windPenalty, 0, 100))

  // Ground status
  var ground = "dry"
  if (precipToday >= 0.3 || (weatherCode >= 61 && weatherCode <= 86)) {
    ground = "wet"
  } else if (yesterdayRainPenalty >= 22) {
    ground = "damp"
  } else if (yesterdayRainPenalty >= 8 || precipToday > 0.05) {
    ground = "drying"
  }

  return {
    score: score,
    tier: tierForScore(score),
    ground: ground,
    skateTemp: Math.round(skateTemp * 10) / 10,
    dryingPower: Math.round(dryingPower * 100) / 100,
    windPenalty: Math.round(windPenalty)
  }
}

// Extracts "HH:MM" from an ISO local timestamp like "2026-12-12T14:00".
function extractHHMM(isoStr) {
  var s = String(isoStr || "")
  var idx = s.indexOf("T")
  return idx >= 0 ? s.slice(idx + 1, idx + 6) : ""
}

function extractHourNum(isoStr) {
  var hhmm = extractHHMM(isoStr)
  var h = parseInt(hhmm.slice(0, 2), 10)
  return isFinite(h) ? h : 12
}

// Runs a continuous hourly concrete-moisture & skate-score simulation across
// all available hours (yesterday through day +7) so overnight rain carries
// accurately into the next morning.
function simulateHourly(hourly, spotType, prefs) {
  var type = normalizeSpotType(spotType)
  var pMin = prefs ? prefs.idealTempMinC : 15
  var pMax = prefs ? prefs.idealTempMaxC : 28
  if (!hourly || !Array.isArray(hourly.time) || hourly.time.length === 0) {
    return []
  }

  var times = hourly.time
  var temps = hourly.temperature_2m || []
  var precips = hourly.precipitation || []
  var rhs = hourly.relative_humidity_2m || []
  var winds = hourly.wind_speed_10m || []
  var codes = hourly.weather_code || []

  var moisture = 0
  var out = []

  for (var i = 0; i < times.length; i++) {
    var p = Math.max(0, Number(precips[i]) || 0)
    var t = isFinite(Number(temps[i])) ? Number(temps[i]) : 18
    var rh = isFinite(Number(rhs[i])) ? clamp(Number(rhs[i]), 5, 100) : 60
    var w = Math.max(0, Number(winds[i]) || 0)
    var code = Number(codes[i]) || 0

    if (type === "outdoor") {
      if (p > 0.05) {
        moisture = Math.min(6.0, moisture + p)
      } else {
        var tempDry = clamp((t - 8) / 22, 0, 1)
        var rhDry = clamp((95 - rh) / 55, 0, 1)
        var windDry = clamp((w - 4) / 20, 0, 1)
        var evap = (0.10 + 0.42 * tempDry + 0.38 * rhDry + 0.20 * windDry) * (rh > 85 ? 0.35 : 1.0)
        moisture = Math.max(0, moisture - evap)
      }
    } else {
      moisture = 0
    }

    var rainPen = (type === "outdoor" && p > 0.05) ? clamp(35 + p * 22, 35, 92) : 0
    var dampPen = (type === "outdoor" && p <= 0.05) ? clamp(moisture * 18, 0, 55) : 0
    var tPen = tempComfortPenalty(t, pMin, pMax)
    var wPen = windComfortPenalty(w, w * 1.25) * (type === "covered" ? 0.6 : 1.0)
    var stormPen = (type === "outdoor" && code >= 95) ? 75 : 0
    var hScore = Math.round(clamp(100 - Math.max(rainPen, stormPen) - dampPen - tPen - wPen, 0, 100))

    var iso = String(times[i] || "")
    out.push({
      time: iso,
      date: iso.slice(0, 10),
      hhmm: extractHHMM(iso),
      hour: extractHourNum(iso),
      precip: p,
      moisture: Math.round(moisture * 100) / 100,
      score: hScore
    })
  }
  return out
}

// Finds the best skate window and drying time for a specific date (`dateStr`),
// respecting that day's sunrise/sunset daylight and any spot `lightsUntil`.
function computeWindowForDate(hourEntries, dateStr, currentTimeStr, spotType, sunriseStr, sunsetStr, lightsUntil) {
  var type = normalizeSpotType(spotType)
  var lights = normalizeLightsUntil(lightsUntil)
  var sunsetHHMM = extractHHMM(sunsetStr)
  var sunriseHHMM = extractHHMM(sunriseStr)
  if (type === "indoor") {
    return {
      mode: "indoor",
      dryAt: "",
      bestStart: "09:00",
      bestEnd: "21:00",
      bestAvgScore: 96,
      currentlyDry: true,
      sunsetHHMM: sunsetHHMM,
      lightsUntil: ""
    }
  }
  if (!Array.isArray(hourEntries) || hourEntries.length === 0) return null

  var sunriseMin = hhmmToMinutes(sunriseHHMM)
  if (sunriseMin < 0) sunriseMin = 7 * 60 + 30
  var sunsetMin = hhmmToMinutes(sunsetHHMM)
  if (sunsetMin < 0) sunsetMin = 18 * 60
  var lightsEndMin = hhmmToMinutes(lights)
  var visibleStartMin = Math.min(sunriseMin, lightsEndMin > 0 ? 7 * 60 : sunriseMin)
  var visibleEndMin = Math.max(sunsetMin + 20, lightsEndMin)

  var curDate = String(currentTimeStr || "").slice(0, 10)
  var curMin = hhmmToMinutes(extractHHMM(currentTimeStr))
  var isToday = (curDate !== "" && dateStr === curDate)

  var dayHours = []
  for (var i = 0; i < hourEntries.length; i++) {
    var e = hourEntries[i]
    if (e.date !== dateStr) continue
    var hrMin = hhmmToMinutes(e.hhmm)
    if (isToday && curMin >= 0 && hrMin < curMin - 59) continue
    dayHours.push({
      hhmm: e.hhmm,
      hrMin: hrMin,
      precip: e.precip,
      moisture: e.moisture,
      score: e.score,
      hasLight: hrMin >= visibleStartMin && hrMin < visibleEndMin
    })
  }
  if (dayHours.length === 0) return null

  // For a future day, check morning visibility start for initial moisture; for today, check now
  var refEntry = dayHours[0]
  if (!isToday) {
    for (var r = 0; r < dayHours.length; r++) {
      if (dayHours[r].hasLight) {
        refEntry = dayHours[r]
        break
      }
    }
  }
  var startsDry = !refEntry || (refEntry.moisture <= 0.15 && refEntry.precip <= 0.05)

  var dryAt = ""
  if (!startsDry) {
    for (var j = 0; j < dayHours.length; j++) {
      if (dayHours[j].hrMin < refEntry.hrMin) continue
      if (dayHours[j].moisture <= 0.15 && dayHours[j].precip <= 0.05) {
        dryAt = dayHours[j].hhmm
        break
      }
    }
  }

  // Find the best 2-hour lit seed (>= 50 avg), then expand left and right
  // across all contiguous lit hours that stay within 10 points of the peak
  // (and >= 50), so great days show the full skateable window rather than
  // capping at 3 hours.
  var bestSeedAvg = -1
  var bestSeedIdx = -1
  for (var s = 0; s + 2 <= dayHours.length; s++) {
    if (!dayHours[s].hasLight || !dayHours[s + 1].hasLight) continue
    var avg2 = (dayHours[s].score + dayHours[s + 1].score) / 2
    if (avg2 > bestSeedAvg) {
      bestSeedAvg = avg2
      bestSeedIdx = s
    }
  }

  var bestStart = ""
  var bestEnd = ""
  var bestAvg = 0
  if (bestSeedIdx >= 0 && bestSeedAvg >= 50) {
    var peakScore = Math.max(dayHours[bestSeedIdx].score, dayHours[bestSeedIdx + 1].score)
    var threshold = Math.max(50, Math.round(peakScore - 10))
    var winStart = bestSeedIdx
    var winEnd = bestSeedIdx + 1
    while (winStart > 0 && dayHours[winStart - 1].hasLight && dayHours[winStart - 1].score >= threshold) {
      winStart--
    }
    while (winEnd + 1 < dayHours.length && dayHours[winEnd + 1].hasLight && dayHours[winEnd + 1].score >= threshold) {
      winEnd++
    }
    var sum = 0
    for (var w = winStart; w <= winEnd; w++) sum += dayHours[w].score
    bestAvg = Math.round(sum / (winEnd - winStart + 1))

    bestStart = dayHours[winStart].hhmm
    var endIdx = winEnd + 1
    if (endIdx < dayHours.length) {
      bestEnd = dayHours[endIdx].hhmm
    } else {
      var lastHr = Math.min(24, Math.floor(dayHours[dayHours.length - 1].hrMin / 60) + 1)
      bestEnd = (lastHr < 10 ? "0" : "") + lastHr + ":00"
    }
  }

  return {
    mode: type,
    dryAt: dryAt,
    bestStart: bestStart,
    bestEnd: bestEnd,
    bestAvgScore: bestAvg,
    currentlyDry: startsDry,
    sunsetHHMM: sunsetHHMM,
    lightsUntil: lights
  }
}

// Backwards-compatible helper used by tests
function analyzeHourlyWindow(hourly, currentTimeStr, spotType, sunriseStr, sunsetStr, lightsUntil) {
  var entries = simulateHourly(hourly, spotType)
  var targetDate = String(currentTimeStr || "").slice(0, 10)
  if (!targetDate && entries.length > 0) targetDate = entries[entries.length - 1].date
  return computeWindowForDate(entries, targetDate, currentTimeStr, spotType, sunriseStr, sunsetStr, lightsUntil)
}

// Parses a single Open-Meteo response object (with past_days=1, forecast_days=8,
// past_hours=24, forecast_hours=24) into { today, forecast: [7 days], ... }.
function parseSingleForecast(obj, spotType, lightsUntil, prefs) {
  if (!obj || typeof obj !== "object" || !obj.daily || !Array.isArray(obj.daily.time)) {
    return null
  }
  var type = normalizeSpotType(spotType)
  var pMin = prefs ? prefs.idealTempMinC : 15
  var pMax = prefs ? prefs.idealTempMaxC : 28
  var daily = obj.daily
  var times = daily.time
  if (times.length < 2) return null

  var maxArr = daily.temperature_2m_max || []
  var minArr = daily.temperature_2m_min || []
  var precipArr = daily.precipitation_sum || []
  var probArr = daily.precipitation_probability_max || []
  var sunArr = daily.sunshine_duration || []
  var rhArr = daily.relative_humidity_2m_mean || []
  var windArr = daily.wind_speed_10m_max || []
  var gustArr = daily.wind_gusts_10m_max || []
  var codeArr = daily.weather_code || []
  var sunriseArr = daily.sunrise || []
  var sunsetArr = daily.sunset || []

  var currentTime = (obj.current && obj.current.time) ? String(obj.current.time) : ""
  var hourEntries = simulateHourly(obj.hourly, type, { idealTempMinC: pMin, idealTempMaxC: pMax })

  var days = []
  for (var i = 1; i < times.length && days.length < 8; i++) {
    var dateStr = sanitizeText(times[i], 16)
    var precipToday = Number(precipArr[i]) || 0
    var precipYesterday = Number(precipArr[i - 1]) || 0
    var tempMax = Number(maxArr[i])
    var tempMin = Number(minArr[i])
    var precipProb = Number(probArr[i]) || 0
    var sunSec = Number(sunArr[i]) || 0
    var humidityMean = isFinite(Number(rhArr[i])) ? clamp(Number(rhArr[i]), 5, 100) : 60
    var windMaxKmh = Math.max(0, Number(windArr[i]) || 0)
    var windGustsKmh = Math.max(windMaxKmh, Number(gustArr[i]) || windMaxKmh)
    var code = Number(codeArr[i]) || 0

    var scored = computeSkateScore({
      spotType: type,
      precipToday: precipToday,
      precipProbToday: precipProb,
      precipYesterday: precipYesterday,
      tempMax: tempMax,
      tempMin: tempMin,
      sunshineHours: sunSec / 3600,
      humidityMean: humidityMean,
      windMaxKmh: windMaxKmh,
      windGustsKmh: windGustsKmh,
      weatherCode: code,
      idealTempMinC: pMin,
      idealTempMaxC: pMax
    })

    var dayWindow = computeWindowForDate(
      hourEntries,
      dateStr,
      currentTime,
      type,
      sunriseArr[i] || "",
      sunsetArr[i] || "",
      lightsUntil
    )

    days.push({
      date: dateStr,
      tempMax: isFinite(tempMax) ? tempMax : 20,
      tempMin: isFinite(tempMin) ? tempMin : 14,
      precipToday: Math.max(0, precipToday),
      precipYesterday: Math.max(0, precipYesterday),
      precipProb: clamp(precipProb, 0, 100),
      sunshineHours: Math.round((sunSec / 3600) * 10) / 10,
      humidity: Math.round(humidityMean),
      windMaxKmh: Math.round(windMaxKmh),
      windGustsKmh: Math.round(windGustsKmh),
      weatherCode: code,
      icon: iconForWeatherCode(code),
      score: scored.score,
      tier: scored.tier,
      ground: scored.ground,
      dryingPower: scored.dryingPower,
      windowInfo: dayWindow
    })
  }

  if (days.length === 0) return null

  var currentTemp = null
  var currentHumidity = days[0].humidity
  var currentWindKmh = days[0].windMaxKmh
  var currentCode = days[0].weatherCode
  if (obj.current && isFinite(Number(obj.current.temperature_2m))) {
    currentTemp = Number(obj.current.temperature_2m)
    if (isFinite(Number(obj.current.relative_humidity_2m))) {
      currentHumidity = Math.round(clamp(Number(obj.current.relative_humidity_2m), 5, 100))
    }
    if (isFinite(Number(obj.current.wind_speed_10m))) {
      currentWindKmh = Math.round(Math.max(0, Number(obj.current.wind_speed_10m)))
    }
    if (isFinite(Number(obj.current.weather_code))) {
      currentCode = Number(obj.current.weather_code)
    }
  }

  return {
    today: days[0],
    forecast: days.slice(1, 8),
    currentTemp: currentTemp,
    currentHumidity: currentHumidity,
    currentWindKmh: currentWindKmh,
    currentIcon: iconForWeatherCode(currentCode),
    windowInfo: days[0].windowInfo
  }
}

// Parses Open-Meteo response for 1 or N spots.
function parseBatchForecast(raw, spots, prefs) {
  if (!raw || String(raw).length > 1048576 || !Array.isArray(spots) || spots.length === 0) {
    return {}
  }
  try {
    var parsed = JSON.parse(String(raw))
    var list = Array.isArray(parsed) ? parsed : [parsed]
    var out = {}
    for (var i = 0; i < spots.length && i < list.length; i++) {
      var spot = spots[i]
      if (!spot || !spot.id) continue
      var report = parseSingleForecast(list[i], spot.spotType, spot.lightsUntil, prefs)
      if (report) out[spot.id] = report
    }
    return out
  } catch (e) {
    return {}
  }
}

function buildOpenMeteoUrl(spots) {
  if (!Array.isArray(spots) || spots.length === 0) return ""
  var lats = []
  var lons = []
  for (var i = 0; i < spots.length && i < MAX_SPOTS; i++) {
    var s = spots[i]
    if (!s || !validCoord(s.latitude, s.longitude)) continue
    lats.push(String(Number(s.latitude).toFixed(4)))
    lons.push(String(Number(s.longitude).toFixed(4)))
  }
  if (lats.length === 0) return ""
  return "https://api.open-meteo.com/v1/forecast"
    + "?latitude=" + lats.join(",")
    + "&longitude=" + lons.join(",")
    + "&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_sum,precipitation_probability_max,sunshine_duration,relative_humidity_2m_mean,wind_speed_10m_max,wind_gusts_10m_max,sunrise,sunset"
    + "&hourly=temperature_2m,precipitation,relative_humidity_2m,wind_speed_10m,weather_code"
    + "&current=temperature_2m,relative_humidity_2m,wind_speed_10m,weather_code"
    + "&past_days=1"
    + "&forecast_days=8"
    + "&timezone=auto"
}

function rankSpots(spots, reportsById, dayOffset) {
  var offset = parseInt(dayOffset, 10) || 0
  var ranked = []
  if (!Array.isArray(spots)) return ranked
  var map = reportsById || {}
  for (var i = 0; i < spots.length; i++) {
    var s = spots[i]
    if (!s || !s.id) continue
    var r = map[s.id] || null
    var dayObj = null
    var tempC = null
    if (r) {
      if (offset > 0 && Array.isArray(r.forecast) && offset - 1 < r.forecast.length) {
        dayObj = r.forecast[offset - 1]
        tempC = dayObj ? dayObj.tempMax : null
      } else {
        dayObj = r.today || null
        tempC = r.currentTemp !== null ? r.currentTemp : (dayObj ? dayObj.tempMax : null)
      }
    }
    ranked.push({
      id: s.id,
      name: s.name,
      region: s.region || "",
      latitude: s.latitude,
      longitude: s.longitude,
      spotType: normalizeSpotType(s.spotType),
      lightsUntil: normalizeLightsUntil(s.lightsUntil),
      score: dayObj ? dayObj.score : -1,
      tier: dayObj ? dayObj.tier : "none",
      ground: dayObj ? dayObj.ground : "",
      tempC: tempC,
      icon: dayObj ? dayObj.icon : "󰖕",
      hasData: !!dayObj
    })
  }
  ranked.sort(function(a, b) {
    if (b.score !== a.score) return b.score - a.score
    return a.name.localeCompare(b.name)
  })
  return ranked
}

function dayLabel(dateString, formatter) {
  if (!dateString) return ""
  var parts = String(dateString).split("-")
  if (parts.length !== 3) return dateString
  var d = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]), 12, 0, 0)
  if (isNaN(d.getTime())) return dateString
  if (typeof formatter === "function") return formatter(d)
  return ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][d.getDay()]
}
