// 晴岚 · Qinglan Weather (`com.primordialweave.sample.weather`, v2.0.0)
// Official full-capability reference plugin for WeavePivot's JavaScriptCore sandbox (`ADR-022`, `ADR-025`, `ADR-026`).
//
// Demonstrates every first-class WeavePivot plugin contribution in one cohesive bundle:
//   1. Adaptive 4-size Bento + Dedicated Compartment animated `weatherDeck` widgets (1×1, 2×1, 1×2, 2×2, compartment)
//   2. Dormant Island Live Wing (`islandLiveWingSnapshot`) + active `weave.submitWing` / `weave.withdrawWings`
//   3. Standalone macOS Menu Bar Icon (`icon-template.pdf` + `supportsMenuBarPin`) with live popover & command menu
//   4. Clean Hub Observatory Studio (`renderHubView` / `handleHubAction`) with custom cities & explicit CoreLocation lookup
//   5. Host-managed periodic auto-refresh (`onScheduledRefresh`) strictly governed by ADR-026 opt-in networking
//   6. Offline Toolbox Micro-Tool (`renderToolboxTool` / `handleToolboxAction`) for Feels-Like & °C/°F/K conversion
//   7. Two Weave Flow pipeline steps (`weather.fetchSummary`, `weather.formatWeatherCard`)
//   8. Weave Desk context action (`weather.desk.extractCity`) & Golden Weft asset transform (`weather.transform.appendForecast`)
//   9. Island drag-and-drop receiver (`handleIslandDrop`), Quick Commands, Global Shortcut, Workspace Search (`⌘K`), Deep Links
//  10. Private Storage Audit (`weave.storageWrite`), Diagnostics (`diagnosticMetrics`), Settings (`onSettingChanged`)
//  11. Zero-Trust Network & Keychain Sandbox: strictly offline until user enables network; raw `api_key` never enters JS.

const PRESET_CITY_KEYS = ["shanghai", "hangzhou", "beijing", "tokyo", "sanfrancisco", "london"];

const SCENE_ORDER = [
  "clearDay",
  "partlyCloudy",
  "cloudy",
  "fog",
  "rain",
  "snow",
  "thunderstorm",
  "clearNight"
];

const PRESET_CITIES = {
  shanghai: {
    key: "shanghai",
    label: "Shanghai",
    titleKey: "weather.city.shanghai",
    aliases: ["shanghai", "上海", "沪"],
    lat: 31.2304,
    lon: 121.4737,
    baseTempC: 22.5,
    highC: 26,
    lowC: 17,
    feelsC: 23,
    windKmh: 11.2,
    humidity: 58,
    uvIndex: 5,
    aqi: 34,
    condition: "clearDay",
    sunrise: "05:56",
    sunset: "18:14",
    solarProgress: 0.62
  },
  hangzhou: {
    key: "hangzhou",
    label: "Hangzhou",
    titleKey: "weather.city.hangzhou",
    aliases: ["hangzhou", "杭州", "西湖", "浙"],
    lat: 30.2741,
    lon: 120.1551,
    baseTempC: 19.8,
    highC: 23,
    lowC: 15,
    feelsC: 19,
    windKmh: 8.4,
    humidity: 78,
    uvIndex: 3,
    aqi: 26,
    condition: "fog",
    sunrise: "06:01",
    sunset: "18:18",
    solarProgress: 0.44
  },
  beijing: {
    key: "beijing",
    label: "Beijing",
    titleKey: "weather.city.beijing",
    aliases: ["beijing", "北京", "京"],
    lat: 39.9042,
    lon: 116.4074,
    baseTempC: 16.4,
    highC: 21,
    lowC: 9,
    feelsC: 15,
    windKmh: 15.6,
    humidity: 36,
    uvIndex: 6,
    aqi: 42,
    condition: "partlyCloudy",
    sunrise: "06:14",
    sunset: "18:22",
    solarProgress: 0.56
  },
  tokyo: {
    key: "tokyo",
    label: "Tokyo",
    titleKey: "weather.city.tokyo",
    aliases: ["tokyo", "东京", "東京"],
    lat: 35.6762,
    lon: 139.6503,
    baseTempC: 18.2,
    highC: 20,
    lowC: 14,
    feelsC: 17,
    windKmh: 14.0,
    humidity: 82,
    uvIndex: 2,
    aqi: 29,
    condition: "rain",
    sunrise: "05:32",
    sunset: "17:44",
    solarProgress: 0.71
  },
  sanfrancisco: {
    key: "sanfrancisco",
    label: "San Francisco",
    titleKey: "weather.city.sanfrancisco",
    aliases: ["san francisco", "sanfrancisco", "sf", "旧金山"],
    lat: 37.7749,
    lon: -122.4194,
    baseTempC: 14.6,
    highC: 18,
    lowC: 11,
    feelsC: 13,
    windKmh: 19.2,
    humidity: 74,
    uvIndex: 4,
    aqi: 22,
    condition: "cloudy",
    sunrise: "06:48",
    sunset: "19:16",
    solarProgress: 0.35
  },
  london: {
    key: "london",
    label: "London",
    titleKey: "weather.city.london",
    aliases: ["london", "伦敦"],
    lat: 51.5072,
    lon: -0.1276,
    baseTempC: 11.4,
    highC: 14,
    lowC: 7,
    feelsC: 9,
    windKmh: 21.5,
    humidity: 86,
    uvIndex: 1,
    aqi: 24,
    condition: "thunderstorm",
    sunrise: "06:42",
    sunset: "18:38",
    solarProgress: 0.82
  }
};

// Offline gazetteer for instant custom city resolution even before networking is enabled.
const CITY_GAZETTEER = [
  { key: "shenzhen", label: "深圳", aliases: ["shenzhen", "深圳", "深"], lat: 22.5431, lon: 114.0579, baseTempC: 26.2, condition: "partlyCloudy" },
  { key: "guangzhou", label: "广州", aliases: ["guangzhou", "广州", "穗", "canton"], lat: 23.1291, lon: 113.2644, baseTempC: 25.8, condition: "partlyCloudy" },
  { key: "chengdu", label: "成都", aliases: ["chengdu", "成都", "蓉"], lat: 30.5728, lon: 104.0668, baseTempC: 18.6, condition: "cloudy" },
  { key: "chongqing", label: "重庆", aliases: ["chongqing", "重庆", "渝"], lat: 29.4316, lon: 106.9123, baseTempC: 20.4, condition: "fog" },
  { key: "nanjing", label: "南京", aliases: ["nanjing", "南京", "宁"], lat: 32.0603, lon: 118.7969, baseTempC: 20.5, condition: "clearDay" },
  { key: "suzhou", label: "苏州", aliases: ["suzhou", "苏州", "姑苏"], lat: 31.2989, lon: 120.5853, baseTempC: 21.4, condition: "partlyCloudy" },
  { key: "wuhan", label: "武汉", aliases: ["wuhan", "武汉", "汉"], lat: 30.5928, lon: 114.3055, baseTempC: 21.2, condition: "clearDay" },
  { key: "xian", label: "西安", aliases: ["xian", "xi'an", "西安", "长安"], lat: 34.3416, lon: 108.9398, baseTempC: 17.8, condition: "clearDay" },
  { key: "xiamen", label: "厦门", aliases: ["xiamen", "厦门", "鹭岛"], lat: 24.4798, lon: 118.0894, baseTempC: 24.1, condition: "clearDay" },
  { key: "qingdao", label: "青岛", aliases: ["qingdao", "青岛"], lat: 36.0671, lon: 120.3826, baseTempC: 16.5, condition: "partlyCloudy" },
  { key: "changsha", label: "长沙", aliases: ["changsha", "长沙"], lat: 28.2282, lon: 112.9388, baseTempC: 21.6, condition: "rain" },
  { key: "zhengzhou", label: "郑州", aliases: ["zhengzhou", "郑州"], lat: 34.7466, lon: 113.6253, baseTempC: 18.9, condition: "clearDay" },
  { key: "tianjin", label: "天津", aliases: ["tianjin", "天津"], lat: 39.3434, lon: 117.3616, baseTempC: 16.8, condition: "partlyCloudy" },
  { key: "kunming", label: "昆明", aliases: ["kunming", "昆明", "春城"], lat: 24.8801, lon: 102.8329, baseTempC: 19.5, condition: "clearDay" },
  { key: "harbin", label: "哈尔滨", aliases: ["harbin", "哈尔滨", "冰城"], lat: 45.8038, lon: 126.5349, baseTempC: -2.4, condition: "snow" },
  { key: "shenyang", label: "沈阳", aliases: ["shenyang", "沈阳"], lat: 41.8057, lon: 123.4315, baseTempC: 8.2, condition: "partlyCloudy" },
  { key: "dalian", label: "大连", aliases: ["dalian", "大连"], lat: 38.9140, lon: 121.6147, baseTempC: 13.4, condition: "clearDay" },
  { key: "fuzhou", label: "福州", aliases: ["fuzhou", "福州"], lat: 26.0745, lon: 119.2965, baseTempC: 23.4, condition: "partlyCloudy" },
  { key: "hefei", label: "合肥", aliases: ["hefei", "合肥"], lat: 31.8206, lon: 117.2272, baseTempC: 20.1, condition: "partlyCloudy" },
  { key: "jinan", label: "济南", aliases: ["jinan", "济南", "泉城"], lat: 36.6512, lon: 117.1201, baseTempC: 18.2, condition: "clearDay" },
  { key: "ningbo", label: "宁波", aliases: ["ningbo", "宁波"], lat: 29.8683, lon: 121.5440, baseTempC: 21.0, condition: "partlyCloudy" },
  { key: "wuxi", label: "无锡", aliases: ["wuxi", "无锡"], lat: 31.4912, lon: 120.3119, baseTempC: 21.2, condition: "clearDay" },
  { key: "guiyang", label: "贵阳", aliases: ["guiyang", "贵阳"], lat: 26.6470, lon: 106.6302, baseTempC: 16.4, condition: "rain" },
  { key: "haikou", label: "海口", aliases: ["haikou", "海口"], lat: 20.0440, lon: 110.1999, baseTempC: 27.6, condition: "partlyCloudy" },
  { key: "sanya", label: "三亚", aliases: ["sanya", "三亚"], lat: 18.2528, lon: 109.5119, baseTempC: 28.8, condition: "clearDay" },
  { key: "lhasa", label: "拉萨", aliases: ["lhasa", "拉萨"], lat: 29.6500, lon: 91.1000, baseTempC: 11.2, condition: "clearDay" },
  { key: "urumqi", label: "乌鲁木齐", aliases: ["urumqi", "乌鲁木齐"], lat: 43.8256, lon: 87.6168, baseTempC: 6.5, condition: "snow" },
  { key: "taipei", label: "台北", aliases: ["taipei", "台北", "臺北"], lat: 25.0330, lon: 121.5654, baseTempC: 24.5, condition: "rain" },
  { key: "hongkong", label: "香港", aliases: ["hong kong", "hongkong", "hk", "香港"], lat: 22.3193, lon: 114.1694, baseTempC: 25.4, condition: "partlyCloudy" },
  { key: "macao", label: "澳门", aliases: ["macao", "macau", "澳门", "澳門"], lat: 22.1987, lon: 113.5439, baseTempC: 25.2, condition: "partlyCloudy" },
  { key: "singapore", label: "Singapore", aliases: ["singapore", "新加坡", "狮城"], lat: 1.3521, lon: 103.8198, baseTempC: 29.4, condition: "thunderstorm" },
  { key: "seoul", label: "Seoul", aliases: ["seoul", "首尔", "서울"], lat: 37.5665, lon: 126.9780, baseTempC: 15.2, condition: "clearDay" },
  { key: "osaka", label: "Osaka", aliases: ["osaka", "大阪"], lat: 34.6937, lon: 135.5023, baseTempC: 19.0, condition: "partlyCloudy" },
  { key: "kyoto", label: "Kyoto", aliases: ["kyoto", "京都"], lat: 35.0116, lon: 135.7681, baseTempC: 17.6, condition: "fog" },
  { key: "sydney", label: "Sydney", aliases: ["sydney", "悉尼"], lat: -33.8688, lon: 151.2093, baseTempC: 21.8, condition: "clearDay" },
  { key: "newyork", label: "New York", aliases: ["new york", "newyork", "nyc", "纽约"], lat: 40.7128, lon: -74.0060, baseTempC: 14.8, condition: "partlyCloudy" },
  { key: "losangeles", label: "Los Angeles", aliases: ["los angeles", "losangeles", "la", "洛杉矶"], lat: 34.0522, lon: -118.2437, baseTempC: 22.0, condition: "clearDay" },
  { key: "seattle", label: "Seattle", aliases: ["seattle", "西雅图"], lat: 47.6062, lon: -122.3321, baseTempC: 11.8, condition: "rain" },
  { key: "paris", label: "Paris", aliases: ["paris", "巴黎"], lat: 48.8566, lon: 2.3522, baseTempC: 14.2, condition: "partlyCloudy" },
  { key: "berlin", label: "Berlin", aliases: ["berlin", "柏林"], lat: 52.5200, lon: 13.4050, baseTempC: 12.6, condition: "cloudy" },
  { key: "zurich", label: "Zurich", aliases: ["zurich", "苏黎世"], lat: 47.3769, lon: 8.5417, baseTempC: 9.4, condition: "snow" },
  { key: "vancouver", label: "Vancouver", aliases: ["vancouver", "温哥华"], lat: 49.2827, lon: -123.1207, baseTempC: 11.5, condition: "rain" }
];

const SCENE_META = {
  clearDay:     { label: "Clear",         key: "weather.scene.clearDay",     deltaC: 0,     precip: 0,  solar: 0.62 },
  partlyCloudy: { label: "Partly Cloudy", key: "weather.scene.partlyCloudy", deltaC: -1.2,  precip: 10, solar: 0.54 },
  cloudy:       { label: "Cloudy",        key: "weather.scene.cloudy",       deltaC: -2.4,  precip: 25, solar: 0.48 },
  fog:          { label: "Fog",           key: "weather.scene.fog",          deltaC: -3.0,  precip: 15, solar: 0.28 },
  rain:         { label: "Rain",          key: "weather.scene.rain",         deltaC: -4.2,  precip: 80, solar: 0.68 },
  snow:         { label: "Snow",          key: "weather.scene.snow",         deltaC: -21.0, precip: 70, solar: 0.36 },
  thunderstorm: { label: "Thunderstorm",  key: "weather.scene.thunderstorm", deltaC: -5.5,  precip: 95, solar: 0.78 },
  clearNight:   { label: "Clear Night",   key: "weather.scene.clearNight",   deltaC: -6.0,  precip: 0,  solar: 0.96 }
};

let lastReadingsByCity = {};
let lastErrorCode = null;
let lastErrorMessage = null;
let scenePreviewIndex = -1;
let fetchCount = 0;
let revision = 1;
let lastCachedAuditPath = null;
let toolboxState = { tempC: "22.5", windKmh: "11.2", humidity: "58" };

function normalizeCustomCityEntry(raw) {
  if (!raw || typeof raw !== "object") return null;
  const key = String(raw.key || "").trim().toLowerCase();
  const label = String(raw.label || "").trim();
  const lat = Number(raw.lat);
  const lon = Number(raw.lon);
  if (!key || !label || !isFinite(lat) || !isFinite(lon)) return null;
  const baseTempC = typeof raw.baseTempC === "number" && isFinite(raw.baseTempC) ? raw.baseTempC : 20.0;
  const cond = typeof raw.condition === "string" && SCENE_META[raw.condition] ? raw.condition : "partlyCloudy";
  return {
    key: key,
    label: label,
    titleKey: label,
    aliases: Array.isArray(raw.aliases) && raw.aliases.length > 0 ? raw.aliases : [label.toLowerCase(), key],
    lat: lat,
    lon: lon,
    baseTempC: baseTempC,
    highC: Math.round(baseTempC + 3.5),
    lowC: Math.round(baseTempC - 4.5),
    feelsC: Math.round(baseTempC - 0.5),
    windKmh: typeof raw.windKmh === "number" ? raw.windKmh : 10.5,
    humidity: typeof raw.humidity === "number" ? raw.humidity : 58,
    uvIndex: typeof raw.uvIndex === "number" ? raw.uvIndex : 4,
    aqi: typeof raw.aqi === "number" ? raw.aqi : 32,
    condition: cond,
    sunrise: raw.sunrise || "06:08",
    sunset: raw.sunset || "18:20",
    solarProgress: typeof raw.solarProgress === "number" ? raw.solarProgress : 0.55,
    isCustom: true,
    isLocated: Boolean(raw.isLocated)
  };
}

function loadCustomCities() {
  const raw = weave.settingGet("customCitiesJSON");
  if (!raw || typeof raw !== "string") return [];
  try {
    const parsed = JSON.parse(raw);
    if (!Array.isArray(parsed)) return [];
    const list = [];
    for (let i = 0; i < parsed.length; i++) {
      const normalized = normalizeCustomCityEntry(parsed[i]);
      if (normalized) list.push(normalized);
    }
    return list;
  } catch (_) {
    return [];
  }
}

function saveCustomCities(list) {
  const compact = (list || []).slice(0, 16).map(function (c) {
    return {
      key: c.key,
      label: c.label,
      aliases: c.aliases,
      lat: Number(c.lat.toFixed(4)),
      lon: Number(c.lon.toFixed(4)),
      baseTempC: c.baseTempC,
      condition: c.condition,
      isLocated: Boolean(c.isLocated)
    };
  });
  weave.settingSet("customCitiesJSON", JSON.stringify(compact));
}

function allCityList() {
  const custom = loadCustomCities();
  const result = [];
  const seen = {};
  // Located city appears first so the user sees their live position immediately.
  for (let i = 0; i < custom.length; i++) {
    if (custom[i].isLocated && !seen[custom[i].key]) {
      result.push(custom[i]);
      seen[custom[i].key] = true;
    }
  }
  for (let i = 0; i < PRESET_CITY_KEYS.length; i++) {
    const k = PRESET_CITY_KEYS[i];
    if (!seen[k]) {
      result.push(PRESET_CITIES[k]);
      seen[k] = true;
    }
  }
  for (let i = 0; i < custom.length; i++) {
    if (!custom[i].isLocated && !seen[custom[i].key]) {
      result.push(custom[i]);
      seen[custom[i].key] = true;
    }
  }
  return result;
}

function findCityByKey(key) {
  const normalized = String(key || "").trim().toLowerCase();
  if (!normalized) return null;
  if (PRESET_CITIES[normalized]) return PRESET_CITIES[normalized];
  const custom = loadCustomCities();
  for (let i = 0; i < custom.length; i++) {
    if (custom[i].key === normalized) return custom[i];
  }
  return null;
}

function currentCityKey() {
  const raw = String(weave.settingGet("city") || "shanghai").toLowerCase();
  return findCityByKey(raw) ? raw : "shanghai";
}

function currentCity() {
  return findCityByKey(currentCityKey()) || PRESET_CITIES.shanghai;
}

function currentUnits() {
  return weave.settingGet("units") === "fahrenheit" ? "fahrenheit" : "celsius";
}

function unitSymbol() {
  return currentUnits() === "fahrenheit" ? "°F" : "°C";
}

function convertTempFromC(celsius) {
  return currentUnits() === "fahrenheit" ? (celsius * 9) / 5 + 32 : celsius;
}

function formatTemp(celsius, decimals) {
  const value = convertTempFromC(celsius);
  const d = typeof decimals === "number" ? decimals : 1;
  return value.toFixed(d) + unitSymbol();
}

function formatCompactTemp(celsius) {
  return Math.round(convertTempFromC(celsius)) + "°";
}

function formatNowTime() {
  const now = new Date();
  const hh = String(now.getHours()).padStart(2, "0");
  const mm = String(now.getMinutes()).padStart(2, "0");
  return hh + ":" + mm;
}

function weatherCodeToCondition(code, isDay) {
  if (code === 0) return isDay === 0 ? "clearNight" : "clearDay";
  if (code === 1 || code === 2) return "partlyCloudy";
  if (code === 3) return "cloudy";
  if (code === 45 || code === 48) return "fog";
  if ((code >= 51 && code <= 67) || (code >= 80 && code <= 82)) return "rain";
  if ((code >= 71 && code <= 77) || code === 85 || code === 86) return "snow";
  if (code >= 95) return "thunderstorm";
  return "partlyCloudy";
}

function describeWeatherCode(code) {
  if (code === 0) return "Clear";
  if (code === 1 || code === 2 || code === 3) return "Partly Cloudy";
  if (code === 45 || code === 48) return "Fog";
  if (code >= 51 && code <= 67) return "Rain";
  if (code >= 71 && code <= 77) return "Snow";
  if (code >= 80 && code <= 82) return "Showers";
  if (code >= 95) return "Thunderstorm";
  return "Code " + String(code);
}

function activeSceneOverride() {
  if (scenePreviewIndex >= 0 && scenePreviewIndex < SCENE_ORDER.length) {
    return SCENE_ORDER[scenePreviewIndex];
  }
  const settingScene = String(weave.settingGet("sceneOverride") || "auto");
  return SCENE_META[settingScene] ? settingScene : null;
}

function buildSynthesizedForecast(city, anchorTempC, anchorCondition) {
  const hourlyConditions = [
    anchorCondition,
    anchorCondition,
    anchorCondition === "rain" ? "cloudy" : "partlyCloudy",
    anchorCondition === "clearDay" ? "partlyCloudy" : anchorCondition,
    "cloudy",
    "clearNight"
  ];
  const hourlyOffsets = [0, 1.4, 2.2, 1.1, -1.3, -3.2];
  const hourLabels = ["Now", "14h", "16h", "18h", "20h", "22h"];
  const basePrecip = SCENE_META[anchorCondition] ? SCENE_META[anchorCondition].precip : 10;

  const hourly = hourLabels.map(function (label, idx) {
    const cond = hourlyConditions[idx];
    const p = Math.max(0, Math.min(100, basePrecip + (idx % 2 === 0 ? 0 : -10)));
    return {
      id: city.key + ".h." + idx,
      timeLabel: label,
      temperatureLabel: formatCompactTemp(anchorTempC + hourlyOffsets[idx]),
      condition: cond,
      precipChance: p >= 20 ? p : null
    };
  });

  const dayNames = ["Today", "Tue", "Wed", "Thu", "Fri"];
  const dayDeltas = [
    { lo: -5, hi: 3.5, cond: anchorCondition },
    { lo: -4, hi: 4.5, cond: "partlyCloudy" },
    { lo: -6, hi: 2.0, cond: "rain" },
    { lo: -5, hi: 4.0, cond: "clearDay" },
    { lo: -3, hi: 5.5, cond: "clearDay" }
  ];
  const allLows = dayDeltas.map(function (d) { return anchorTempC + d.lo; });
  const allHighs = dayDeltas.map(function (d) { return anchorTempC + d.hi; });
  const minWeek = Math.min.apply(null, allLows);
  const maxWeek = Math.max.apply(null, allHighs);
  const span = Math.max(4, maxWeek - minWeek);

  const daily = dayNames.map(function (day, idx) {
    const d = dayDeltas[idx];
    const lo = anchorTempC + d.lo;
    const hi = anchorTempC + d.hi;
    return {
      id: city.key + ".d." + idx,
      dayLabel: day,
      condition: d.cond,
      lowLabel: formatCompactTemp(lo),
      highLabel: formatCompactTemp(hi),
      lowFraction: Math.max(0, Math.min(0.88, (lo - minWeek) / span)),
      highFraction: Math.max(0.12, Math.min(1.0, (hi - minWeek) / span)),
      precipChance: d.cond === "rain" ? 75 : null
    };
  });

  return { hourly: hourly, daily: daily };
}

function buildLiveReadingFromResponse(city, res, customEndpoint) {
  let parsed = null;
  try {
    parsed = JSON.parse(res.body || "{}");
  } catch (_) {
    parsed = null;
  }

  const updatedTime = formatNowTime();

  if (customEndpoint) {
    const customSummary =
      parsed && typeof parsed.summary === "string"
        ? parsed.summary
        : String(res.body || "").slice(0, 80) || "OK";
    const tempVal =
      parsed && typeof parsed.temperature === "number"
        ? parsed.temperature
        : city.baseTempC;
    const cond =
      parsed && typeof parsed.condition === "string" && SCENE_META[parsed.condition]
        ? parsed.condition
        : city.condition;
    const forecast = buildSynthesizedForecast(city, tempVal, cond);
    return {
      cityKey: city.key,
      source: res.finalHost || "custom",
      title: city.label,
      tempC: tempVal,
      temperatureText:
        parsed && typeof parsed.temperature === "number"
          ? tempVal.toFixed(1) + unitSymbol()
          : "HTTP " + String(res.statusCode),
      condition: cond,
      conditionText: customSummary,
      highC: city.highC,
      lowC: city.lowC,
      feelsC: city.feelsC,
      windKmh: city.windKmh,
      humidity: city.humidity,
      uvIndex: city.uvIndex,
      aqi: city.aqi,
      sunrise: city.sunrise,
      sunset: city.sunset,
      solarProgress: city.solarProgress,
      hourly: forecast.hourly,
      daily: forecast.daily,
      detailText: customSummary,
      updatedTime: updatedTime,
      isCustom: true
    };
  }

  const current = (parsed && parsed.current) || {};
  const rawTemp = typeof current.temperature_2m === "number" ? current.temperature_2m : city.baseTempC;
  const units = currentUnits();
  const tempC = units === "fahrenheit" ? ((rawTemp - 32) * 5) / 9 : rawTemp;
  const wind = typeof current.wind_speed_10m === "number" ? current.wind_speed_10m : city.windKmh;
  const humidity = typeof current.relative_humidity_2m === "number" ? Math.round(current.relative_humidity_2m) : city.humidity;
  const rawFeels = typeof current.apparent_temperature === "number" ? current.apparent_temperature : rawTemp;
  const feelsC = units === "fahrenheit" ? ((rawFeels - 32) * 5) / 9 : rawFeels;
  const code = typeof current.weather_code === "number" ? current.weather_code : 0;
  const condEnum = weatherCodeToCondition(code, current.is_day);
  const condText = typeof current.weather_code === "number" ? describeWeatherCode(code) : "Clear";
  const temperatureText =
    typeof current.temperature_2m === "number" ? rawTemp.toFixed(1) + unitSymbol() : "--";

  const synth = buildSynthesizedForecast(city, tempC, condEnum);

  let hourly = synth.hourly;
  if (parsed && parsed.hourly && Array.isArray(parsed.hourly.time) && Array.isArray(parsed.hourly.temperature_2m)) {
    const hTimes = parsed.hourly.time;
    const hTemps = parsed.hourly.temperature_2m;
    const hCodes = parsed.hourly.weather_code || [];
    const hProbs = parsed.hourly.precipitation_probability || [];
    const picked = [];
    for (let i = 0; i < Math.min(6, hTimes.length); i++) {
      const t = hTemps[i];
      if (typeof t !== "number") continue;
      const hh = String(hTimes[i]).slice(11, 13);
      picked.push({
        id: city.key + ".live.h." + i,
        timeLabel: i === 0 ? "Now" : (hh ? hh + "h" : "+" + i + "h"),
        temperatureLabel: Math.round(t) + "°",
        condition: weatherCodeToCondition(typeof hCodes[i] === "number" ? hCodes[i] : code, 1),
        precipChance: typeof hProbs[i] === "number" && hProbs[i] >= 15 ? Math.round(hProbs[i]) : null
      });
    }
    if (picked.length >= 4) hourly = picked;
  }

  let daily = synth.daily;
  let highC = city.highC;
  let lowC = city.lowC;
  if (parsed && parsed.daily && Array.isArray(parsed.daily.time) && Array.isArray(parsed.daily.temperature_2m_max)) {
    const dTimes = parsed.daily.time;
    const dMax = parsed.daily.temperature_2m_max;
    const dMin = parsed.daily.temperature_2m_min || [];
    const dCodes = parsed.daily.weather_code || [];
    const count = Math.min(5, dTimes.length, dMax.length, dMin.length);
    if (count >= 3) {
      const sliceMin = dMin.slice(0, count);
      const sliceMax = dMax.slice(0, count);
      const minW = Math.min.apply(null, sliceMin);
      const maxW = Math.max.apply(null, sliceMax);
      const span = Math.max(4, maxW - minW);
      highC = units === "fahrenheit" ? ((sliceMax[0] - 32) * 5) / 9 : sliceMax[0];
      lowC = units === "fahrenheit" ? ((sliceMin[0] - 32) * 5) / 9 : sliceMin[0];
      daily = [];
      for (let i = 0; i < count; i++) {
        daily.push({
          id: city.key + ".live.d." + i,
          dayLabel: i === 0 ? "Today" : String(dTimes[i]).slice(5),
          condition: weatherCodeToCondition(typeof dCodes[i] === "number" ? dCodes[i] : code, 1),
          lowLabel: Math.round(sliceMin[i]) + "°",
          highLabel: Math.round(sliceMax[i]) + "°",
          lowFraction: Math.max(0, Math.min(0.88, (sliceMin[i] - minW) / span)),
          highFraction: Math.max(0.12, Math.min(1.0, (sliceMax[i] - minW) / span)),
          precipChance: null
        });
      }
    }
  }

  return {
    cityKey: city.key,
    source: res.finalHost || "open-meteo",
    title: city.label,
    tempC: tempC,
    temperatureText: temperatureText,
    condition: condEnum,
    conditionText: condText,
    highC: highC,
    lowC: lowC,
    feelsC: feelsC,
    windKmh: wind,
    humidity: humidity,
    uvIndex: city.uvIndex,
    aqi: city.aqi,
    sunrise: city.sunrise,
    sunset: city.sunset,
    solarProgress: city.solarProgress,
    hourly: hourly,
    daily: daily,
    detailText: "Wind " + wind.toFixed(1) + " km/h",
    updatedTime: updatedTime,
    isCustom: false
  };
}

function syncIslandWing(reading, city) {
  const showWing = weave.settingGet("showWingBadge");
  if (showWing === false) {
    weave.withdrawWings();
    return;
  }
  const tempText = reading ? reading.temperatureText : formatTemp(city.baseTempC, 1);
  weave.submitWing(
    "com.primordialweave.sample.weather.wing",
    "right",
    12,
    tempText,
    "sunHorizon"
  );
}

function persistReadingAudit(reading) {
  const path = "latest-reading.json";
  const payload = JSON.stringify({
    city: reading.cityKey,
    temperature: reading.temperatureText,
    condition: reading.conditionText,
    updatedTime: reading.updatedTime,
    revision: revision
  });
  weave.storageWrite(path, payload);
  lastCachedAuditPath = path;
}

function fetchWeatherNow() {
  const city = currentCity();
  const units = currentUnits();
  const customEndpoint = String(weave.settingGet("customEndpoint") || "").trim();

  let url;
  const headers = { Accept: "application/json" };

  if (customEndpoint.length > 0) {
    url = customEndpoint;
    if (weave.hasSecret("api_key")) {
      headers["Authorization"] = "Bearer {{secret:api_key}}";
    }
  } else {
    url =
      "https://api.open-meteo.com/v1/forecast?latitude=" +
      city.lat +
      "&longitude=" +
      city.lon +
      "&current=temperature_2m,relative_humidity_2m,apparent_temperature,is_day,weather_code,wind_speed_10m" +
      "&hourly=temperature_2m,weather_code,precipitation_probability&forecast_hours=6" +
      "&daily=weather_code,temperature_2m_max,temperature_2m_min&forecast_days=5" +
      "&temperature_unit=" +
      units;
  }

  fetchCount += 1;
  const res = weave.fetch({
    url: url,
    method: "GET",
    headers: headers,
    timeoutSeconds: 10
  });

  revision += 1;

  if (!res || !res.ok) {
    lastErrorCode = (res && res.code) || "transportFailed";
    lastErrorMessage = (res && res.error) || "Network request blocked or failed.";
    weave.log("warning", "qinglan weather fetch blocked/failed: " + lastErrorCode);
    return { ok: false, code: lastErrorCode, error: lastErrorMessage };
  }

  lastErrorCode = null;
  lastErrorMessage = null;
  const reading = buildLiveReadingFromResponse(city, res, customEndpoint);
  lastReadingsByCity[city.key] = reading;
  persistReadingAudit(reading);
  syncIslandWing(reading, city);
  return { ok: true, reading: reading };
}

function makeCustomKey(label, lat, lon) {
  const ascii = String(label || "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "_")
    .replace(/^_+|_+$/g, "");
  if (ascii.length >= 2) {
    return PRESET_CITIES[ascii] ? "custom_" + ascii : ascii;
  }
  const latTag = String(Math.round(lat * 100)).replace("-", "s");
  const lonTag = String(Math.round(lon * 100)).replace("-", "w");
  return "c_" + latTag + "_" + lonTag;
}

function matchGazetteer(query) {
  const q = String(query || "").trim().toLowerCase();
  if (!q) return null;
  for (let i = 0; i < PRESET_CITY_KEYS.length; i++) {
    const preset = PRESET_CITIES[PRESET_CITY_KEYS[i]];
    if (preset.key === q || preset.aliases.indexOf(q) !== -1) {
      return { preset: preset };
    }
  }
  for (let i = 0; i < CITY_GAZETTEER.length; i++) {
    const entry = CITY_GAZETTEER[i];
    if (entry.key === q || entry.label.toLowerCase() === q) {
      return { gazetteer: entry };
    }
    for (let j = 0; j < entry.aliases.length; j++) {
      if (entry.aliases[j] === q) return { gazetteer: entry };
    }
  }
  for (let i = 0; i < CITY_GAZETTEER.length; i++) {
    const entry = CITY_GAZETTEER[i];
    for (let j = 0; j < entry.aliases.length; j++) {
      if (entry.aliases[j].indexOf(q) !== -1 || q.indexOf(entry.aliases[j]) !== -1) {
        return { gazetteer: entry };
      }
    }
  }
  return null;
}

function parseCoordinateInput(raw) {
  const text = String(raw || "").trim();
  const match = text.match(/^(.*?)\s*(-?\d+(?:\.\d+)?)\s*[,，\s]\s*(-?\d+(?:\.\d+)?)$/);
  if (!match) return null;
  const lat = parseFloat(match[2]);
  const lon = parseFloat(match[3]);
  if (!isFinite(lat) || !isFinite(lon) || lat < -90 || lat > 90 || lon < -180 || lon > 180) {
    return null;
  }
  const name = match[1].trim() || (lat.toFixed(2) + "°, " + lon.toFixed(2) + "°");
  return { label: name, lat: lat, lon: lon };
}

function upsertCustomCity(candidate) {
  const list = loadCustomCities();
  const entry = normalizeCustomCityEntry(candidate);
  if (!entry) return null;
  const next = list.filter(function (item) {
    if (entry.isLocated && item.isLocated) return false;
    return item.key !== entry.key;
  });
  if (entry.isLocated) {
    next.unshift(entry);
  } else {
    next.push(entry);
  }
  saveCustomCities(next);
  selectCity(entry.key);
  return entry;
}

function addCustomCityFromInput(rawInput) {
  const trimmed = String(rawInput || "").trim();
  if (!trimmed) {
    return { ok: false, message: "Enter a city name or coordinates" };
  }

  // 1. Direct "Name lat, lon" or "lat, lon"
  const coords = parseCoordinateInput(trimmed);
  if (coords) {
    const key = makeCustomKey(coords.label, coords.lat, coords.lon);
    const added = upsertCustomCity({
      key: key,
      label: coords.label,
      aliases: [coords.label.toLowerCase(), key],
      lat: coords.lat,
      lon: coords.lon,
      baseTempC: 20.0,
      condition: "partlyCloudy"
    });
    if (weave.isNetworkEnabled()) fetchWeatherNow();
    return { ok: true, city: added };
  }

  // 2. Preset or offline 42-city gazetteer match
  const localMatch = matchGazetteer(trimmed);
  if (localMatch && localMatch.preset) {
    selectCity(localMatch.preset.key);
    if (weave.isNetworkEnabled()) fetchWeatherNow();
    return { ok: true, city: localMatch.preset };
  }
  if (localMatch && localMatch.gazetteer) {
    const g = localMatch.gazetteer;
    const added = upsertCustomCity({
      key: g.key,
      label: g.label,
      aliases: g.aliases,
      lat: g.lat,
      lon: g.lon,
      baseTempC: g.baseTempC,
      condition: g.condition
    });
    if (weave.isNetworkEnabled()) fetchWeatherNow();
    return { ok: true, city: added };
  }

  // 3. Online geocoding lookup via Open-Meteo Geocoding API (requires opt-in network)
  if (weave.isNetworkEnabled()) {
    const geoURL =
      "https://geocoding-api.open-meteo.com/v1/search?name=" +
      encodeURIComponent(trimmed) +
      "&count=1&format=json";
    const res = weave.fetch({
      url: geoURL,
      method: "GET",
      headers: { Accept: "application/json" },
      timeoutSeconds: 8
    });
    if (res && res.ok) {
      try {
        const parsed = JSON.parse(res.body || "{}");
        const hit = parsed && Array.isArray(parsed.results) && parsed.results[0];
        if (hit && typeof hit.latitude === "number" && typeof hit.longitude === "number") {
          const label = String(hit.name || trimmed);
          const key = makeCustomKey(label, hit.latitude, hit.longitude);
          const added = upsertCustomCity({
            key: key,
            label: label,
            aliases: [label.toLowerCase(), trimmed.toLowerCase(), key],
            lat: hit.latitude,
            lon: hit.longitude,
            baseTempC: 20.0,
            condition: "partlyCloudy"
          });
          fetchWeatherNow();
          return { ok: true, city: added };
        }
      } catch (_) {
        // fall through to not-found message
      }
    }
  }

  return {
    ok: false,
    message: weave.isNetworkEnabled()
      ? "City not found — try Name lat,lon"
      : "City not in offline list — enable Auto Fetch or enter lat,lon"
  };
}

function removeCurrentCustomCity() {
  const city = currentCity();
  if (!city || !city.isCustom) return false;
  const list = loadCustomCities().filter(function (item) {
    return item.key !== city.key;
  });
  saveCustomCities(list);
  delete lastReadingsByCity[city.key];
  selectCity("shanghai");
  return true;
}

function locateCurrentCity() {
  if (typeof weave.requestCurrentLocation !== "function") {
    return { ok: false, code: "unavailable", error: "Location service unavailable" };
  }
  const loc = weave.requestCurrentLocation();
  if (!loc || !loc.ok || typeof loc.latitude !== "number" || typeof loc.longitude !== "number") {
    const code = (loc && loc.code) || "unavailable";
    const err = (loc && loc.error) || "Location unavailable";
    return { ok: false, code: code, error: err };
  }

  const rawName = String(loc.city || loc.cityName || "").trim();
  const matched = rawName ? matchGazetteer(rawName) : null;
  const displayName = rawName || (loc.latitude.toFixed(2) + "°, " + loc.longitude.toFixed(2) + "°");
  const baseline = (matched && (matched.preset || matched.gazetteer)) || null;

  const located = upsertCustomCity({
    key: "located",
    label: displayName,
    aliases: [displayName.toLowerCase(), "located"],
    lat: loc.latitude,
    lon: loc.longitude,
    baseTempC: baseline ? baseline.baseTempC : 20.0,
    condition: baseline ? baseline.condition : "partlyCloudy",
    isLocated: true
  });

  if (weave.isNetworkEnabled()) {
    fetchWeatherNow();
  }
  return { ok: true, city: located };
}

// Build a complete, coherent `JadeWeatherDeckModel` for any layout (`compact1x1`, `wide2x1`, `tall1x2`, `canvas2x2`, `compartment`).
function buildWeatherDeckModel(layout, options) {
  const opts = options || {};
  const isPreview = opts.mode === "preview";
  const netEnabled = weave.isNetworkEnabled();
  const city = currentCity();
  const live = !isPreview ? lastReadingsByCity[city.key] : null;
  const overrideCond = activeSceneOverride();

  let condition = live ? live.condition : (isPreview ? "clearDay" : city.condition);
  if (overrideCond && !isPreview) {
    condition = overrideCond;
  }
  const sceneMeta = SCENE_META[condition] || SCENE_META.clearDay;

  let tempC = isPreview ? 22.5 : (live ? live.tempC : city.baseTempC);
  if (!isPreview && overrideCond && !live) {
    tempC = Math.max(-6, city.baseTempC + sceneMeta.deltaC);
  }
  const temperatureLabel = isPreview
    ? "22.5°C"
    : (live && live.isCustom ? live.temperatureText : (live ? live.temperatureText : formatTemp(tempC, 1)));

  const conditionLabel = isPreview
    ? "Clear"
    : (overrideCond ? sceneMeta.key : (live ? live.conditionText : sceneMeta.key));

  const highC = live ? live.highC : Math.round(tempC + 3.5);
  const lowC = live ? live.lowC : Math.round(tempC - 5.0);
  const feelsC = live ? live.feelsC : Math.round(tempC - 0.5);
  const windKmh = live ? live.windKmh : city.windKmh;
  const humidity = live ? live.humidity : city.humidity;
  const uvIndex = live ? live.uvIndex : city.uvIndex;
  const aqi = live ? live.aqi : city.aqi;

  const forecast = live && !overrideCond
    ? { hourly: live.hourly, daily: live.daily }
    : buildSynthesizedForecast(city, tempC, condition);

  let status = "offline";
  let statusBadge = "Offline";
  if (isPreview) {
    status = "preview";
    statusBadge = "Preview";
  } else if (live) {
    status = "live";
    statusBadge = "Live";
  } else if (lastErrorCode) {
    status = "error";
    statusBadge = lastErrorCode;
  } else if (netEnabled) {
    status = "preview";
    statusBadge = "Ready";
  }

  const allCities = allCityList();
  const cities = allCities.map(function (c) {
    return {
      id: "city." + c.key,
      name: c.titleKey,
      isSelected: c.key === city.key,
      actionID: "weather.selectCity." + c.key,
      isLocated: Boolean(c.isLocated)
    };
  });

  const metrics = [
    {
      id: "m.wind",
      label: "weather.metric.wind",
      value: windKmh.toFixed(1) + " km/h",
      detail: null,
      tone: "jade"
    },
    {
      id: "m.humidity",
      label: "weather.metric.humidity",
      value: String(humidity) + "%",
      detail: null,
      tone: "blue"
    },
    {
      id: "m.uv",
      label: "weather.metric.uv",
      value: "UV " + String(uvIndex),
      detail: null,
      tone: uvIndex >= 6 ? "amber" : "emerald"
    },
    {
      id: "m.aqi",
      label: "weather.metric.aqi",
      value: "AQI " + String(aqi),
      detail: null,
      tone: "jade"
    }
  ];

  return {
    layout: layout,
    status: status,
    locationName: isPreview ? "Shanghai" : city.titleKey,
    regionSubtitle: null,
    condition: condition,
    conditionLabel: conditionLabel,
    temperatureLabel: temperatureLabel,
    feelsLikeLabel: "Feels " + formatCompactTemp(feelsC),
    highLowLabel: "H:" + formatCompactTemp(highC) + " L:" + formatCompactTemp(lowC),
    statusBadge: statusBadge,
    updatedLabel: live ? live.updatedTime : null,
    solarProgress: overrideCond ? sceneMeta.solar : city.solarProgress,
    sunriseLabel: city.sunrise,
    sunsetLabel: city.sunset,
    hourly: forecast.hourly,
    daily: forecast.daily,
    metrics: metrics,
    cities: cities,
    refreshActionID: "weather.refresh",
    nextCityActionID: "weather.nextCity",
    cycleSceneActionID: "weather.cycleScene",
    toggleUnitActionID: "weather.toggleUnit",
    locateActionID: "weather.locate",
    showsCardFrame: Boolean(opts.showsCardFrame || layout === "compartment")
  };
}

function buildHubSnapshot() {
  const city = currentCity();
  const live = lastReadingsByCity[city.key];
  const deckModel = buildWeatherDeckModel("compartment", { showsCardFrame: true });

  const cityControls = [
    {
      textInput: {
        id: "weather.hub.cityInput",
        fieldID: "cityQuery",
        label: null,
        placeholder: "weather.city.inputPlaceholder",
        value: "",
        monospaced: false
      }
    },
    {
      actionButton: {
        id: "weather.hub.btn.addCity",
        title: "weather.action.addCity",
        iconName: "plus",
        actionID: "weather.addCustomCity",
        emphasis: "primary"
      }
    },
    {
      actionButton: {
        id: "weather.hub.btn.locate",
        title: "weather.action.locate",
        iconName: "locationPin",
        actionID: "weather.locate",
        emphasis: "soft"
      }
    }
  ];

  if (city.isCustom) {
    cityControls.push({
      actionButton: {
        id: "weather.hub.btn.removeCity",
        title: "weather.action.removeCity",
        iconName: "trash",
        actionID: "weather.removeCurrentCity",
        emphasis: "subtle"
      }
    });
  }

  return {
    title: "weather.title",
    subtitle: live ? live.temperatureText : city.label,
    iconName: "sunHorizon",
    revision: revision,
    nodes: [
      {
        weatherDeck: {
          id: "weather.hub.observatory",
          model: deckModel
        }
      },
      {
        hstack: {
          id: "weather.hub.cityBar",
          spacing: 8,
          children: cityControls
        }
      }
    ]
  };
}

function buildIslandWidgetSnapshot(size, isCompartment, mode) {
  const layout = isCompartment
    ? "compartment"
    : size === "small1x1"
      ? "compact1x1"
      : size === "wide2x1"
        ? "wide2x1"
        : size === "tall1x2"
          ? "tall1x2"
          : "canvas2x2";

  const model = buildWeatherDeckModel(layout, {
    mode: mode,
    showsCardFrame: isCompartment
  });
  const city = currentCity();

  return {
    title: "weather.title",
    subtitle: model.temperatureLabel + " · " + city.label,
    iconName: "sunHorizon",
    revision: revision,
    nodes: [
      {
        weatherDeck: {
          id: "weather.widget." + layout,
          model: model
        }
      }
    ]
  };
}

function buildComfortToolboxSnapshot(fieldValues) {
  const fields = fieldValues || {};
  const tempRaw = fields.tempC !== undefined ? String(fields.tempC) : toolboxState.tempC;
  const windRaw = fields.windKmh !== undefined ? String(fields.windKmh) : toolboxState.windKmh;
  const humRaw = fields.humidity !== undefined ? String(fields.humidity) : toolboxState.humidity;
  toolboxState = { tempC: tempRaw, windKmh: windRaw, humidity: humRaw };

  const tC = parseFloat(tempRaw);
  const wKmh = parseFloat(windRaw);
  const rh = parseFloat(humRaw);
  const validT = !isNaN(tC);
  const t = validT ? tC : 22.5;
  const w = !isNaN(wKmh) ? Math.max(0, wKmh) : 11.2;
  const h = !isNaN(rh) ? Math.max(0, Math.min(100, rh)) : 58;

  const tF = (t * 9) / 5 + 32;
  const tK = t + 273.15;
  const e = (h / 100) * 6.105 * Math.exp((17.27 * t) / (237.7 + t));
  const apparentC = t + 0.33 * e - 0.7 * (w / 3.6) - 4.0;

  return {
    title: "weather.tool.comfortCalc",
    subtitle: apparentC.toFixed(1) + "°C",
    iconName: "sunHorizon",
    revision: revision,
    nodes: [
      {
        card: {
          id: "weather.tool.inputs",
          title: "weather.tool.comfortCalc",
          subtitle: null,
          iconName: "sunHorizon",
          children: [
            {
              textInput: {
                id: "weather.tool.tempC",
                fieldID: "tempC",
                label: "°C",
                placeholder: "22.5",
                value: tempRaw,
                monospaced: true
              }
            },
            {
              textInput: {
                id: "weather.tool.windKmh",
                fieldID: "windKmh",
                label: "km/h",
                placeholder: "11.2",
                value: windRaw,
                monospaced: true
              }
            },
            {
              textInput: {
                id: "weather.tool.humidity",
                fieldID: "humidity",
                label: "% RH",
                placeholder: "58",
                value: humRaw,
                monospaced: true
              }
            },
            {
              actionButton: {
                id: "weather.tool.compute",
                title: "Compute",
                iconName: "sparkles",
                actionID: "weather.tool.recalculate",
                emphasis: "primary"
              }
            }
          ]
        }
      },
      {
        card: {
          id: "weather.tool.results",
          title: "Telemetry",
          subtitle: null,
          iconName: "sparkles",
          children: [
            { keyValue: { id: "weather.tool.out.feels", label: "Apparent", value: apparentC.toFixed(1) + " °C", monospaced: true } },
            { keyValue: { id: "weather.tool.out.f", label: "Fahrenheit", value: tF.toFixed(1) + " °F", monospaced: true } },
            { keyValue: { id: "weather.tool.out.k", label: "Kelvin", value: tK.toFixed(2) + " K", monospaced: true } }
          ]
        }
      }
    ]
  };
}

function selectCity(key) {
  const found = findCityByKey(key);
  if (!found) return false;
  weave.settingSet("city", found.key);
  scenePreviewIndex = -1;
  revision += 1;
  syncIslandWing(lastReadingsByCity[found.key], found);
  return true;
}

function cycleNextCity() {
  const list = allCityList();
  const activeKey = currentCityKey();
  let idx = 0;
  for (let i = 0; i < list.length; i++) {
    if (list[i].key === activeKey) {
      idx = i;
      break;
    }
  }
  const nextCity = list[(idx + 1) % list.length];
  selectCity(nextCity.key);
  return nextCity;
}

function cycleSkyScene() {
  scenePreviewIndex = (scenePreviewIndex + 1) % SCENE_ORDER.length;
  revision += 1;
  return SCENE_ORDER[scenePreviewIndex];
}

function toggleUnits() {
  const next = currentUnits() === "fahrenheit" ? "celsius" : "fahrenheit";
  weave.settingSet("units", next);
  revision += 1;
  return next;
}

function matchCityFromText(rawText) {
  const lower = String(rawText || "").toLowerCase();
  const list = allCityList();
  for (let i = 0; i < list.length; i++) {
    const city = list[i];
    for (let j = 0; j < city.aliases.length; j++) {
      if (lower.indexOf(city.aliases[j]) !== -1) {
        return city;
      }
    }
  }
  return null;
}

function dispatchSharedAction(actionID, fieldValues) {
  if (actionID === "weather.refresh") {
    const outcome = fetchWeatherNow();
    if (outcome.ok) {
      weave.toast(outcome.reading.title + " · " + outcome.reading.temperatureText, "success");
    } else {
      weave.toast("Weather blocked: " + outcome.code, "warning");
    }
    return true;
  }
  if (actionID === "weather.locate") {
    const outcome = locateCurrentCity();
    if (outcome.ok && outcome.city) {
      weave.toast("Qinglan · " + outcome.city.label, "success");
    } else {
      weave.toast("Location unavailable: " + outcome.code, "warning");
    }
    return true;
  }
  if (actionID === "weather.addCustomCity") {
    const query = fieldValues && fieldValues.cityQuery !== undefined ? String(fieldValues.cityQuery) : "";
    const outcome = addCustomCityFromInput(query);
    if (outcome.ok && outcome.city) {
      weave.toast("Qinglan · " + outcome.city.label, "success");
    } else {
      weave.toast(outcome.message || "Unable to add city", "warning");
    }
    return true;
  }
  if (actionID === "weather.removeCurrentCity") {
    if (removeCurrentCustomCity()) {
      weave.toast("Qinglan · City removed", "info");
    }
    return true;
  }
  if (actionID === "weather.cycleScene") {
    const nextScene = cycleSkyScene();
    weave.toast("Qinglan · " + (SCENE_META[nextScene] ? SCENE_META[nextScene].label : nextScene), "info");
    return true;
  }
  if (actionID === "weather.nextCity") {
    const nextCity = cycleNextCity();
    weave.toast("Qinglan · " + nextCity.label, "info");
    return true;
  }
  if (actionID === "weather.toggleUnit") {
    const nextUnit = toggleUnits();
    weave.toast("Qinglan · " + (nextUnit === "fahrenheit" ? "°F" : "°C"), "info");
    return true;
  }
  if (actionID && actionID.indexOf("weather.selectCity.") === 0) {
    const cityKey = actionID.slice("weather.selectCity.".length);
    if (selectCity(cityKey)) {
      const selected = findCityByKey(cityKey);
      if (selected) weave.toast("Qinglan · " + selected.label, "info");
      return true;
    }
  }
  return false;
}

// MARK: - Plugin Entry Export

module.exports = {
  activate: function () {
    // ADR-026: strictly zero outbound network calls during activation.
    weave.log("info", "qinglan weather (v2.0.0) activated offline");
  },

  deactivate: function () {
    weave.withdrawWings();
  },

  onSettingChanged: function (key, value) {
    revision += 1;
    if (key === "sceneOverride") {
      scenePreviewIndex = -1;
    }
    if (key === "showWingBadge") {
      if (value === false) {
        weave.withdrawWings();
      } else {
        const city = currentCity();
        syncIslandWing(lastReadingsByCity[city.key], city);
      }
    }
  },

  // Host-managed periodic auto-refresh hook (`ADR-026`, `MOT-03`)
  onScheduledRefresh: function () {
    if (weave.settingGet("autoRefreshEnabled") !== true) {
      return false;
    }
    if (!weave.isNetworkEnabled()) {
      return false;
    }
    const outcome = fetchWeatherNow();
    return Boolean(outcome && outcome.ok);
  },

  // Hub Sidebar Observatory Studio
  renderHubView: function () {
    return buildHubSnapshot();
  },

  handleHubAction: function (actionID, fieldValues) {
    dispatchSharedAction(actionID, fieldValues || {});
    return buildHubSnapshot();
  },

  // 4-Size Island Bento + Dedicated Compartment + Menu Bar Popover
  renderIslandWidget: function (widgetID, size, isCompartment, fieldValues, renderContext) {
    const mode = (renderContext && renderContext.mode) || "live";
    return buildIslandWidgetSnapshot(size, Boolean(isCompartment), mode);
  },

  handleIslandWidgetAction: function (actionID, widgetID, size, isCompartment, fieldValues) {
    dispatchSharedAction(actionID, fieldValues || {});
    return buildIslandWidgetSnapshot(size, Boolean(isCompartment), "live");
  },

  // Dormant Island Live Wing
  islandLiveWingSnapshot: function (widgetID) {
    const city = currentCity();
    const live = lastReadingsByCity[city.key];
    return {
      widgetID: widgetID,
      iconName: "sunHorizon",
      leftLabel: city.label,
      rightLabel: live ? live.temperatureText : formatTemp(city.baseTempC, 1),
      badgeCount: null,
      priority: 12
    };
  },

  // Offline Toolbox Micro-Tool
  renderToolboxTool: function (toolID, fieldValues) {
    return buildComfortToolboxSnapshot(fieldValues);
  },

  handleToolboxAction: function (toolID, actionID, fieldValues) {
    revision += 1;
    return buildComfortToolboxSnapshot(fieldValues);
  },

  // Weave Flow Steps
  executeFlowStep: function (stepID, inputs) {
    if (stepID === "weather.fetchSummary") {
      const outcome = fetchWeatherNow();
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
    }

    if (stepID === "weather.formatWeatherCard") {
      const city = currentCity();
      const live = lastReadingsByCity[city.key];
      const temp = live ? live.temperatureText : formatTemp(city.baseTempC, 1);
      const cond = live ? live.conditionText : (SCENE_META[city.condition] ? SCENE_META[city.condition].label : "Clear");
      const wind = (live ? live.windKmh : city.windKmh).toFixed(1) + " km/h";
      const note = inputs && inputs[0] && inputs[0].text ? "\n\n" + inputs[0].text : "";
      const card =
        "### Qinglan · " + city.label + "\n" +
        "- Temperature: " + temp + " (" + cond + ")\n" +
        "- Wind: " + wind + " · Humidity: " + (live ? live.humidity : city.humidity) + "%" +
        note;
      return [
        {
          kind: "text",
          text: card,
          stem: "qinglan-weather-card",
          fileExtension: "md"
        }
      ];
    }

    return inputs;
  },

  // Weave Desk Context Action
  executeDeskContextAction: function (actionID, assets) {
    if (actionID !== "weather.desk.extractCity") return;
    const combined = (assets || []).map(function (a) { return a.text || ""; }).join(" ");
    const matched = matchCityFromText(combined);
    if (matched) {
      selectCity(matched.key);
      weave.toast("Qinglan → " + matched.label, "success");
    } else {
      weave.toast("Qinglan: no city matched", "info");
    }
  },

  // Golden Weft / Desk Inline Asset Transform
  applyAssetTransform: function (transformID, text) {
    if (transformID !== "weather.transform.appendForecast") return text;
    const city = currentCity();
    const live = lastReadingsByCity[city.key];
    const temp = live ? live.temperatureText : formatTemp(city.baseTempC, 1);
    const cond = live ? live.conditionText : (SCENE_META[city.condition] ? SCENE_META[city.condition].label : "Clear");
    const stamp = "[" + city.label + " · " + temp + " " + cond + "]";
    const trimmed = String(text || "").trim();
    return trimmed ? trimmed + "\n" + stamp : stamp;
  },

  // Island Top-Edge Drag & Drop Handler
  handleIslandDrop: function (fileNames) {
    const joined = (fileNames || []).join(" ");
    const matched = matchCityFromText(joined);
    if (matched) {
      selectCity(matched.key);
      return "Qinglan switched to " + matched.label;
    }
    return "Qinglan inspected " + String((fileNames || []).length) + " item(s)";
  },

  // Quick Commands & Global Shortcut
  executeQuickCommand: function (commandID) {
    dispatchSharedAction(commandID);
  },

  executeShortcut: function (actionID) {
    if (actionID === "weather.shortcut.refresh") {
      dispatchSharedAction("weather.refresh");
    }
  },

  // Standalone Menu Bar Dropdown Actions
  executeMenuBarItem: function (itemID) {
    if (itemID === "weather.menubar.refresh") dispatchSharedAction("weather.refresh");
    else if (itemID === "weather.menubar.locate") dispatchSharedAction("weather.locate");
    else if (itemID === "weather.menubar.cycleScene") dispatchSharedAction("weather.cycleScene");
    else if (itemID === "weather.menubar.nextCity") dispatchSharedAction("weather.nextCity");
    else if (itemID === "weather.menubar.toggleUnit") dispatchSharedAction("weather.toggleUnit");
  },

  // Menu Bar Control Center Contribution (`ADR-039`)
  controlCenterState: function (controlID, size, mistEnabled) {
    if (mistEnabled) {
      return { controlID: controlID, isActive: false, isEnabled: false, isMistRedacted: true };
    }
    if (controlID === "weather.cc.refresh") {
      const city = activeCity();
      const live = lastReadingsByCity[city.key];
      return {
        controlID: controlID,
        subtitle: live ? live.temperatureText : city.label,
        isActive: false,
        isEnabled: true
      };
    }
    if (controlID === "weather.cc.card") {
      const widgetSize = size === "card2x2" ? "small1x1" : "wide2x1";
      return {
        controlID: controlID,
        isActive: true,
        isEnabled: true,
        cardSnapshot: plugin.renderIslandWidget(WIDGET_ID, widgetSize, false, {}, { mode: "live" })
      };
    }
    return { controlID: controlID, isActive: false, isEnabled: false };
  },

  performControlCenterAction: function (controlID, action, size) {
    if (controlID === "weather.cc.refresh") {
      dispatchSharedAction("weather.refresh");
      return plugin.controlCenterState(controlID, size, false);
    }
    if (controlID === "weather.cc.card" && action && action.type === "declarativeEvent") {
      const widgetSize = size === "card2x2" ? "small1x1" : "wide2x1";
      const updated = plugin.handleIslandWidgetAction(
        { surfaceID: action.surfaceID || WIDGET_ID, actionID: action.actionID, fieldValues: action.fieldValues || {} },
        WIDGET_ID,
        widgetSize,
        false
      );
      return {
        controlID: controlID,
        isActive: true,
        isEnabled: true,
        cardSnapshot: updated
      };
    }
    return plugin.controlCenterState(controlID, size, false);
  },

  // Unified Top-Right Workspace Search (`⌘K`)
  searchWorkspace: function (query) {
    const q = String(query || "").trim().toLowerCase();
    const results = [];
    const list = allCityList();

    for (let i = 0; i < list.length; i++) {
      const city = list[i];
      const hit = !q || city.aliases.some(function (a) { return a.indexOf(q) !== -1; });
      if (hit) {
        const live = lastReadingsByCity[city.key];
        results.push({
          id: "city:" + city.key,
          pluginID: weave.pluginID,
          title: city.label,
          subtitle: live ? live.temperatureText + " · " + live.conditionText : formatTemp(city.baseTempC, 1),
          iconName: city.isLocated ? "locationPin" : "sunHorizon",
          categoryLabel: "Qinglan",
          score: city.key === currentCityKey() ? 1.0 : 0.85
        });
      }
    }

    for (let i = 0; i < SCENE_ORDER.length; i++) {
      const key = SCENE_ORDER[i];
      const meta = SCENE_META[key];
      if (q && (key.toLowerCase().indexOf(q) !== -1 || meta.label.toLowerCase().indexOf(q) !== -1)) {
        results.push({
          id: "scene:" + key,
          pluginID: weave.pluginID,
          title: meta.label,
          subtitle: "Sky Animation Scene",
          iconName: "sparkles",
          categoryLabel: "Qinglan",
          score: 0.78
        });
      }
    }

    return results.slice(0, 6);
  },

  openSearchResult: function (resultID) {
    const raw = String(resultID || "");
    if (raw.indexOf("city:") === 0) {
      const key = raw.slice(5);
      if (selectCity(key)) {
        const selected = findCityByKey(key);
        if (selected) weave.toast("Qinglan · " + selected.label, "info");
      }
    } else if (raw.indexOf("scene:") === 0) {
      const key = raw.slice(6);
      const idx = SCENE_ORDER.indexOf(key);
      if (idx >= 0) {
        scenePreviewIndex = idx;
        revision += 1;
        weave.toast("Qinglan · " + SCENE_META[key].label, "info");
      }
    }
  },

  // Deep Links (`weavepivot://plugin/com.primordialweave.sample.weather/<action>`)
  handleDeepLink: function (action, params) {
    const p = params || {};
    if (action === "refresh") {
      const outcome = fetchWeatherNow();
      return {
        succeeded: outcome.ok,
        message: outcome.ok
          ? outcome.reading.title + ": " + outcome.reading.temperatureText
          : outcome.code
      };
    }
    if (action === "locate") {
      const outcome = locateCurrentCity();
      return {
        succeeded: outcome.ok,
        message: outcome.ok && outcome.city ? "Located " + outcome.city.label : outcome.code
      };
    }
    if (action === "city") {
      const name = String(p.name || p.city || "").trim();
      if (selectCity(name.toLowerCase())) {
        const selected = findCityByKey(name.toLowerCase());
        return { succeeded: true, message: "City switched to " + (selected ? selected.label : name) };
      }
      const added = addCustomCityFromInput(name);
      if (added.ok && added.city) {
        return { succeeded: true, message: "City switched to " + added.city.label };
      }
      return { succeeded: false, message: "Unknown city: " + name };
    }
    if (action === "scene") {
      const kind = String(p.kind || "");
      const idx = SCENE_ORDER.indexOf(kind);
      if (idx >= 0) {
        scenePreviewIndex = idx;
        revision += 1;
        return { succeeded: true, message: "Sky scene set to " + kind };
      }
      return { succeeded: false, message: "Unknown scene: " + kind };
    }
    return { succeeded: false, message: "Unsupported action: " + String(action) };
  },

  // Diagnostics & Privacy Audit
  diagnosticMetrics: function () {
    return {
      pluginVersion: "2.0.0",
      city: currentCityKey(),
      customCityCount: String(loadCustomCities().length),
      units: currentUnits(),
      networkEnabled: String(weave.isNetworkEnabled()),
      autoRefreshEnabled: String(weave.settingGet("autoRefreshEnabled") === true),
      refreshIntervalMinutes: String(weave.settingGet("refreshIntervalMinutes") || "30"),
      hasSecret: String(weave.hasSecret("api_key")),
      fetchCount: String(fetchCount),
      sceneOverride: activeSceneOverride() || "auto",
      lastError: lastErrorCode || "none",
      auditFile: lastCachedAuditPath || "none"
    };
  }
};
