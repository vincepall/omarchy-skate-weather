import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

BarWidget {
  id: root
  moduleName: "vince.skate-weather"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // Optional preview override for `omarchy agent look plugin --set previewScore=88`
  property int previewScore: -1

  // KeyboardPanel / Bar.findPanelWidget contract for hotkey summon & panel switching
  property bool opened: false
  property bool popoutSwitchClosing: false
  property bool settingsOpen: false
  property bool guideExpanded: false
  property bool usingCurrentLocation: false

  // Persisted plugin configuration (never named `state` — collides with Item.state)
  property var pluginConfig: Model.defaultState()
  property var detectedSpot: null
  property var reportsById: ({})
  property string lastRawForecast: ""
  property var lastForecastSpots: []
  property bool fetchingWeather: false
  property bool detectingLocation: false
  property bool configLoaded: false
  property int selectedDayOffset: 0
  property string lastNotifiedDate: ""

  // Geocoding search state inside Settings
  property string searchQuery: ""
  property string searchPending: ""
  property string searchActive: ""
  property bool searchingPlaces: false
  property var searchResults: []

  readonly property string statePath: Quickshell.env("HOME") + "/.local/state/omarchy/skate-weather.json"
  readonly property string userAgent: "omarchy-shell-skate-weather (+https://github.com/omacom/omarchy)"

  readonly property string unit: pluginConfig.unit === "F" ? "F" : "C"
  readonly property bool autoRefreshEnabled: pluginConfig.autoRefresh !== false
  readonly property bool notifyPrimeEnabled: pluginConfig.notifyPrime === true
  readonly property int idealTempMinC: pluginConfig.idealTempMinC !== undefined ? pluginConfig.idealTempMinC : 15
  readonly property int idealTempMaxC: pluginConfig.idealTempMaxC !== undefined ? pluginConfig.idealTempMaxC : 28
  readonly property var savedSpots: Array.isArray(pluginConfig.spots) ? pluginConfig.spots : []

  readonly property var effectiveSpots: {
    var list = savedSpots.slice()
    if (detectedSpot) {
      var found = false
      for (var i = 0; i < list.length; i++) {
        if (list[i].id === detectedSpot.id) {
          found = true
          break
        }
      }
      if (!found && (list.length === 0 || usingCurrentLocation)) {
        list.push(detectedSpot)
      }
    }
    return list
  }

  readonly property var activeSpot: {
    if (usingCurrentLocation && detectedSpot) return detectedSpot
    var list = effectiveSpots
    if (list.length === 0) return null
    var targetId = pluginConfig.activeSpotId || ""
    for (var i = 0; i < list.length; i++) {
      if (list[i].id === targetId) return list[i]
    }
    return list[0]
  }

  readonly property var activeReport: activeSpot && reportsById[activeSpot.id] ? reportsById[activeSpot.id] : null
  readonly property var todayData: activeReport ? activeReport.today : null
  readonly property var forecastDays: activeReport && Array.isArray(activeReport.forecast) ? activeReport.forecast : []
  readonly property bool viewingFutureDay: selectedDayOffset > 0 && selectedDayOffset <= forecastDays.length
  readonly property var heroData: viewingFutureDay ? forecastDays[selectedDayOffset - 1] : todayData
  readonly property var heroWindowInfo: heroData ? heroData.windowInfo : (activeReport ? activeReport.windowInfo : null)
  readonly property var rankedSpots: Model.rankSpots(savedSpots, reportsById, viewingFutureDay ? selectedDayOffset : 0)

  readonly property int displayScore: previewScore >= 0 ? Math.max(0, Math.min(100, previewScore))
    : (todayData ? todayData.score : -1)

  readonly property string barLabel: displayScore >= 0
    ? ("󱓂 " + Commons.I18n.formatNumber(displayScore))
    : "󱓂"

  readonly property string barTooltip: {
    if (previewScore >= 0) {
      return strings.t("bar.tooltip")
        .arg("Preview")
        .arg(Commons.I18n.formatNumber(displayScore))
        .arg(tierLabel(Model.tierForScore(displayScore)))
    }
    if (todayData && activeSpot) {
      return strings.t("bar.tooltip")
        .arg(Model.sanitizeText(activeSpot.name, 48))
        .arg(Commons.I18n.formatNumber(todayData.score))
        .arg(tierLabel(todayData.tier))
    }
    if (fetchingWeather || detectingLocation) return strings.t("bar.tooltipLoading")
    return strings.t("bar.tooltipEmpty")
  }

  function open() {
    popoutSwitchClosing = false
    opened = true
    if (!activeReport && !fetchingWeather) fetchAllWeather()
  }

  function close() {
    popoutSwitchClosing = false
    opened = false
    settingsOpen = false
    selectedDayOffset = 0
  }

  function closeForPopoutSwitch() {
    popoutSwitchClosing = true
    opened = false
    settingsOpen = false
    selectedDayOffset = 0
  }

  function toggle() {
    if (opened) close()
    else open()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root, direction)
    return false
  }

  function cycleSpotSelection(delta) {
    var list = root.rankedSpots
    if (list.length < 2) return
    var curId = root.activeSpot ? root.activeSpot.id : ""
    var idx = 0
    for (var i = 0; i < list.length; i++) {
      if (list[i].id === curId) {
        idx = i
        break
      }
    }
    var next = (idx + delta + list.length) % list.length
    root.selectSpot(list[next].id)
  }

  function tierLabel(tier) {
    if (tier === "prime") return strings.t("tier.prime")
    if (tier === "good") return strings.t("tier.good")
    if (tier === "fair") return strings.t("tier.fair")
    return strings.t("tier.poor")
  }

  function groundLabel(ground) {
    if (ground === "wet") return strings.t("ground.wet")
    if (ground === "damp") return strings.t("ground.damp")
    if (ground === "drying") return strings.t("ground.drying")
    return strings.t("ground.dry")
  }

  function groundIcon(ground) {
    if (ground === "wet") return "󰖖"
    if (ground === "damp") return "󰖌"
    if (ground === "drying") return "󰖕"
    return "󰖍"
  }

  function spotTypeLabel(spotType) {
    var t = Model.normalizeSpotType(spotType)
    if (t === "indoor") return strings.t("spotType.indoor")
    if (t === "covered") return strings.t("spotType.covered")
    return strings.t("spotType.outdoor")
  }

  function scoreColor(tier) {
    if (tier === "prime") return Commons.Color.accent
    if (tier === "good") return Commons.Color.popups.text
    if (tier === "fair") return Commons.Color.warning
    return Commons.Color.urgent
  }

  function windowSummaryText(info) {
    if (!info) return ""
    if (info.mode === "indoor") return strings.t("today.windowIndoor")
    if (info.dryAt && info.bestStart && info.bestEnd) {
      return strings.t("today.windowDryAndBest").arg(info.dryAt).arg(info.bestStart).arg(info.bestEnd)
    }
    if (info.bestStart && info.bestEnd) {
      return strings.t("today.windowBest").arg(info.bestStart).arg(info.bestEnd)
    }
    if (info.dryAt) {
      return strings.t("today.windowDryAt").arg(info.dryAt)
    }
    return strings.t("today.windowNone")
  }

  function formatDayName(dateString) {
    var locale = Qt.locale(Commons.I18n.formatLocale)
    return Model.dayLabel(dateString, function(d) {
      return locale.standaloneDayName(d.getDay(), Locale.ShortFormat)
    })
  }

  function formatLongDayName(dateString) {
    var locale = Qt.locale(Commons.I18n.formatLocale)
    return Model.dayLabel(dateString, function(d) {
      return locale.standaloneDayName(d.getDay(), Locale.LongFormat)
    })
  }

  function formatTemp(c) {
    return Model.formatTemp(c, root.unit, Commons.I18n.formatNumber)
  }

  function formatBareTemp(c) {
    return Model.formatBareTemp(c, root.unit, Commons.I18n.formatNumber)
  }

  function formatMm(mm) {
    return Model.formatMm(mm, Commons.I18n.formatNumber)
  }

  function formatWind(kmh) {
    return Model.formatWind(kmh, root.unit, Commons.I18n.formatNumber)
  }

  function scoringPrefs() {
    return { idealTempMinC: root.idealTempMinC, idealTempMaxC: root.idealTempMaxC }
  }

  function recomputeCachedForecast() {
    if (!root.lastRawForecast || !Array.isArray(root.lastForecastSpots) || root.lastForecastSpots.length === 0) return
    var parsed = Model.parseBatchForecast(root.lastRawForecast, root.lastForecastSpots, root.scoringPrefs())
    if (Object.keys(parsed).length > 0) {
      root.reportsById = parsed
    }
  }

  function saveConfig(nextConfig) {
    var merged = {
      unit: nextConfig.unit !== undefined ? nextConfig.unit : root.unit,
      autoRefresh: nextConfig.autoRefresh !== undefined ? nextConfig.autoRefresh : root.autoRefreshEnabled,
      notifyPrime: nextConfig.notifyPrime !== undefined ? nextConfig.notifyPrime : root.notifyPrimeEnabled,
      idealTempMinC: nextConfig.idealTempMinC !== undefined ? nextConfig.idealTempMinC : root.idealTempMinC,
      idealTempMaxC: nextConfig.idealTempMaxC !== undefined ? nextConfig.idealTempMaxC : root.idealTempMaxC,
      activeSpotId: nextConfig.activeSpotId !== undefined ? nextConfig.activeSpotId : (root.pluginConfig.activeSpotId || ""),
      spots: nextConfig.spots !== undefined ? nextConfig.spots : root.savedSpots
    }
    pluginConfig = merged
    var payload = Model.serializeState(merged)
    saveProc.command = [
      "python3", "-c",
      "import os, pathlib, sys; p = pathlib.Path(sys.argv[1]); p.parent.mkdir(parents=True, exist_ok=True); tmp = p.with_suffix('.tmp'); tmp.write_text(sys.argv[2], encoding='utf-8'); os.replace(tmp, p)",
      root.statePath,
      payload
    ]
    saveProc.running = true
  }

  function adjustIdealTemp(which, deltaC) {
    var nextMin = root.idealTempMinC
    var nextMax = root.idealTempMaxC
    if (which === "min") {
      nextMin = Math.max(-5, Math.min(nextMax - 2, nextMin + deltaC))
    } else {
      nextMax = Math.min(45, Math.max(nextMin + 2, nextMax + deltaC))
    }
    if (nextMin === root.idealTempMinC && nextMax === root.idealTempMaxC) return
    saveConfig({ idealTempMinC: nextMin, idealTempMaxC: nextMax })
    recomputeCachedForecast()
  }

  function setUnit(nextUnit) {
    var u = nextUnit === "F" ? "F" : "C"
    if (u === root.unit) return
    saveConfig({
      unit: u,
      autoRefresh: root.autoRefreshEnabled,
      notifyPrime: root.notifyPrimeEnabled,
      activeSpotId: root.pluginConfig.activeSpotId || "",
      spots: root.savedSpots
    })
  }

  function toggleAutoRefresh() {
    saveConfig({
      unit: root.unit,
      autoRefresh: !root.autoRefreshEnabled,
      notifyPrime: root.notifyPrimeEnabled,
      activeSpotId: root.pluginConfig.activeSpotId || "",
      spots: root.savedSpots
    })
  }

  function toggleNotifyPrime() {
    saveConfig({
      unit: root.unit,
      autoRefresh: root.autoRefreshEnabled,
      notifyPrime: !root.notifyPrimeEnabled,
      activeSpotId: root.pluginConfig.activeSpotId || "",
      spots: root.savedSpots
    })
  }

  function useCurrentLocation() {
    usingCurrentLocation = true
    selectedDayOffset = 0
    if (detectedSpot) {
      if (!reportsById[detectedSpot.id]) fetchAllWeather()
    } else {
      detectLocation()
    }
  }

  function selectSpot(spotId) {
    usingCurrentLocation = false
    saveConfig({
      unit: root.unit,
      autoRefresh: root.autoRefreshEnabled,
      notifyPrime: root.notifyPrimeEnabled,
      activeSpotId: String(spotId || ""),
      spots: root.savedSpots
    })
  }

  function lightsLabel(lightsUntil) {
    var l = Model.normalizeLightsUntil(lightsUntil)
    return l ? l : strings.t("lights.daylight")
  }

  function cycleSpotLights(spotId) {
    var order = ["", "21:00", "22:00", "23:00", "24:00"]
    var nextSpots = []
    for (var i = 0; i < root.savedSpots.length; i++) {
      var s = root.savedSpots[i]
      if (s.id === spotId) {
        var cur = Model.normalizeLightsUntil(s.lightsUntil)
        var idx = order.indexOf(cur)
        var nextLights = order[(idx + 1) % order.length]
        nextSpots.push({
          id: s.id,
          name: s.name,
          region: s.region,
          latitude: s.latitude,
          longitude: s.longitude,
          spotType: Model.normalizeSpotType(s.spotType),
          lightsUntil: nextLights
        })
      } else {
        nextSpots.push(s)
      }
    }
    saveConfig({
      unit: root.unit,
      autoRefresh: root.autoRefreshEnabled,
      notifyPrime: root.notifyPrimeEnabled,
      activeSpotId: root.pluginConfig.activeSpotId || "",
      spots: nextSpots
    })
    Qt.callLater(root.fetchAllWeather)
  }

  function cycleSpotType(spotId) {
    var order = ["outdoor", "covered", "indoor"]
    var nextSpots = []
    for (var i = 0; i < root.savedSpots.length; i++) {
      var s = root.savedSpots[i]
      if (s.id === spotId) {
        var cur = Model.normalizeSpotType(s.spotType)
        var nextType = order[(order.indexOf(cur) + 1) % order.length]
        nextSpots.push({
          id: s.id,
          name: s.name,
          region: s.region,
          latitude: s.latitude,
          longitude: s.longitude,
          spotType: nextType,
          lightsUntil: Model.normalizeLightsUntil(s.lightsUntil)
        })
      } else {
        nextSpots.push(s)
      }
    }
    saveConfig({
      unit: root.unit,
      autoRefresh: root.autoRefreshEnabled,
      notifyPrime: root.notifyPrimeEnabled,
      activeSpotId: root.pluginConfig.activeSpotId || "",
      spots: nextSpots
    })
    Qt.callLater(root.fetchAllWeather)
  }

  function addSpot(place) {
    if (!place || !Model.validCoord(place.latitude, place.longitude)) return
    var nextSpots = root.savedSpots.slice()
    var exists = false
    for (var i = 0; i < nextSpots.length; i++) {
      if (nextSpots[i].id === place.id) {
        exists = true
        break
      }
    }
    if (!exists) {
      if (nextSpots.length >= Model.MAX_SPOTS) return
      nextSpots.push({
        id: place.id,
        name: Model.sanitizeText(place.name, Model.MAX_NAME_LEN),
        region: Model.sanitizeText(place.region || "", Model.MAX_REGION_LEN),
        latitude: place.latitude,
        longitude: place.longitude,
        spotType: Model.normalizeSpotType(place.spotType),
        lightsUntil: Model.normalizeLightsUntil(place.lightsUntil)
      })
    }
    usingCurrentLocation = false
    saveConfig({
      unit: root.unit,
      autoRefresh: root.autoRefreshEnabled,
      notifyPrime: root.notifyPrimeEnabled,
      activeSpotId: place.id,
      spots: nextSpots
    })
    searchResults = []
    searchQuery = ""
    Qt.callLater(root.fetchAllWeather)
  }

  function removeSpot(spotId) {
    var nextSpots = []
    for (var i = 0; i < root.savedSpots.length; i++) {
      if (root.savedSpots[i].id !== spotId) nextSpots.push(root.savedSpots[i])
    }
    var nextActive = root.pluginConfig.activeSpotId || ""
    if (nextActive === spotId) {
      nextActive = nextSpots.length > 0 ? nextSpots[0].id : ""
    }
    saveConfig({
      unit: root.unit,
      autoRefresh: root.autoRefreshEnabled,
      notifyPrime: root.notifyPrimeEnabled,
      activeSpotId: nextActive,
      spots: nextSpots
    })
    if (nextSpots.length > 0 || root.usingCurrentLocation) {
      Qt.callLater(root.fetchAllWeather)
    } else {
      root.reportsById = ({})
    }
  }

  function isSpotSaved(spotId) {
    for (var i = 0; i < savedSpots.length; i++) {
      if (savedSpots[i].id === spotId) return true
    }
    return false
  }

  function maybeNotifyPrime() {
    if (!root.notifyPrimeEnabled || root.previewScore >= 0) return
    var best = null
    if (root.rankedSpots.length > 0 && root.rankedSpots[0].hasData) {
      best = root.rankedSpots[0]
    } else if (root.activeSpot && root.todayData) {
      best = { name: root.activeSpot.name, score: root.todayData.score, ground: root.todayData.ground }
    }
    if (!best || best.score < 80) return
    var todayKey = Qt.formatDate(new Date(), "yyyy-MM-dd")
    if (root.lastNotifiedDate === todayKey) return
    root.lastNotifiedDate = todayKey

    var safeName = Model.sanitizeText(best.name, 48)
    var title = Model.sanitizeText(strings.t("notify.title"), 64)
    var body = Model.sanitizeText(
      strings.t("notify.body")
        .arg(safeName)
        .arg(Commons.I18n.formatNumber(best.score))
        .arg(root.groundLabel(best.ground)),
      160
    )
    notifyProc.command = ["omarchy-notification-send", title, body]
    notifyProc.running = true
  }

  function detectLocation() {
    if (geoDetectProc.running) return
    detectingLocation = true
    geoDetectProc.running = true
  }

  function fetchAllWeather() {
    if (previewScore >= 0) return
    var spots = root.effectiveSpots
    if (spots.length === 0) return
    var url = Model.buildOpenMeteoUrl(spots)
    if (!url) return
    weatherProc.pendingSpots = spots.slice()
    weatherProc.running = false
    weatherProc.command = [
      "curl", "-fsS", "--max-time", "10", "--max-filesize", "1048576",
      "-A", root.userAgent, url
    ]
    fetchingWeather = true
    weatherProc.running = true
  }

  function requestSearch(queryText) {
    var q = Model.sanitizeText(queryText, 64)
    if (q.length < 2) {
      searchResults = []
      searchingPlaces = false
      return
    }
    searchPending = q
    if (!geocodeProc.running) startSearch()
  }

  function startSearch() {
    searchActive = searchPending
    searchingPlaces = true
    var url = "https://geocoding-api.open-meteo.com/v1/search?name="
      + encodeURIComponent(searchActive)
      + "&count=6&language=en&format=json"
    geocodeProc.command = [
      "curl", "-fsS", "--max-time", "6", "--max-filesize", "131072",
      "-A", root.userAgent, url
    ]
    geocodeProc.running = true
  }

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  FileView {
    id: stateFile
    path: root.statePath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      root.pluginConfig = Model.parseStateFile(text())
      root.configLoaded = true
      if (root.savedSpots.length > 0) {
        root.fetchAllWeather()
      }
    }
    onLoadFailed: {
      root.pluginConfig = Model.defaultState()
      root.configLoaded = true
    }
  }

  Process { id: saveProc }
  Process { id: notifyProc }

  Process {
    id: geoDetectProc
    command: ["curl", "-fsS", "--max-time", "5", "--max-filesize", "16384", "https://geo.omarchy.org/"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.detectingLocation = false
        var parsed = Model.parseDetectedLocation(text)
        if (parsed) {
          root.detectedSpot = parsed
          root.fetchAllWeather()
        }
      }
    }
  }

  Process {
    id: weatherProc
    property var pendingSpots: []
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.fetchingWeather = false
        var parsed = Model.parseBatchForecast(text, weatherProc.pendingSpots, root.scoringPrefs())
        if (Object.keys(parsed).length > 0) {
          root.lastRawForecast = text
          root.lastForecastSpots = weatherProc.pendingSpots.slice()
          root.reportsById = parsed
          root.maybeNotifyPrime()
        }
      }
    }
    onExited: function(exitCode) {
      if (exitCode !== 0) root.fetchingWeather = false
    }
  }

  Process {
    id: geocodeProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.searchingPlaces = false
        root.searchResults = root.settingsOpen ? Model.parseGeocodingResults(text) : []
        if (root.searchPending !== root.searchActive && root.searchPending.length >= 2) {
          Qt.callLater(root.startSearch)
        }
      }
    }
    onExited: function(exitCode) {
      if (exitCode !== 0) root.searchingPlaces = false
    }
  }

  Timer {
    id: searchDebounce
    interval: 320
    onTriggered: root.requestSearch(root.searchQuery)
  }

  Timer {
    id: refreshTimer
    interval: 30 * 60 * 1000
    running: root.autoRefreshEnabled && root.previewScore < 0 && root.effectiveSpots.length > 0
    repeat: true
    onTriggered: root.fetchAllWeather()
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.barLabel
    active: root.opened
    tooltipText: root.barTooltip
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.fetchAllWeather()
      } else {
        root.toggle()
      }
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    bar: root.bar
    owner: root
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(368))
    contentHeight: panel.fittedContentHeight(
      root.settingsOpen ? settingsColumn.implicitHeight : mainColumn.implicitHeight,
      Style.space(620)
    )

    FocusScope {
      id: keyCatcher
      anchors.fill: parent
      focus: true

      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Escape) {
          if (root.settingsOpen) root.settingsOpen = false
          else if (root.selectedDayOffset > 0) root.selectedDayOffset = 0
          else root.close()
          event.accepted = true
          return
        }
        // Let the search TextField consume character keys while editing
        if (spotSearchField.activeFocus) return

        var navKey = Util.readingKey(event)
        if (event.key === Qt.Key_J || event.key === Qt.Key_Down) {
          if (!root.settingsOpen) root.cycleSpotSelection(1)
          event.accepted = true
        } else if (event.key === Qt.Key_K || event.key === Qt.Key_Up) {
          if (!root.settingsOpen) root.cycleSpotSelection(-1)
          event.accepted = true
        } else if (event.key === Qt.Key_R) {
          root.fetchAllWeather()
          event.accepted = true
        } else if (event.key === Qt.Key_S) {
          root.settingsOpen = !root.settingsOpen
          if (root.settingsOpen) {
            root.searchQuery = ""
            root.searchResults = []
          }
          event.accepted = true
        } else if (navKey === Qt.Key_Left || event.key === Qt.Key_H) {
          if (root.switchPanel(-1)) event.accepted = true
        } else if (navKey === Qt.Key_Right || event.key === Qt.Key_L) {
          if (root.switchPanel(1)) event.accepted = true
        }
      }

      // --- MAIN FORECAST & RANKING VIEW ---
      Column {
        id: mainColumn
        width: parent.width
        spacing: Style.space(10)
        visible: !root.settingsOpen

        // Header row: active spot on left, refresh + settings on top-right
        RowLayout {
          width: parent.width
          spacing: Style.space(6)

          PlainText {
            text: "󱓂"
            font.pixelSize: Style.font.iconLarge
            color: root.heroData ? root.scoreColor(root.heroData.tier) : Commons.Color.accent
          }

          Column {
            Layout.fillWidth: true
            spacing: Style.space(1)

            Row {
              width: parent.width
              spacing: Style.space(5)

              PlainText {
                text: root.activeSpot ? root.activeSpot.name : strings.t("plugin.title")
                font.pixelSize: Style.font.title
                font.bold: true
              }

              PlainText {
                visible: !!(root.activeSpot && Model.normalizeSpotType(root.activeSpot.spotType) !== "outdoor")
                anchors.verticalCenter: parent.verticalCenter
                text: root.activeSpot ? (Model.spotTypeIcon(root.activeSpot.spotType) + " " + root.spotTypeLabel(root.activeSpot.spotType)) : ""
                font.pixelSize: Style.font.caption
                color: Commons.Color.accent
              }
            }

            PlainText {
              width: parent.width
              visible: !!(root.activeSpot && root.activeSpot.region)
              text: root.activeSpot ? root.activeSpot.region : ""
              font.pixelSize: Style.font.caption
              color: Commons.Color.muted
            }
          }

          Button {
            iconText: "󰆤"
            active: root.usingCurrentLocation
            tooltipText: strings.t("header.currentLocationTooltip")
            horizontalPadding: Style.space(6)
            verticalPadding: Style.space(4)
            onClicked: root.useCurrentLocation()
          }

          Button {
            iconText: "󰑐"
            iconSpinning: root.fetchingWeather
            tooltipText: strings.t("header.refreshTooltip")
            horizontalPadding: Style.space(6)
            verticalPadding: Style.space(4)
            onClicked: root.fetchAllWeather()
          }

          Button {
            iconText: "󰒓"
            tooltipText: strings.t("header.settingsTooltip")
            horizontalPadding: Style.space(6)
            verticalPadding: Style.space(4)
            onClicked: {
              root.settingsOpen = true
              root.searchQuery = ""
              root.searchResults = []
            }
          }
        }

        // Selected Day Skate Score Hero (Today or clicked forecast day)
        Column {
          width: parent.width
          spacing: Style.space(6)
          visible: root.heroData !== null

          // Day selector banner when viewing a future forecast day
          RowLayout {
            width: parent.width
            spacing: Style.space(6)
            visible: root.viewingFutureDay

            PlainText {
              Layout.fillWidth: true
              text: root.heroData ? root.formatLongDayName(root.heroData.date) : ""
              font.pixelSize: Style.font.caption
              font.bold: true
              color: Commons.Color.accent
            }

            Button {
              iconText: "󰁍"
              text: strings.t("today.backToToday")
              fontSize: Style.font.caption
              iconSize: Style.font.iconSmall
              horizontalPadding: Style.space(6)
              verticalPadding: Style.space(2)
              onClicked: root.selectedDayOffset = 0
            }
          }

          RowLayout {
            width: parent.width
            spacing: Style.space(10)

            Row {
              spacing: Style.space(3)
              PlainText {
                text: root.heroData ? Commons.I18n.formatNumber(root.heroData.score) : "--"
                font.pixelSize: Style.font.displayLarge
                font.bold: true
                color: root.heroData ? root.scoreColor(root.heroData.tier) : Commons.Color.popups.text
              }
              PlainText {
                anchors.baseline: parent.children[0].baseline
                text: strings.t("today.scoreOf")
                font.pixelSize: Style.font.bodySmall
                color: Commons.Color.muted
              }
            }

            Column {
              Layout.fillWidth: true
              spacing: Style.space(2)

              PlainText {
                width: parent.width
                text: root.heroData ? root.tierLabel(root.heroData.tier) : ""
                font.pixelSize: Style.font.subtitle
                font.bold: true
                color: root.heroData ? root.scoreColor(root.heroData.tier) : Commons.Color.popups.text
              }

              Flow {
                width: parent.width
                spacing: Style.space(8)

                PlainText {
                  text: root.heroData
                    ? (root.viewingFutureDay
                        ? (root.heroData.icon + " " + root.formatBareTemp(root.heroData.tempMin) + " / " + root.formatTemp(root.heroData.tempMax))
                        : ((root.activeReport ? root.activeReport.currentIcon : root.heroData.icon) + " " + root.formatTemp(
                            root.activeReport && root.activeReport.currentTemp !== null ? root.activeReport.currentTemp : root.heroData.tempMax
                          )))
                    : ""
                  font.pixelSize: Style.font.bodySmall
                }
                PlainText {
                  visible: root.heroData !== null
                  text: root.heroData
                    ? ("󰖎 " + Commons.I18n.formatNumber(
                        (!root.viewingFutureDay && root.activeReport && root.activeReport.currentHumidity !== null)
                          ? root.activeReport.currentHumidity
                          : root.heroData.humidity
                      ) + "%")
                    : ""
                  font.pixelSize: Style.font.bodySmall
                  color: Commons.Color.muted
                }
                PlainText {
                  visible: root.heroData !== null
                  text: root.heroData
                    ? ("󰖝 " + root.formatWind(
                        (!root.viewingFutureDay && root.activeReport && root.activeReport.currentWindKmh !== null)
                          ? root.activeReport.currentWindKmh
                          : root.heroData.windMaxKmh
                      ))
                    : ""
                  font.pixelSize: Style.font.bodySmall
                  color: Commons.Color.muted
                }
                PlainText {
                  text: root.heroData ? (root.groundIcon(root.heroData.ground) + " " + root.groundLabel(root.heroData.ground)) : ""
                  font.pixelSize: Style.font.bodySmall
                  color: root.heroData && root.heroData.ground === "dry" ? Commons.Color.accent : Commons.Color.muted
                }
              }
            }
          }

          // Visual score bar
          Rectangle {
            width: parent.width
            height: Style.space(5)
            radius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, height / 2) : 0
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

            Rectangle {
              height: parent.height
              width: root.heroData ? Math.max(Style.space(4), parent.width * (root.heroData.score / 100)) : 0
              radius: parent.radius
              color: root.heroData ? root.scoreColor(root.heroData.tier) : Commons.Color.accent

              Behavior on width {
                NumberAnimation {
                  duration: Style.duration(220)
                  easing.type: Easing.Bezier
                  easing.bezierCurve: Style.easeOut
                }
              }
            }
          }

          // Best skate window / drying timeline pill (for Today or selected forecast day!)
          Rectangle {
            width: parent.width
            height: windowRow.implicitHeight + Style.space(8)
            visible: root.heroWindowInfo !== null
            radius: Style.cornerRadius
            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05)

            RowLayout {
              id: windowRow
              anchors.fill: parent
              anchors.leftMargin: Style.space(8)
              anchors.rightMargin: Style.space(8)
              spacing: Style.space(6)

              PlainText {
                text: root.heroWindowInfo && root.heroWindowInfo.mode === "indoor" ? "󰾁" : "󰅐"
                font.pixelSize: Style.font.iconSmall
                color: Commons.Color.accent
              }

              PlainText {
                Layout.fillWidth: true
                text: root.windowSummaryText(root.heroWindowInfo)
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              PlainText {
                visible: !!(root.heroWindowInfo && root.heroWindowInfo.mode !== "indoor" && (root.heroWindowInfo.lightsUntil || root.heroWindowInfo.sunsetHHMM))
                text: root.heroWindowInfo
                  ? (root.heroWindowInfo.lightsUntil
                      ? ("󰛩 " + root.heroWindowInfo.lightsUntil)
                      : ("󰖚 " + root.heroWindowInfo.sunsetHHMM))
                  : ""
                font.pixelSize: Style.font.caption
                color: root.heroWindowInfo && root.heroWindowInfo.lightsUntil ? Commons.Color.accent : Commons.Color.muted
              }
            }
          }

          // Previous day vs Selected day rain details
          RowLayout {
            width: parent.width
            spacing: Style.space(8)

            PlainText {
              Layout.fillWidth: true
              text: root.heroData
                ? strings.t(root.viewingFutureDay ? "today.prevDayRain" : "today.yesterdayRain").arg(root.formatMm(root.heroData.precipYesterday))
                : ""
              font.pixelSize: Style.font.caption
              color: Commons.Color.muted
            }

            PlainText {
              text: root.heroData
                ? strings.t(root.viewingFutureDay ? "today.dayRain" : "today.todayRain").arg(root.formatMm(root.heroData.precipToday))
                : ""
              font.pixelSize: Style.font.caption
              color: Commons.Color.muted
            }
          }
        }

        // Empty / first-run explicit location choice & loading placeholder
        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: root.todayData === null

          PlainText {
            width: parent.width
            text: (root.fetchingWeather || root.detectingLocation)
              ? strings.t("spots.loading")
              : (root.effectiveSpots.length === 0 ? strings.t("spots.setupPrompt") : strings.t("spots.noData"))
            font.pixelSize: Style.font.bodySmall
            color: Commons.Color.muted
            wrapMode: Text.WordWrap
            lineHeight: 1.25
          }

          RowLayout {
            width: parent.width
            spacing: Style.space(6)
            visible: !root.fetchingWeather && !root.detectingLocation && root.effectiveSpots.length === 0

            Button {
              bordered: true
              iconText: "󰐕"
              text: strings.t("spots.addSpot")
              fontSize: Style.font.bodySmall
              onClicked: {
                root.settingsOpen = true
                root.searchQuery = ""
                root.searchResults = []
              }
            }

            Button {
              bordered: true
              iconText: "󰆤"
              text: strings.t("spots.detectLocation")
              fontSize: Style.font.bodySmall
              onClicked: root.useCurrentLocation()
            }
          }
        }

        PanelSeparator {
          visible: root.forecastDays.length > 0
        }

        // 7-Day Forecast with column headers and clickable day switching
        Column {
          width: parent.width
          spacing: Style.space(3)
          visible: root.forecastDays.length > 0

          PlainText {
            text: strings.t("section.forecast").toUpperCase()
            font.pixelSize: Style.font.caption
            font.bold: true
            color: Commons.Color.muted
          }

          // Column headers aligned with forecast rows
          RowLayout {
            width: parent.width
            spacing: Style.space(6)

            PlainText {
              Layout.leftMargin: Style.space(4)
              Layout.preferredWidth: Style.space(34)
              text: strings.t("forecast.colDay")
              font.pixelSize: Style.font.caption
              color: Commons.Color.muted
              opacity: 0.75
            }

            Item { Layout.preferredWidth: Style.space(20) }

            PlainText {
              Layout.preferredWidth: Style.space(62)
              text: strings.t("forecast.colTemp")
              font.pixelSize: Style.font.caption
              color: Commons.Color.muted
              opacity: 0.75
              elide: Text.ElideNone
            }

            PlainText {
              Layout.preferredWidth: Style.space(46)
              text: strings.t("forecast.colGround")
              font.pixelSize: Style.font.caption
              color: Commons.Color.muted
              opacity: 0.75
              horizontalAlignment: Text.AlignHCenter
              elide: Text.ElideNone
            }

            PlainText {
              Layout.fillWidth: true
              Layout.rightMargin: Style.space(18)
              text: strings.t("forecast.colScore")
              font.pixelSize: Style.font.caption
              color: Commons.Color.muted
              opacity: 0.75
              horizontalAlignment: Text.AlignRight
              elide: Text.ElideNone
            }
          }

          Repeater {
            model: root.forecastDays

            Column {
              required property var modelData
              required property int index
              readonly property bool isExpanded: root.selectedDayOffset === (index + 1)
              width: parent.width
              spacing: Style.space(2)

              Rectangle {
                width: parent.width
                height: Style.space(23)
                radius: Style.cornerRadius
                color: isExpanded
                  ? Style.selectedFillFor(Commons.Color.popups.text, Commons.Color.accent)
                  : (dayMouse.containsMouse ? Style.controlFill(false, true, Commons.Color.popups.text, Commons.Color.accent) : "transparent")

                MouseArea {
                  id: dayMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.selectedDayOffset = isExpanded ? 0 : (index + 1)
                }

                RowLayout {
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(4)
                  anchors.rightMargin: Style.space(4)
                  spacing: Style.space(6)

                  PlainText {
                    Layout.preferredWidth: Style.space(34)
                    text: root.formatDayName(modelData.date)
                    font.pixelSize: Style.font.bodySmall
                    font.bold: true
                  }

                  PlainText {
                    Layout.preferredWidth: Style.space(20)
                    text: modelData.icon
                    font.pixelSize: Style.font.icon
                    horizontalAlignment: Text.AlignHCenter
                  }

                  PlainText {
                    Layout.preferredWidth: Style.space(62)
                    text: root.formatBareTemp(modelData.tempMin) + " / " + root.formatBareTemp(modelData.tempMax)
                    font.pixelSize: Style.font.bodySmall
                    color: Commons.Color.muted
                  }

                  PlainText {
                    Layout.preferredWidth: Style.space(46)
                    text: root.groundIcon(modelData.ground)
                    font.pixelSize: Style.font.iconSmall
                    color: modelData.ground === "dry" ? Commons.Color.accent : Commons.Color.muted
                    horizontalAlignment: Text.AlignHCenter
                  }

                  // Mini score bar
                  Rectangle {
                    Layout.fillWidth: true
                    height: Style.space(4)
                    radius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, height / 2) : 0
                    color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)

                    Rectangle {
                      height: parent.height
                      width: Math.max(Style.space(3), parent.width * (modelData.score / 100))
                      radius: parent.radius
                      color: root.scoreColor(modelData.tier)
                    }
                  }

                  PlainText {
                    Layout.preferredWidth: Style.space(24)
                    horizontalAlignment: Text.AlignRight
                    text: Commons.I18n.formatNumber(modelData.score)
                    font.pixelSize: Style.font.bodySmall
                    font.bold: true
                    color: root.scoreColor(modelData.tier)
                  }

                  PlainText {
                    Layout.preferredWidth: Style.space(12)
                    text: isExpanded ? "󰅃" : "󰅀"
                    font.pixelSize: Style.font.caption
                    color: Commons.Color.muted
                    horizontalAlignment: Text.AlignHCenter
                  }
                }
              }

              // Expandable breakdown strip
              Rectangle {
                visible: isExpanded
                width: parent.width
                height: breakdownText.implicitHeight + Style.space(8)
                radius: Style.cornerRadius
                color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.04)

                PlainText {
                  id: breakdownText
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(8)
                  anchors.rightMargin: Style.space(8)
                  verticalAlignment: Text.AlignVCenter
                  text: strings.t("forecast.breakdown")
                    .arg(root.formatMm(modelData.precipYesterday))
                    .arg(root.formatMm(modelData.precipToday))
                    .arg(Commons.I18n.formatNumber(modelData.humidity))
                    .arg(root.formatWind(modelData.windMaxKmh))
                  font.pixelSize: Style.font.caption
                  color: Commons.Color.muted
                }
              }
            }
          }
        }

        PanelSeparator {}

        // Ranked Saved Spots (Best to Low)
        Column {
          width: parent.width
          spacing: Style.space(5)

          RowLayout {
            width: parent.width
            spacing: Style.space(6)

            PlainText {
              Layout.fillWidth: true
              text: (root.viewingFutureDay && root.heroData
                ? strings.t("section.rankedSpotsForDay").arg(root.formatDayName(root.heroData.date))
                : strings.t("section.rankedSpots")).toUpperCase()
              font.pixelSize: Style.font.caption
              font.bold: true
              color: Commons.Color.muted
            }

            Button {
              iconText: "󰐕"
              text: strings.t("spots.addSpot")
              fontSize: Style.font.caption
              iconSize: Style.font.iconSmall
              horizontalPadding: Style.space(6)
              verticalPadding: Style.space(2)
              onClicked: {
                root.settingsOpen = true
                root.searchQuery = ""
                root.searchResults = []
              }
            }
          }

          Column {
            width: parent.width
            spacing: Style.space(6)
            visible: root.rankedSpots.length === 0

            PlainText {
              width: parent.width
              text: strings.t("spots.empty")
              font.pixelSize: Style.font.bodySmall
              color: Commons.Color.muted
              wrapMode: Text.WordWrap
            }

            Button {
              visible: root.detectedSpot !== null
              bordered: true
              iconText: "󰍎"
              text: root.detectedSpot ? strings.t("spots.saveCurrent").arg(Model.sanitizeText(root.detectedSpot.name, 32)) : ""
              fontSize: Style.font.bodySmall
              onClicked: if (root.detectedSpot) root.addSpot(root.detectedSpot)
            }
          }

          Flickable {
            width: parent.width
            height: Math.min(rankedList.implicitHeight, Style.space(132))
            contentHeight: rankedList.implicitHeight
            clip: true
            visible: root.rankedSpots.length > 0

            Column {
              id: rankedList
              width: parent.width
              spacing: Style.space(3)

              Repeater {
                model: root.rankedSpots

                Rectangle {
                  required property var modelData
                  required property int index
                  readonly property bool isSelected: root.activeSpot && root.activeSpot.id === modelData.id
                  width: parent.width
                  height: Style.space(28)
                  radius: Style.cornerRadius
                  color: isSelected
                    ? Style.selectedFillFor(Commons.Color.popups.text, Commons.Color.accent)
                    : (spotMouse.containsMouse ? Style.controlFill(false, true, Commons.Color.popups.text, Commons.Color.accent) : "transparent")

                  MouseArea {
                    id: spotMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.selectSpot(modelData.id)
                  }

                  RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(6)
                    anchors.rightMargin: Style.space(6)
                    spacing: Style.space(6)

                    PlainText {
                      Layout.preferredWidth: Style.space(18)
                      text: index === 0 ? "󰔸" : ("#" + Commons.I18n.formatNumber(index + 1))
                      font.pixelSize: index === 0 ? Style.font.iconSmall : Style.font.caption
                      color: index === 0 ? Commons.Color.accent : Commons.Color.muted
                      horizontalAlignment: Text.AlignHCenter
                    }

                    PlainText {
                      visible: modelData.spotType !== "outdoor"
                      text: Model.spotTypeIcon(modelData.spotType)
                      font.pixelSize: Style.font.iconSmall
                      color: Commons.Color.accent
                    }

                    PlainText {
                      Layout.fillWidth: true
                      text: modelData.name
                      font.pixelSize: Style.font.bodySmall
                      font.bold: isSelected
                    }

                    PlainText {
                      visible: modelData.hasData
                      text: modelData.tempC !== null ? root.formatTemp(modelData.tempC) : ""
                      font.pixelSize: Style.font.caption
                      color: Commons.Color.muted
                    }

                    PlainText {
                      visible: modelData.hasData
                      text: root.groundIcon(modelData.ground)
                      font.pixelSize: Style.font.iconSmall
                      color: modelData.ground === "dry" ? Commons.Color.accent : Commons.Color.muted
                    }

                    PlainText {
                      Layout.preferredWidth: Style.space(26)
                      horizontalAlignment: Text.AlignRight
                      text: modelData.hasData ? Commons.I18n.formatNumber(modelData.score) : "--"
                      font.pixelSize: Style.font.bodySmall
                      font.bold: true
                      color: modelData.hasData ? root.scoreColor(modelData.tier) : Commons.Color.muted
                    }
                  }
                }
              }
            }
          }
        }
      }

      // --- SETTINGS VIEW ---
      Column {
        id: settingsColumn
        width: parent.width
        spacing: Style.space(10)
        visible: root.settingsOpen

        RowLayout {
          width: parent.width
          spacing: Style.space(6)

          Button {
            iconText: "󰁍"
            tooltipText: strings.t("header.backTooltip")
            horizontalPadding: Style.space(6)
            verticalPadding: Style.space(4)
            onClicked: root.settingsOpen = false
          }

          PlainText {
            Layout.fillWidth: true
            text: strings.t("header.settings")
            font.pixelSize: Style.font.title
            font.bold: true
          }
        }

        PanelSeparator {}

        // Settings body inside a Flickable so it never clips with the guide open
        Flickable {
          width: parent.width
          height: Math.min(settingsBody.implicitHeight, Style.space(510))
          contentHeight: settingsBody.implicitHeight
          clip: true

          Column {
            id: settingsBody
            width: parent.width
            spacing: Style.space(10)

            // Temperature unit toggle
            RowLayout {
              width: parent.width
              spacing: Style.space(8)

              PlainText {
                Layout.fillWidth: true
                text: strings.t("settings.unit")
                font.pixelSize: Style.font.body
              }

              ButtonGroup {
                options: [
                  { value: "C", label: "°C" },
                  { value: "F", label: "°F" }
                ]
                value: root.unit
                onChanged: function(val) { root.setUnit(val) }
              }
            }

            // Preferred temperature range (Min / Max)
            Column {
              width: parent.width
              spacing: Style.space(5)

              PlainText {
                text: strings.t("settings.tempRange")
                font.pixelSize: Style.font.body
              }

              RowLayout {
                width: parent.width
                spacing: Style.space(10)

                // Min temp stepper
                RowLayout {
                  Layout.fillWidth: true
                  spacing: Style.space(4)

                  PlainText {
                    text: strings.t("settings.tempMin")
                    font.pixelSize: Style.font.caption
                    color: Commons.Color.muted
                  }

                  Item { Layout.fillWidth: true }

                  Button {
                    bordered: true
                    text: "−"
                    fontSize: Style.font.bodySmall
                    horizontalPadding: Style.space(7)
                    verticalPadding: Style.space(2)
                    onClicked: root.adjustIdealTemp("min", -1)
                  }

                  PlainText {
                    Layout.preferredWidth: Style.space(38)
                    horizontalAlignment: Text.AlignHCenter
                    text: root.formatTemp(root.idealTempMinC)
                    font.pixelSize: Style.font.bodySmall
                    font.bold: true
                  }

                  Button {
                    bordered: true
                    text: "+"
                    fontSize: Style.font.bodySmall
                    horizontalPadding: Style.space(7)
                    verticalPadding: Style.space(2)
                    onClicked: root.adjustIdealTemp("min", 1)
                  }
                }

                // Max temp stepper
                RowLayout {
                  Layout.fillWidth: true
                  spacing: Style.space(4)

                  PlainText {
                    text: strings.t("settings.tempMax")
                    font.pixelSize: Style.font.caption
                    color: Commons.Color.muted
                  }

                  Item { Layout.fillWidth: true }

                  Button {
                    bordered: true
                    text: "−"
                    fontSize: Style.font.bodySmall
                    horizontalPadding: Style.space(7)
                    verticalPadding: Style.space(2)
                    onClicked: root.adjustIdealTemp("max", -1)
                  }

                  PlainText {
                    Layout.preferredWidth: Style.space(38)
                    horizontalAlignment: Text.AlignHCenter
                    text: root.formatTemp(root.idealTempMaxC)
                    font.pixelSize: Style.font.bodySmall
                    font.bold: true
                  }

                  Button {
                    bordered: true
                    text: "+"
                    fontSize: Style.font.bodySmall
                    horizontalPadding: Style.space(7)
                    verticalPadding: Style.space(2)
                    onClicked: root.adjustIdealTemp("max", 1)
                  }
                }
              }
            }

            // Auto-refresh toggle
            RowLayout {
              width: parent.width
              spacing: Style.space(8)

              Column {
                Layout.fillWidth: true
                spacing: Style.space(1)

                PlainText {
                  width: parent.width
                  text: strings.t("settings.autoRefresh")
                  font.pixelSize: Style.font.body
                }

                PlainText {
                  width: parent.width
                  text: strings.t("settings.autoRefreshDesc")
                  font.pixelSize: Style.font.caption
                  color: Commons.Color.muted
                  wrapMode: Text.WordWrap
                }
              }

              ToggleSwitch {
                checked: root.autoRefreshEnabled
                onToggled: root.toggleAutoRefresh()
              }
            }

            // Prime skate alerts toggle
            RowLayout {
              width: parent.width
              spacing: Style.space(8)

              Column {
                Layout.fillWidth: true
                spacing: Style.space(1)

                PlainText {
                  width: parent.width
                  text: strings.t("settings.notifyPrime")
                  font.pixelSize: Style.font.body
                }

                PlainText {
                  width: parent.width
                  text: strings.t("settings.notifyPrimeDesc")
                  font.pixelSize: Style.font.caption
                  color: Commons.Color.muted
                  wrapMode: Text.WordWrap
                }
              }

              ToggleSwitch {
                checked: root.notifyPrimeEnabled
                onToggled: root.toggleNotifyPrime()
              }
            }

            PanelSeparator {}

            // Add a spot via Open-Meteo geocoding search
            Column {
              width: parent.width
              spacing: Style.space(6)

              PlainText {
                text: strings.t("settings.addSpot").toUpperCase()
                font.pixelSize: Style.font.caption
                font.bold: true
                color: Commons.Color.muted
              }

              TextField {
                id: spotSearchField
                width: parent.width
                enabled: root.savedSpots.length < Model.MAX_SPOTS
                placeholderText: root.savedSpots.length >= Model.MAX_SPOTS
                  ? strings.t("settings.maxSpots")
                  : strings.t("settings.searchPlaceholder")
                text: root.searchQuery
                onTextEdited: {
                  root.searchQuery = text
                  searchDebounce.restart()
                }
                onAccepted: {
                  if (root.searchResults.length > 0) {
                    root.addSpot(root.searchResults[0])
                  }
                }
                Connections {
                  target: root
                  function onSearchQueryChanged() {
                    if (spotSearchField.text !== root.searchQuery) spotSearchField.text = root.searchQuery
                  }
                }
              }

              PlainText {
                visible: root.searchingPlaces
                text: strings.t("settings.searching")
                font.pixelSize: Style.font.caption
                color: Commons.Color.muted
              }

              PlainText {
                visible: !root.searchingPlaces && root.searchQuery.trim().length >= 2 && root.searchResults.length === 0
                text: strings.t("settings.noResults")
                font.pixelSize: Style.font.caption
                color: Commons.Color.muted
              }

              Column {
                width: parent.width
                spacing: Style.space(2)
                visible: root.searchResults.length > 0

                Repeater {
                  model: root.searchResults

                  Rectangle {
                    required property var modelData
                    width: parent.width
                    height: Style.space(30)
                    radius: Style.cornerRadius
                    color: resMouse.containsMouse
                      ? Style.controlFill(false, true, Commons.Color.popups.text, Commons.Color.accent)
                      : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.04)

                    MouseArea {
                      id: resMouse
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: root.addSpot(modelData)
                    }

                    RowLayout {
                      anchors.fill: parent
                      anchors.leftMargin: Style.space(8)
                      anchors.rightMargin: Style.space(8)
                      spacing: Style.space(6)

                      PlainText {
                        text: "󰐕"
                        font.pixelSize: Style.font.iconSmall
                        color: Commons.Color.accent
                      }

                      PlainText {
                        text: modelData.name
                        font.pixelSize: Style.font.bodySmall
                        font.bold: true
                      }

                      PlainText {
                        Layout.fillWidth: true
                        text: modelData.region
                        font.pixelSize: Style.font.caption
                        color: Commons.Color.muted
                      }
                    }
                  }
                }
              }
            }

            PanelSeparator {}

            // Saved spots management list with spot-type and lighting toggles
            Column {
              width: parent.width
              spacing: Style.space(5)

              RowLayout {
                width: parent.width
                spacing: Style.space(6)

                PlainText {
                  Layout.fillWidth: true
                  text: strings.tn("settings.savedCount", root.savedSpots.length).arg(Commons.I18n.formatNumber(root.savedSpots.length)).toUpperCase()
                  font.pixelSize: Style.font.caption
                  font.bold: true
                  color: Commons.Color.muted
                }

                Button {
                  visible: root.detectedSpot !== null && !root.isSpotSaved(root.detectedSpot.id)
                  iconText: "󰍎"
                  text: root.detectedSpot ? strings.t("spots.saveCurrent").arg(Model.sanitizeText(root.detectedSpot.name, 22)) : ""
                  fontSize: Style.font.caption
                  iconSize: Style.font.iconSmall
                  horizontalPadding: Style.space(6)
                  verticalPadding: Style.space(2)
                  onClicked: if (root.detectedSpot) root.addSpot(root.detectedSpot)
                }
              }

              PlainText {
                width: parent.width
                visible: root.savedSpots.length === 0
                text: strings.t("settings.noSavedSpots")
                font.pixelSize: Style.font.bodySmall
                color: Commons.Color.muted
                wrapMode: Text.WordWrap
              }

              Column {
                width: parent.width
                spacing: Style.space(3)
                visible: root.savedSpots.length > 0

                Repeater {
                  model: root.savedSpots

                  RowLayout {
                    required property var modelData
                    readonly property bool isActive: !root.usingCurrentLocation && root.activeSpot && root.activeSpot.id === modelData.id
                    readonly property string sType: Model.normalizeSpotType(modelData.spotType)
                    readonly property string sLights: Model.normalizeLightsUntil(modelData.lightsUntil)
                    width: parent.width
                    spacing: Style.space(4)

                    Rectangle {
                      Layout.fillWidth: true
                      height: Style.space(28)
                      radius: Style.cornerRadius
                      color: isActive
                        ? Style.selectedFillFor(Commons.Color.popups.text, Commons.Color.accent)
                        : (savedRowMouse.containsMouse ? Style.controlFill(false, true, Commons.Color.popups.text, Commons.Color.accent) : "transparent")

                      MouseArea {
                        id: savedRowMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.selectSpot(modelData.id)
                      }

                      RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Style.space(6)
                        anchors.rightMargin: Style.space(6)
                        spacing: Style.space(6)

                        PlainText {
                          Layout.preferredWidth: Style.space(14)
                          text: isActive ? "󰄬" : Model.spotTypeIcon(sType)
                          font.pixelSize: Style.font.iconSmall
                          color: isActive ? Commons.Color.accent : Commons.Color.muted
                        }

                        PlainText {
                          Layout.fillWidth: true
                          text: modelData.name
                          font.pixelSize: Style.font.bodySmall
                          font.bold: isActive
                        }
                      }
                    }

                    Button {
                      bordered: true
                      iconText: Model.spotTypeIcon(sType)
                      text: root.spotTypeLabel(sType)
                      fontSize: Style.font.caption
                      iconSize: Style.font.iconSmall
                      tooltipText: strings.t("spotType.cycleTooltip")
                      horizontalPadding: Style.space(5)
                      verticalPadding: Style.space(3)
                      onClicked: root.cycleSpotType(modelData.id)
                    }

                    Button {
                      visible: sType !== "indoor"
                      bordered: true
                      iconText: sLights ? "󰛩" : "󰹐"
                      text: root.lightsLabel(sLights)
                      fontSize: Style.font.caption
                      iconSize: Style.font.iconSmall
                      tooltipText: strings.t("lights.cycleTooltip")
                      horizontalPadding: Style.space(5)
                      verticalPadding: Style.space(3)
                      onClicked: root.cycleSpotLights(modelData.id)
                    }

                    Button {
                      iconText: "󰩺"
                      tooltipText: strings.t("settings.removeTooltip")
                      horizontalPadding: Style.space(6)
                      verticalPadding: Style.space(4)
                      onClicked: root.removeSpot(modelData.id)
                    }
                  }
                }
              }
            }

            PanelSeparator {}

            // Collapsible Scoring & Legend Explainer
            Column {
              width: parent.width
              spacing: Style.space(6)

              Rectangle {
                width: parent.width
                height: Style.space(28)
                radius: Style.cornerRadius
                color: guideMouse.containsMouse
                  ? Style.controlFill(false, true, Commons.Color.popups.text, Commons.Color.accent)
                  : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.04)

                MouseArea {
                  id: guideMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.guideExpanded = !root.guideExpanded
                }

                RowLayout {
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(8)
                  anchors.rightMargin: Style.space(8)
                  spacing: Style.space(6)

                  PlainText {
                    text: "󰋽"
                    font.pixelSize: Style.font.iconSmall
                    color: Commons.Color.accent
                  }

                  PlainText {
                    Layout.fillWidth: true
                    text: strings.t("settings.guideTitle")
                    font.pixelSize: Style.font.bodySmall
                    font.bold: true
                  }

                  PlainText {
                    text: root.guideExpanded ? "󰅃" : "󰅀"
                    font.pixelSize: Style.font.caption
                    color: Commons.Color.muted
                  }
                }
              }

              Column {
                width: parent.width
                spacing: Style.space(6)
                visible: root.guideExpanded

                PlainText {
                  width: parent.width
                  text: strings.t("settings.guideLegendIcons")
                  font.pixelSize: Style.font.caption
                  color: Commons.Color.popups.text
                  wrapMode: Text.WordWrap
                  lineHeight: 1.35
                }

                PlainText {
                  width: parent.width
                  text: strings.t("settings.guideLegendAbbr")
                  font.pixelSize: Style.font.caption
                  color: Commons.Color.muted
                  wrapMode: Text.WordWrap
                }

                PlainText {
                  width: parent.width
                  text: strings.t("settings.guideScoring")
                    .arg(root.formatTemp(root.idealTempMinC))
                    .arg(root.formatTemp(root.idealTempMaxC))
                  font.pixelSize: Style.font.caption
                  color: Commons.Color.muted
                  wrapMode: Text.WordWrap
                  lineHeight: 1.25
                }

                PlainText {
                  width: parent.width
                  text: strings.t("settings.guideWindow")
                  font.pixelSize: Style.font.caption
                  color: Commons.Color.muted
                  wrapMode: Text.WordWrap
                  lineHeight: 1.25
                }

                PlainText {
                  width: parent.width
                  text: strings.t("settings.guideAttribution")
                  font.pixelSize: Style.font.caption
                  color: Commons.Color.muted
                  opacity: 0.8
                  wrapMode: Text.WordWrap
                }
              }
            }
          }
        }
      }
    }
  }
}
