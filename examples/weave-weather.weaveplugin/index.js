// Official ADR-026 Reference Networked Plugin — Weave Weather & Endpoint Probe
// Zero background requests: only fetches on explicit user Refresh or Flow execution,
// strictly through WeavePivot's audited `weave.fetch` host proxy.

const CITIES = {
  shanghai: { label: "Shanghai", lat: 31.2304, lon: 121.4737 },
  beijing: { label: "Beijing", lat: 39.9042, lon: 116.4074 },
  sanfrancisco: { label: "San Francisco", lat: 37.7749, lon: -122.4194 },
  tokyo: { label: "Tokyo", lat: 35.6762, lon: 139.6503 },
  london: { label: "London", lat: 51.5072, lon: -0.1276 }
};

let revision = 1;
let lastReading = null;
let lastErrorCode = null;
let lastErrorMessage = null;

function currentCity() {
  const key = weave.settingGet("city") || "shanghai";
  return CITIES[key] || CITIES.shanghai;
}

function currentUnits() {
  return weave.settingGet("units") === "fahrenheit" ? "fahrenheit" : "celsius";
}

function describeWeatherCode(code) {
  if (code === 0) return "Clear";
  if (code <= 3) return "Partly Cloudy";
  if (code === 45 || code === 48) return "Fog";
  if (code >= 51 && code <= 67) return "Rain";
  if (code >= 71 && code <= 77) return "Snow";
  if (code >= 80 && code <= 82) return "Showers";
  if (code >= 95) return "Thunderstorm";
  return "Code " + code;
}

function performFetch() {
  const customEndpoint = (weave.settingGet("customEndpoint") || "").trim();
  const city = currentCity();
  const units = currentUnits();
  const unitSymbol = units === "fahrenheit" ? "°F" : "°C";

  let url;
  const headers = { Accept: "application/json" };
  if (customEndpoint.length > 0) {
    url = customEndpoint;
    if (weave.hasSecret("api_key")) {
      // Host resolves `{{secret:api_key}}` from Keychain only after domain & SSRF checks pass.
      headers.Authorization = "Bearer {{secret:api_key}}";
    }
  } else {
    url =
      "https://api.open-meteo.com/v1/forecast?latitude=" +
      city.lat +
      "&longitude=" +
      city.lon +
      "&current=temperature_2m,weather_code,wind_speed_10m&temperature_unit=" +
      units;
  }

  const res = weave.fetch({
    url: url,
    method: "GET",
    headers: headers,
    timeoutSeconds: 10
  });

  revision += 1;
  if (!res.ok) {
    lastErrorCode = res.code || "transportFailed";
    lastErrorMessage = res.error || "Request blocked or failed.";
    weave.log("warning", "weather fetch blocked/failed: " + lastErrorCode);
    return { ok: false, code: lastErrorCode, error: lastErrorMessage };
  }

  lastErrorCode = null;
  lastErrorMessage = null;

  if (customEndpoint.length > 0) {
    const snippet = String(res.body || "").slice(0, 140);
    lastReading = {
      source: res.finalHost || "custom",
      title: res.finalHost || "Custom Endpoint",
      temperatureText: "HTTP " + res.status,
      conditionText: res.durationMs + "ms",
      detailText: snippet,
      updatedHost: res.finalHost || ""
    };
    return { ok: true, reading: lastReading };
  }

  let parsed = {};
  try {
    parsed = JSON.parse(res.body || "{}");
  } catch (e) {
    lastErrorCode = "invalidJSON";
    lastErrorMessage = "Failed to parse weather JSON.";
    return { ok: false, code: lastErrorCode, error: lastErrorMessage };
  }

  const current = parsed.current || {};
  const temp = typeof current.temperature_2m === "number" ? current.temperature_2m.toFixed(1) + unitSymbol : "--";
  const wind = typeof current.wind_speed_10m === "number" ? current.wind_speed_10m.toFixed(1) + " km/h" : "--";
  const cond = typeof current.weather_code === "number" ? describeWeatherCode(current.weather_code) : "Unknown";

  lastReading = {
    source: res.finalHost || "api.open-meteo.com",
    title: city.label,
    temperatureText: temp,
    conditionText: cond,
    detailText: "Wind " + wind,
    updatedHost: res.finalHost || "api.open-meteo.com"
  };
  return { ok: true, reading: lastReading };
}

function buildSnapshot(compact) {
  const netEnabled = weave.isNetworkEnabled();
  const hasSecret = weave.hasSecret("api_key");
  const city = currentCity();

  if (!netEnabled) {
    return {
      title: "Weave Weather",
      subtitle: city.label,
      iconName: "sunHorizon",
      revision: revision,
      nodes: [
        {
          card: {
            id: "weather.offline.card",
            title: "Offline (Default)",
            subtitle: "Enable Network Access in Plugin Settings to fetch live weather.",
            iconName: "globe",
            children: [
              {
                hstack: {
                  id: "weather.offline.badges",
                  spacing: 8,
                  children: [
                    { badge: { id: "weather.badge.offline", title: "Offline", iconName: "shield", tone: "muted" } },
                    { badge: { id: "weather.badge.host", title: "api.open-meteo.com", iconName: "globe", tone: "jade" } }
                  ]
                }
              }
            ]
          }
        }
      ]
    };
  }

  const children = [];
  if (lastReading) {
    children.push({
      hstack: {
        id: "weather.reading.row",
        spacing: 8,
        children: [
          { badge: { id: "weather.temp", title: lastReading.temperatureText, iconName: "sunHorizon", tone: "emerald" } },
          { badge: { id: "weather.cond", title: lastReading.conditionText, iconName: null, tone: "jade" } }
        ]
      }
    });
    if (!compact && lastReading.detailText) {
      children.push({
        keyValue: {
          id: "weather.detail",
          label: lastReading.updatedHost || "Host",
          value: lastReading.detailText,
          monospaced: false
        }
      });
    }
  } else if (lastErrorCode) {
    children.push({
      badge: {
        id: "weather.error.badge",
        title: lastErrorCode,
        iconName: "warning",
        tone: "amber"
      }
    });
    if (!compact && lastErrorMessage) {
      children.push({
        text: {
          id: "weather.error.text",
          content: lastErrorMessage,
          style: "caption"
        }
      });
    }
  } else {
    children.push({
      text: {
        id: "weather.ready.text",
        content: "Authorized · Click Refresh to fetch.",
        style: "caption"
      }
    });
  }

  if (!compact) {
    children.push({
      keyValue: {
        id: "weather.keychain.status",
        label: "Keychain Token",
        value: hasSecret ? "Configured" : "Not Set",
        monospaced: false
      }
    });
  }

  children.push({
    actionButton: {
      id: "weather.btn.refresh",
      title: "Refresh",
      iconName: "refresh",
      actionID: "weather.refresh",
      emphasis: "primary"
    }
  });

  return {
    title: lastReading ? lastReading.title : city.label,
    subtitle: lastReading ? lastReading.temperatureText : "Ready",
    iconName: "sunHorizon",
    revision: revision,
    nodes: [
      {
        card: {
          id: "weather.main.card",
          title: lastReading ? lastReading.title : city.label,
          subtitle: lastReading ? lastReading.conditionText : "Open-Meteo",
          iconName: "sunHorizon",
          children: children
        }
      }
    ]
  };
}

module.exports = {
  activate() {
    // Respect ADR-026 foregroundOnly policy: never issue background network requests in activate().
    weave.log("info", "weave-weather activated (offline until user opts in)");
  },

  deactivate() {
    lastReading = null;
  },

  onSettingChanged(key) {
    if (key === "city" || key === "units" || key === "customEndpoint") {
      lastReading = null;
      revision += 1;
    }
  },

  renderHubView() {
    return buildSnapshot(false);
  },

  handleHubAction(actionID) {
    if (actionID === "weather.refresh") {
      performFetch();
    }
    return buildSnapshot(false);
  },

  renderIslandWidget(widgetID, size) {
    return buildSnapshot(size === "small1x1");
  },

  handleIslandWidgetAction(actionID, widgetID, size) {
    if (actionID === "weather.refresh") {
      performFetch();
    }
    return buildSnapshot(size === "small1x1");
  },

  executeQuickCommand(commandID) {
    if (commandID === "weather.refresh") {
      const outcome = performFetch();
      if (outcome.ok) {
        weave.toast(outcome.reading.title + " · " + outcome.reading.temperatureText, "success");
      } else {
        weave.toast("Weather blocked: " + outcome.code, "warning");
      }
    }
  },

  executeFlowStep(stepID, inputs) {
    if (stepID !== "weather.fetchSummary") {
      return inputs;
    }
    const outcome = performFetch();
    const summary = outcome.ok
      ? outcome.reading.title + ": " + outcome.reading.temperatureText + " (" + outcome.reading.conditionText + ")"
      : "Weather unavailable (" + outcome.code + ")";
    return [
      {
        kind: "text",
        text: summary,
        stem: "weather-summary",
        fileExtension: "txt"
      }
    ];
  },

  handleDeepLink(action) {
    if (action === "refresh") {
      const outcome = performFetch();
      return {
        succeeded: outcome.ok,
        message: outcome.ok
          ? outcome.reading.title + " " + outcome.reading.temperatureText
          : outcome.code
      };
    }
    return { succeeded: false, message: "unknown_action" };
  },

  diagnosticMetrics() {
    return {
      networkEnabled: String(weave.isNetworkEnabled()),
      hasSecret: String(weave.hasSecret("api_key")),
      city: currentCity().label,
      lastError: lastErrorCode || "none"
    };
  }
};
