// 万象 · Wanxiang (`com.primordialweave.sample.weather`, v2.0.0)
// Official full-capability reference plugin for WeavePivot's JavaScriptCore sandbox (`ADR-022`, `ADR-025`, `ADR-026`).
//
// Core invariants:
//   - Offline-first (`ADR-026`): zero outbound network calls in `activate()` or `render*()`.
//   - Auto-fetch on city switch: when outbound network is opted-in, switching cities via widget,
//     compartment, Hub, Settings, search, Desk, drop, or deep link fetches live weather automatically.
//   - Canonical Celsius cache: live & forecast values are cached in °C and formatted dynamically for °C/°F.
//   - Zero noisy toasts: deck status, city highlight, live readings, and wing badges communicate state directly.

const WIDGET_ID = "com.primordialweave.sample.weather.card";
const WING_ID = "com.primordialweave.sample.weather.wing";
const PRESET_CITY_KEYS = ["shanghai", "hangzhou", "beijing", "tokyo", "sanfrancisco", "london"];
const READINGS_CACHE_PATH = "readings-cache.json";
const LIVE_CACHE_TTL_MS = 180000;
const MAX_CACHED_READINGS = 24;

const PRESET_SUGGESTION_META = {
  shanghai:     { name: "上海", subtitle: "上海 · Shanghai", aliases: ["shanghai", "sh", "上海", "沪"] },
  hangzhou:     { name: "杭州", subtitle: "浙江 · Hangzhou", aliases: ["hangzhou", "hz", "杭州", "西湖", "浙"] },
  beijing:      { name: "北京", subtitle: "北京 · Beijing", aliases: ["beijing", "bj", "北京", "京"] },
  tokyo:        { name: "东京", subtitle: "日本 · Tokyo", aliases: ["tokyo", "dongjing", "dj", "东京", "東京"] },
  sanfrancisco: { name: "旧金山", subtitle: "美国 · San Francisco", aliases: ["san francisco", "sanfrancisco", "sf", "jiujinshan", "jjs", "旧金山"] },
  london:       { name: "伦敦", subtitle: "英国 · London", aliases: ["london", "lundun", "ld", "伦敦"] }
};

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

// Expanded offline bilingual gazetteer (~145 Chinese & global cities) for 0 ms local autocomplete
// and offline city addition even before outbound networking is enabled.
// Tuple: [key, label, subtitle, aliasesSpaceSeparated, lat, lon, baseTempC, condition]
const RAW_GAZETTEER_ROWS = [
  // 中国一线、新一线、直辖市与港澳台
  ["shenzhen", "深圳", "广东 · Shenzhen", "shenzhen sz 深圳 深", 22.5431, 114.0579, 26.2, "partlyCloudy"],
  ["guangzhou", "广州", "广东 · Guangzhou", "guangzhou gz canton 广州 穗", 23.1291, 113.2644, 25.8, "partlyCloudy"],
  ["chengdu", "成都", "四川 · Chengdu", "chengdu cd 成都 蓉", 30.5728, 104.0668, 18.6, "cloudy"],
  ["chongqing", "重庆", "重庆 · Chongqing", "chongqing cq 重庆 渝", 29.4316, 106.9123, 20.4, "fog"],
  ["nanjing", "南京", "江苏 · Nanjing", "nanjing nj 南京 宁", 32.0603, 118.7969, 20.5, "clearDay"],
  ["suzhou", "苏州", "江苏 · Suzhou", "suzhou sz 苏州 姑苏", 31.2989, 120.5853, 21.4, "partlyCloudy"],
  ["wuhan", "武汉", "湖北 · Wuhan", "wuhan wh 武汉 汉", 30.5928, 114.3055, 21.2, "clearDay"],
  ["xian", "西安", "陕西 · Xi'an", "xian xi'an xa 西安 长安", 34.3416, 108.9398, 17.8, "clearDay"],
  ["xiamen", "厦门", "福建 · Xiamen", "xiamen xm 厦门 鹭岛", 24.4798, 118.0894, 24.1, "clearDay"],
  ["qingdao", "青岛", "山东 · Qingdao", "qingdao qd 青岛", 36.0671, 120.3826, 16.5, "partlyCloudy"],
  ["changsha", "长沙", "湖南 · Changsha", "changsha cs 长沙", 28.2282, 112.9388, 21.6, "rain"],
  ["zhengzhou", "郑州", "河南 · Zhengzhou", "zhengzhou zz 郑州", 34.7466, 113.6253, 18.9, "clearDay"],
  ["tianjin", "天津", "天津 · Tianjin", "tianjin tj 天津 津", 39.3434, 117.3616, 16.8, "partlyCloudy"],
  ["kunming", "昆明", "云南 · Kunming", "kunming km 昆明 春城", 24.8801, 102.8329, 19.5, "clearDay"],
  ["harbin", "哈尔滨", "黑龙江 · Harbin", "harbin haerbin heb 哈尔滨 冰城", 45.8038, 126.5349, -2.4, "snow"],
  ["shenyang", "沈阳", "辽宁 · Shenyang", "shenyang sy 沈阳", 41.8057, 123.4315, 8.2, "partlyCloudy"],
  ["dalian", "大连", "辽宁 · Dalian", "dalian dl 大连", 38.9140, 121.6147, 13.4, "clearDay"],
  ["fuzhou", "福州", "福建 · Fuzhou", "fuzhou fz 福州", 26.0745, 119.2965, 23.4, "partlyCloudy"],
  ["hefei", "合肥", "安徽 · Hefei", "hefei hf 合肥", 31.8206, 117.2272, 20.1, "partlyCloudy"],
  ["jinan", "济南", "山东 · Jinan", "jinan jn 济南 泉城", 36.6512, 117.1201, 18.2, "clearDay"],
  ["ningbo", "宁波", "浙江 · Ningbo", "ningbo nb 宁波", 29.8683, 121.5440, 21.0, "partlyCloudy"],
  ["wuxi", "无锡", "江苏 · Wuxi", "wuxi wx 无锡", 31.4912, 120.3119, 21.2, "clearDay"],
  ["guiyang", "贵阳", "贵州 · Guiyang", "guiyang gy 贵阳", 26.6470, 106.6302, 16.4, "rain"],
  ["haikou", "海口", "海南 · Haikou", "haikou hk 海口", 20.0440, 110.1999, 27.6, "partlyCloudy"],
  ["sanya", "三亚", "海南 · Sanya", "sanya sy 三亚", 18.2528, 109.5119, 28.8, "clearDay"],
  ["lhasa", "拉萨", "西藏 · Lhasa", "lhasa lasa ls 拉萨", 29.6500, 91.1000, 11.2, "clearDay"],
  ["urumqi", "乌鲁木齐", "新疆 · Urumqi", "urumqi wulumuqi wlmq 乌鲁木齐", 43.8256, 87.6168, 6.5, "snow"],
  ["taipei", "台北", "台湾 · Taipei", "taipei taibei tb 台北 臺北", 25.0330, 121.5654, 24.5, "rain"],
  ["kaohsiung", "高雄", "台湾 · Kaohsiung", "kaohsiung gaoxiong gx 高雄", 22.6273, 120.3014, 26.8, "clearDay"],
  ["taichung", "台中", "台湾 · Taichung", "taichung taizhong tz 台中 臺中", 24.1477, 120.6736, 25.2, "partlyCloudy"],
  ["hongkong", "香港", "中国香港 · Hong Kong", "hongkong xianggang xg hk 香港", 22.3193, 114.1694, 25.4, "partlyCloudy"],
  ["macao", "澳门", "中国澳门 · Macao", "macao macau aomen am 澳门 澳門", 22.1987, 113.5439, 25.2, "partlyCloudy"],
  // 京津冀与华北
  ["shijiazhuang", "石家庄", "河北 · Shijiazhuang", "shijiazhuang sjz 石家庄", 38.0428, 114.5149, 15.6, "clearDay"],
  ["langfang", "廊坊", "河北 · Langfang", "langfang lf 廊坊 廊坊市", 39.5380, 116.6838, 15.8, "clearDay"],
  ["tangshan", "唐山", "河北 · Tangshan", "tangshan ts 唐山", 39.6309, 118.1802, 14.9, "partlyCloudy"],
  ["baoding", "保定", "河北 · Baoding", "baoding bd 保定", 38.8739, 115.4646, 15.5, "clearDay"],
  ["qinhuangdao", "秦皇岛", "河北 · Qinhuangdao", "qinhuangdao qhd 秦皇岛", 39.9354, 119.6005, 13.8, "partlyCloudy"],
  ["handan", "邯郸", "河北 · Handan", "handan hd 邯郸", 36.6256, 114.5390, 16.9, "clearDay"],
  ["cangzhou", "沧州", "河北 · Cangzhou", "cangzhou cz 沧州", 38.3045, 116.8388, 15.7, "clearDay"],
  ["taiyuan", "太原", "山西 · Taiyuan", "taiyuan ty 太原", 37.8706, 112.5489, 13.2, "clearDay"],
  ["hohhot", "呼和浩特", "内蒙古 · Hohhot", "hohhot huhehaote hhht 呼和浩特", 40.8426, 111.7492, 9.8, "clearDay"],
  // 长三角（苏浙皖）
  ["changzhou", "常州", "江苏 · Changzhou", "changzhou cz 常州", 31.8112, 119.9741, 20.8, "partlyCloudy"],
  ["nantong", "南通", "江苏 · Nantong", "nantong nt 南通", 31.9802, 120.8943, 20.4, "partlyCloudy"],
  ["yangzhou", "扬州", "江苏 · Yangzhou", "yangzhou yz 扬州", 32.3942, 119.4129, 20.2, "clearDay"],
  ["xuzhou", "徐州", "江苏 · Xuzhou", "xuzhou xz 徐州", 34.2058, 117.2841, 18.4, "clearDay"],
  ["zhenjiang", "镇江", "江苏 · Zhenjiang", "zhenjiang zj 镇江", 32.1878, 119.4258, 20.3, "partlyCloudy"],
  ["wenzhou", "温州", "浙江 · Wenzhou", "wenzhou wz 温州", 27.9938, 120.6994, 22.4, "partlyCloudy"],
  ["jiaxing", "嘉兴", "浙江 · Jiaxing", "jiaxing jx 嘉兴", 30.7468, 120.7555, 21.1, "partlyCloudy"],
  ["shaoxing", "绍兴", "浙江 · Shaoxing", "shaoxing sx 绍兴", 30.0303, 120.5802, 20.9, "fog"],
  ["jinhua", "金华", "浙江 · Jinhua", "jinhua jh 金华", 29.0791, 119.6474, 21.3, "clearDay"],
  ["taizhou_zj", "台州", "浙江 · Taizhou", "taizhou tz 台州", 28.6564, 121.4208, 21.8, "partlyCloudy"],
  ["huzhou", "湖州", "浙江 · Huzhou", "huzhou hz 湖州", 30.8943, 120.0868, 20.6, "fog"],
  ["wuhu", "芜湖", "安徽 · Wuhu", "wuhu wh 芜湖", 31.3529, 118.4329, 20.5, "partlyCloudy"],
  ["nanchang", "南昌", "江西 · Nanchang", "nanchang nc 南昌", 28.6829, 115.8582, 21.5, "partlyCloudy"],
  // 珠三角与东南
  ["dongguan", "东莞", "广东 · Dongguan", "dongguan dg 东莞", 23.0207, 113.7518, 26.0, "partlyCloudy"],
  ["foshan", "佛山", "广东 · Foshan", "foshan fs 佛山", 23.0215, 113.1214, 25.9, "partlyCloudy"],
  ["zhuhai", "珠海", "广东 · Zhuhai", "zhuhai zh 珠海", 22.2710, 113.5767, 25.6, "clearDay"],
  ["huizhou", "惠州", "广东 · Huizhou", "huizhou hz 惠州", 23.1118, 114.4162, 25.4, "partlyCloudy"],
  ["zhongshan", "中山", "广东 · Zhongshan", "zhongshan zs 中山", 22.5176, 113.3928, 25.7, "partlyCloudy"],
  ["shantou", "汕头", "广东 · Shantou", "shantou st 汕头", 23.3541, 116.6820, 24.8, "clearDay"],
  ["quanzhou", "泉州", "福建 · Quanzhou", "quanzhou qz 泉州", 24.8741, 118.6757, 23.9, "clearDay"],
  ["nanning", "南宁", "广西 · Nanning", "nanning nn 南宁", 22.8170, 108.3665, 25.2, "partlyCloudy"],
  ["guilin", "桂林", "广西 · Guilin", "guilin gl 桂林", 25.2736, 110.2902, 21.4, "fog"],
  // 齐鲁、华中、西南、西北与东北
  ["yantai", "烟台", "山东 · Yantai", "yantai yt 烟台", 37.4638, 121.4479, 15.8, "clearDay"],
  ["weifang", "潍坊", "山东 · Weifang", "weifang wf 潍坊", 36.7067, 119.1618, 17.1, "clearDay"],
  ["weihai", "威海", "山东 · Weihai", "weihai wh 威海", 37.5131, 122.1204, 15.2, "clearDay"],
  ["linyi", "临沂", "山东 · Linyi", "linyi ly 临沂", 35.1047, 118.3564, 17.8, "clearDay"],
  ["luoyang", "洛阳", "河南 · Luoyang", "luoyang ly 洛阳", 34.6197, 112.4540, 18.2, "clearDay"],
  ["yichang", "宜昌", "湖北 · Yichang", "yichang yc 宜昌", 30.6919, 111.2865, 20.6, "cloudy"],
  ["dali", "大理", "云南 · Dali", "dali dl 大理", 25.6065, 100.2676, 17.8, "clearDay"],
  ["lijiang", "丽江", "云南 · Lijiang", "lijiang lj 丽江", 26.8550, 100.2278, 15.4, "clearDay"],
  ["changchun", "长春", "吉林 · Changchun", "changchun cc 长春", 43.8171, 125.3235, 4.6, "partlyCloudy"],
  ["lanzhou", "兰州", "甘肃 · Lanzhou", "lanzhou lz 兰州", 36.0611, 103.8343, 13.5, "clearDay"],
  ["xining", "西宁", "青海 · Xining", "xining xn 西宁", 36.6171, 101.7782, 10.2, "clearDay"],
  ["yinchuan", "银川", "宁夏 · Yinchuan", "yinchuan yc 银川", 38.4872, 106.2309, 12.6, "clearDay"],
  // 东亚与东南亚
  ["singapore", "Singapore", "新加坡 · Singapore", "singapore xinjiapo xjp 新加坡 狮城", 1.3521, 103.8198, 29.4, "thunderstorm"],
  ["seoul", "Seoul", "韩国 · 首尔", "seoul shouer se 首尔 서울", 37.5665, 126.9780, 15.2, "clearDay"],
  ["busan", "Busan", "韩国 · 釜山", "busan fushan fs 釜山", 35.1796, 129.0756, 16.8, "partlyCloudy"],
  ["osaka", "Osaka", "日本 · 大阪", "osaka daban db 大阪", 34.6937, 135.5023, 19.0, "partlyCloudy"],
  ["kyoto", "Kyoto", "日本 · 京都", "kyoto jingdu jd 京都", 35.0116, 135.7681, 17.6, "fog"],
  ["sapporo", "Sapporo", "日本 · 札幌", "sapporo zhahuang zh 札幌", 43.0618, 141.3545, 7.2, "snow"],
  ["fukuoka", "Fukuoka", "日本 · 福冈", "fukuoka fugang fg 福冈", 33.5902, 130.4017, 19.4, "clearDay"],
  ["bangkok", "Bangkok", "泰国 · 曼谷", "bangkok mangu mg 曼谷", 13.7563, 100.5018, 31.2, "partlyCloudy"],
  ["kualalumpur", "Kuala Lumpur", "马来西亚 · 吉隆坡", "kualalumpur kl jilongpo jlp 吉隆坡", 3.1390, 101.6869, 29.8, "thunderstorm"],
  ["jakarta", "Jakarta", "印尼 · 雅加达", "jakarta yajiada yjd 雅加达", -6.2088, 106.8456, 30.2, "partlyCloudy"],
  ["manila", "Manila", "菲律宾 · 马尼拉", "manila manila mnl 马尼拉", 14.5995, 120.9842, 30.4, "partlyCloudy"],
  ["hochiminh", "Ho Chi Minh City", "越南 · 胡志明市", "hochiminh saigon huzhiming hzm 胡志明市 西贡", 10.8231, 106.6297, 30.6, "partlyCloudy"],
  ["hanoi", "Hanoi", "越南 · 河内", "hanoi henei hn 河内", 21.0278, 105.8342, 25.4, "cloudy"],
  ["mumbai", "Mumbai", "印度 · 孟买", "mumbai mengmai mm 孟买", 19.0760, 72.8777, 29.5, "partlyCloudy"],
  ["newdelhi", "New Delhi", "印度 · 新德里", "newdelhi delhi xindeli xdl 新德里 德里", 28.6139, 77.2090, 27.2, "clearDay"],
  ["bengaluru", "Bengaluru", "印度 · 班加罗尔", "bengaluru bangalore banjialuoer 班加罗尔", 12.9716, 77.5946, 25.8, "partlyCloudy"],
  ["dubai", "Dubai", "阿联酋 · 迪拜", "dubai dibai db 迪拜", 25.2048, 55.2708, 32.0, "clearDay"],
  ["istanbul", "Istanbul", "土耳其 · 伊斯坦布尔", "istanbul yisitanbuer 伊斯坦布尔", 41.0082, 28.9784, 17.5, "partlyCloudy"],
  // 大洋洲
  ["sydney", "Sydney", "澳大利亚 · 悉尼", "sydney xini xn 悉尼", -33.8688, 151.2093, 21.8, "clearDay"],
  ["melbourne", "Melbourne", "澳大利亚 · 墨尔本", "melbourne moerben meb 墨尔本", -37.8136, 144.9631, 18.4, "partlyCloudy"],
  ["auckland", "Auckland", "新西兰 · 奥克兰", "auckland aokelan akl 奥克兰", -36.8509, 174.7645, 18.8, "partlyCloudy"],
  // 欧洲
  ["paris", "Paris", "法国 · 巴黎", "paris bali bl 巴黎", 48.8566, 2.3522, 14.2, "partlyCloudy"],
  ["berlin", "Berlin", "德国 · 柏林", "berlin bolin bl 柏林", 52.5200, 13.4050, 12.6, "cloudy"],
  ["munich", "Munich", "德国 · 慕尼黑", "munich munihei mnh 慕尼黑", 48.1351, 11.5820, 11.4, "partlyCloudy"],
  ["frankfurt", "Frankfurt", "德国 · 法兰克福", "frankfurt falankefu 法兰克福", 50.1109, 8.6821, 13.2, "cloudy"],
  ["zurich", "Zurich", "瑞士 · 苏黎世", "zurich sulishi sls 苏黎世", 47.3769, 8.5417, 9.4, "snow"],
  ["geneva", "Geneva", "瑞士 · 日内瓦", "geneva rineiwa rnw 日内瓦", 46.2044, 6.1432, 10.8, "partlyCloudy"],
  ["amsterdam", "Amsterdam", "荷兰 · 阿姆斯特丹", "amsterdam amusitedan 阿姆斯特丹", 52.3676, 4.9041, 12.2, "rain"],
  ["madrid", "Madrid", "西班牙 · 马德里", "madrid madeli mdl 马德里", 40.4168, -3.7038, 18.6, "clearDay"],
  ["barcelona", "Barcelona", "西班牙 · 巴塞罗那", "barcelona basailuona 巴塞罗那", 41.3874, 2.1686, 19.4, "clearDay"],
  ["rome", "Rome", "意大利 · 罗马", "rome luoma lm 罗马", 41.9028, 12.4964, 18.8, "clearDay"],
  ["milan", "Milan", "意大利 · 米兰", "milan milan ml 米兰", 45.4642, 9.1900, 15.6, "partlyCloudy"],
  ["vienna", "Vienna", "奥地利 · 维也纳", "vienna weiyena wyn 维也纳", 48.2082, 16.3738, 13.4, "partlyCloudy"],
  ["prague", "Prague", "捷克 · 布拉格", "prague bulage blg 布拉格", 50.0755, 14.4378, 12.0, "cloudy"],
  ["stockholm", "Stockholm", "瑞典 · 斯德哥尔摩", "stockholm sidegeermo 斯德哥尔摩", 59.3293, 18.0686, 8.2, "partlyCloudy"],
  ["oslo", "Oslo", "挪威 · 奥斯陆", "oslo aosilu asl 奥斯陆", 59.9139, 10.7522, 7.6, "cloudy"],
  ["copenhagen", "Copenhagen", "丹麦 · 哥本哈根", "copenhagen gebenhagen 哥本哈根", 55.6761, 12.5683, 10.4, "partlyCloudy"],
  ["helsinki", "Helsinki", "芬兰 · 赫尔辛基", "helsinki heerxinji 赫尔辛基", 60.1699, 24.9384, 6.8, "snow"],
  ["dublin", "Dublin", "爱尔兰 · 都柏林", "dublin dubolin dbl 都柏林", 53.3498, -6.2603, 11.6, "rain"],
  ["lisbon", "Lisbon", "葡萄牙 · 里斯本", "lisbon lisiben lsb 里斯本", 38.7223, -9.1393, 19.2, "clearDay"],
  ["athens", "Athens", "希腊 · 雅典", "athens yadian yd 雅典", 37.9838, 23.7275, 21.4, "clearDay"],
  ["moscow", "Moscow", "俄罗斯 · 莫斯科", "moscow mosike msk 莫斯科", 55.7558, 37.6173, 5.2, "cloudy"],
  // 美洲与非洲
  ["newyork", "New York", "美国 · 纽约", "newyork nyc niuyue ny 纽约", 40.7128, -74.0060, 14.8, "partlyCloudy"],
  ["losangeles", "Los Angeles", "美国 · 洛杉矶", "losangeles la luoshanji lsj 洛杉矶", 34.0522, -118.2437, 22.0, "clearDay"],
  ["seattle", "Seattle", "美国 · 西雅图", "seattle xiyatu xyt 西雅图", 47.6062, -122.3321, 11.8, "rain"],
  ["chicago", "Chicago", "美国 · 芝加哥", "chicago zhijiage zjg 芝加哥", 41.8781, -87.6298, 12.4, "cloudy"],
  ["boston", "Boston", "美国 · 波士顿", "boston boshidun bsd 波士顿", 42.3601, -71.0589, 13.0, "partlyCloudy"],
  ["austin", "Austin", "美国 · 奥斯汀", "austin aositing ast 奥斯汀", 30.2672, -97.7431, 24.6, "clearDay"],
  ["miami", "Miami", "美国 · 迈阿密", "miami maiami mam 迈阿密", 25.7617, -80.1918, 27.4, "partlyCloudy"],
  ["washington", "Washington, D.C.", "美国 · 华盛顿", "washington dc huashengdun hsd 华盛顿", 38.9072, -77.0369, 16.2, "partlyCloudy"],
  ["toronto", "Toronto", "加拿大 · 多伦多", "toronto duolunduo dld 多伦多", 43.6532, -79.3832, 11.2, "partlyCloudy"],
  ["vancouver", "Vancouver", "加拿大 · 温哥华", "vancouver wengehua wgh 温哥华", 49.2827, -123.1207, 11.5, "rain"],
  ["montreal", "Montreal", "加拿大 · 蒙特利尔", "montreal mengtelier 蒙特利尔", 45.5017, -73.5673, 9.8, "cloudy"],
  ["mexicocity", "Mexico City", "墨西哥 · 墨西哥城", "mexicocity moxigecheng 墨西哥城", 19.4326, -99.1332, 19.8, "partlyCloudy"],
  ["saopaulo", "São Paulo", "巴西 · 圣保罗", "saopaulo shengbaoluo 圣保罗", -23.5505, -46.6333, 22.8, "partlyCloudy"],
  ["cairo", "Cairo", "埃及 · 开罗", "cairo kailuo kl 开罗", 30.0444, 31.2357, 26.8, "clearDay"],
  ["capetown", "Cape Town", "南非 · 开普敦", "capetown kaipudun kpd 开普敦", -33.9249, 18.4241, 19.6, "clearDay"]
];

const CITY_GAZETTEER = RAW_GAZETTEER_ROWS.map(function (row) {
  const aliasList = String(row[3] || "").toLowerCase().split(/\s+/).filter(Boolean);
  const labelLower = String(row[1]).toLowerCase();
  if (aliasList.indexOf(labelLower) === -1) aliasList.unshift(labelLower);
  if (aliasList.indexOf(row[0]) === -1) aliasList.unshift(row[0]);
  return {
    key: row[0],
    label: row[1],
    subtitle: row[2],
    aliases: aliasList,
    lat: row[4],
    lon: row[5],
    baseTempC: row[6],
    condition: row[7]
  };
});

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
let pendingDeferredActionID = null;
let toolboxState = { tempC: "22.5", windKmh: "11.2", humidity: "58" };

function isReadingFresh(reading) {
  if (!reading || typeof reading.fetchedAtMs !== "number" || !isFinite(reading.fetchedAtMs)) {
    return false;
  }
  return (Date.now() - reading.fetchedAtMs) < LIVE_CACHE_TTL_MS;
}

function loadReadingsCache() {
  if (typeof weave.storageRead !== "function") return;
  try {
    const raw = weave.storageRead(READINGS_CACHE_PATH);
    if (!raw || typeof raw !== "string") return;
    const parsed = JSON.parse(raw);
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return;
    const keys = Object.keys(parsed);
    for (let i = 0; i < keys.length; i++) {
      const key = keys[i];
      const item = parsed[key];
      if (item && typeof item === "object" && typeof item.tempC === "number" && isFinite(item.tempC)) {
        lastReadingsByCity[key] = item;
      }
    }
  } catch (_) {
    // Ignore corrupt or legacy cache files
  }
}

function saveReadingsCache() {
  if (typeof weave.storageWrite !== "function") return;
  try {
    const entries = Object.keys(lastReadingsByCity)
      .map(function (k) { return { key: k, reading: lastReadingsByCity[k] }; })
      .filter(function (entry) { return entry.reading && typeof entry.reading.tempC === "number"; })
      .sort(function (a, b) {
        return (b.reading.fetchedAtMs || 0) - (a.reading.fetchedAtMs || 0);
      })
      .slice(0, MAX_CACHED_READINGS);
    const out = {};
    for (let i = 0; i < entries.length; i++) {
      out[entries[i].key] = entries[i].reading;
    }
    weave.storageWrite(READINGS_CACHE_PATH, JSON.stringify(out));
  } catch (_) {
    // Best-effort local cache persistence
  }
}

// MARK: - City Registry & Persistence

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

// MARK: - Settings Accessors & Unit Formatting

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

function isWingBadgeEnabled() {
  return weave.settingGet("showWingBadge") !== false;
}

function unitSymbol() {
  return currentUnits() === "fahrenheit" ? "°F" : "°C";
}

function convertTemp(celsius) {
  return currentUnits() === "fahrenheit" ? (celsius * 9) / 5 + 32 : celsius;
}

function formatTemp(celsius, decimals) {
  const d = typeof decimals === "number" ? decimals : 1;
  return convertTemp(celsius).toFixed(d) + unitSymbol();
}

function formatCompactTemp(celsius) {
  return Math.round(convertTemp(celsius)) + "°";
}

function formatReadingTemperature(reading) {
  if (!reading) return "--";
  if (reading.customTempText) return reading.customTempText;
  return formatTemp(reading.tempC, 1);
}

function persistedSceneOverride() {
  const setting = String(weave.settingGet("sceneOverride") || "auto");
  if (setting && setting !== "auto" && SCENE_META[setting]) {
    return setting;
  }
  return null;
}

function activeSceneOverride() {
  if (scenePreviewIndex >= 0 && scenePreviewIndex < SCENE_ORDER.length) {
    return SCENE_ORDER[scenePreviewIndex];
  }
  return persistedSceneOverride();
}

// MARK: - WMO Weather Codes & Solar Progress

function weatherCodeToCondition(code, isDay) {
  const day = isDay !== 0;
  if (code === 0) return day ? "clearDay" : "clearNight";
  if (code === 1 || code === 2) return day ? "partlyCloudy" : "clearNight";
  if (code === 3) return "cloudy";
  if (code === 45 || code === 48) return "fog";
  if ((code >= 51 && code <= 67) || (code >= 80 && code <= 82)) return "rain";
  if ((code >= 71 && code <= 77) || code === 85 || code === 86) return "snow";
  if (code >= 95) return "thunderstorm";
  return day ? "partlyCloudy" : "clearNight";
}

function describeWeatherCode(code) {
  if (code === 0) return "Clear";
  if (code === 1 || code === 2) return "Partly Cloudy";
  if (code === 3) return "Cloudy";
  if (code === 45 || code === 48) return "Fog";
  if (code >= 51 && code <= 57) return "Drizzle";
  if (code >= 61 && code <= 67) return "Rain";
  if (code >= 71 && code <= 77) return "Snow";
  if (code >= 80 && code <= 82) return "Showers";
  if (code >= 85 && code <= 86) return "Snow Showers";
  if (code >= 95) return "Thunderstorm";
  return "Clear";
}

function formatNowTime() {
  const now = new Date();
  const hh = String(now.getHours()).padStart(2, "0");
  const mm = String(now.getMinutes()).padStart(2, "0");
  return hh + ":" + mm;
}

function parseClockMinutes(isoOrClock) {
  if (typeof isoOrClock !== "string") return null;
  const match = isoOrClock.match(/(\d{2}):(\d{2})/);
  if (!match) return null;
  const h = parseInt(match[1], 10);
  const m = parseInt(match[2], 10);
  if (isNaN(h) || isNaN(m)) return null;
  return h * 60 + m;
}

function extractClockLabel(isoOrClock, fallback) {
  if (typeof isoOrClock !== "string") return fallback;
  const match = isoOrClock.match(/(\d{2}:\d{2})/);
  return match ? match[1] : fallback;
}

function computeSolarProgress(currentIso, sunriseIso, sunsetIso, fallback) {
  const curMin = parseClockMinutes(currentIso);
  const riseMin = parseClockMinutes(sunriseIso);
  const setMin = parseClockMinutes(sunsetIso);
  if (curMin === null || riseMin === null || setMin === null || setMin <= riseMin) {
    return fallback;
  }
  if (curMin <= riseMin) return 0.04;
  if (curMin >= setMin) return 0.96;
  return Math.max(0.05, Math.min(0.95, (curMin - riseMin) / (setMin - riseMin)));
}

// MARK: - Forecast Formatting (Dynamic °C / °F)

function buildSynthesizedForecast(city, anchorTempC, anchorCondition) {
  const meta = SCENE_META[anchorCondition] || SCENE_META.clearDay;
  const hourOffsets = [
    { label: "Now", delta: 0, cond: anchorCondition, precip: meta.precip },
    { label: "+1h", delta: 0.6, cond: anchorCondition, precip: meta.precip },
    { label: "+2h", delta: 1.2, cond: anchorCondition === "clearDay" ? "partlyCloudy" : anchorCondition, precip: Math.max(0, meta.precip - 5) },
    { label: "+3h", delta: 0.8, cond: anchorCondition, precip: meta.precip },
    { label: "+4h", delta: -0.6, cond: anchorCondition === "clearDay" ? "clearNight" : anchorCondition, precip: Math.max(0, meta.precip - 10) },
    { label: "+5h", delta: -1.8, cond: "clearNight", precip: 0 }
  ];

  const hourly = hourOffsets.map(function (h, idx) {
    return {
      id: city.key + ".h." + idx,
      timeLabel: h.label,
      temperatureLabel: formatCompactTemp(anchorTempC + h.delta),
      condition: h.cond,
      precipChance: h.precip >= 20 ? h.precip : null
    };
  });

  const dayNames = ["Today", "Tue", "Wed", "Thu", "Fri"];
  const dayDeltas = [
    { lo: -4.5, hi: 3.5, cond: anchorCondition },
    { lo: -3.5, hi: 4.0, cond: "partlyCloudy" },
    { lo: -5.0, hi: 2.0, cond: "rain" },
    { lo: -4.0, hi: 3.0, cond: "cloudy" },
    { lo: -3.0, hi: 5.0, cond: "clearDay" }
  ];

  let minWeek = Infinity;
  let maxWeek = -Infinity;
  for (let i = 0; i < dayDeltas.length; i++) {
    minWeek = Math.min(minWeek, anchorTempC + dayDeltas[i].lo);
    maxWeek = Math.max(maxWeek, anchorTempC + dayDeltas[i].hi);
  }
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

function formatCachedLiveForecast(reading, city) {
  const fallback = buildSynthesizedForecast(city, reading.tempC, reading.condition);

  let hourly = fallback.hourly;
  if (Array.isArray(reading.hourlyPoints) && reading.hourlyPoints.length >= 4) {
    hourly = reading.hourlyPoints.map(function (pt) {
      return {
        id: pt.id,
        timeLabel: pt.timeLabel,
        temperatureLabel: formatCompactTemp(pt.tempC),
        condition: pt.condition,
        precipChance: pt.precipChance
      };
    });
  }

  let daily = fallback.daily;
  if (Array.isArray(reading.dailyPoints) && reading.dailyPoints.length >= 3) {
    const validDaily = reading.dailyPoints.filter(function (pt) {
      return pt && typeof pt.minC === "number" && isFinite(pt.minC) && typeof pt.maxC === "number" && isFinite(pt.maxC);
    });
    if (validDaily.length >= 3) {
      let minW = Infinity;
      let maxW = -Infinity;
      for (let i = 0; i < validDaily.length; i++) {
        minW = Math.min(minW, validDaily[i].minC);
        maxW = Math.max(maxW, validDaily[i].maxC);
      }
      const span = Math.max(4, maxW - minW);
      daily = validDaily.map(function (pt) {
        return {
          id: pt.id,
          dayLabel: pt.dayLabel,
          condition: pt.condition,
          lowLabel: formatCompactTemp(pt.minC),
          highLabel: formatCompactTemp(pt.maxC),
          lowFraction: Math.max(0, Math.min(0.88, (pt.minC - minW) / span)),
          highFraction: Math.max(0.12, Math.min(1.0, (pt.maxC - minW) / span)),
          precipChance: pt.precipChance
        };
      });
    }
  }

  return { hourly: hourly, daily: daily };
}

// MARK: - Live Weather Parsing & Fetch (`ADR-026`)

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
    const hasNumericTemp = parsed && typeof parsed.temperature === "number";
    const tempC = hasNumericTemp ? parsed.temperature : city.baseTempC;
    const cond =
      parsed && typeof parsed.condition === "string" && SCENE_META[parsed.condition]
        ? parsed.condition
        : city.condition;
    const httpStatus = res.status != null ? res.status : (res.statusCode != null ? res.statusCode : 200);
    return {
      cityKey: city.key,
      source: res.finalHost || "custom",
      title: city.label,
      tempC: tempC,
      customTempText: hasNumericTemp ? null : "HTTP " + String(httpStatus),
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
      hourlyPoints: null,
      dailyPoints: null,
      detailText: customSummary,
      updatedTime: updatedTime,
      fetchedAtMs: Date.now(),
      isCustom: true
    };
  }

  const current = (parsed && parsed.current) || {};
  const tempC = typeof current.temperature_2m === "number" ? current.temperature_2m : city.baseTempC;
  const wind = typeof current.wind_speed_10m === "number" ? current.wind_speed_10m : city.windKmh;
  const humidity = typeof current.relative_humidity_2m === "number" ? Math.round(current.relative_humidity_2m) : city.humidity;
  const feelsC = typeof current.apparent_temperature === "number" ? current.apparent_temperature : tempC;
  const code = typeof current.weather_code === "number" ? current.weather_code : 0;
  const condEnum = weatherCodeToCondition(code, current.is_day);
  const condText = typeof current.weather_code === "number" ? describeWeatherCode(code) : "Clear";

  let hourlyPoints = null;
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
        tempC: t,
        condition: weatherCodeToCondition(typeof hCodes[i] === "number" ? hCodes[i] : code, 1),
        precipChance: typeof hProbs[i] === "number" && hProbs[i] >= 15 ? Math.round(hProbs[i]) : null
      });
    }
    if (picked.length >= 4) hourlyPoints = picked;
  }

  let dailyPoints = null;
  let highC = city.highC;
  let lowC = city.lowC;
  let sunrise = city.sunrise;
  let sunset = city.sunset;
  let uvIndex = city.uvIndex;
  let solarProgress = city.solarProgress;

  if (parsed && parsed.daily && Array.isArray(parsed.daily.time) && Array.isArray(parsed.daily.temperature_2m_max)) {
    const dTimes = parsed.daily.time;
    const dMax = parsed.daily.temperature_2m_max;
    const dMin = parsed.daily.temperature_2m_min || [];
    const dCodes = parsed.daily.weather_code || [];
    const dSunrise = parsed.daily.sunrise || [];
    const dSunset = parsed.daily.sunset || [];
    const dUV = parsed.daily.uv_index_max || [];

    if (dSunrise.length > 0) sunrise = extractClockLabel(dSunrise[0], city.sunrise);
    if (dSunset.length > 0) sunset = extractClockLabel(dSunset[0], city.sunset);
    if (dUV.length > 0 && typeof dUV[0] === "number" && isFinite(dUV[0])) {
      uvIndex = Math.max(0, Math.round(dUV[0]));
    }
    if (dSunrise.length > 0 && dSunset.length > 0) {
      solarProgress = computeSolarProgress(current.time || formatNowTime(), dSunrise[0], dSunset[0], city.solarProgress);
    }

    const count = Math.min(5, dTimes.length, dMax.length, dMin.length);
    if (count >= 3) {
      if (typeof dMax[0] === "number" && isFinite(dMax[0])) highC = dMax[0];
      if (typeof dMin[0] === "number" && isFinite(dMin[0])) lowC = dMin[0];
      const parsedDaily = [];
      for (let i = 0; i < count; i++) {
        if (typeof dMin[i] !== "number" || !isFinite(dMin[i]) || typeof dMax[i] !== "number" || !isFinite(dMax[i])) {
          continue;
        }
        parsedDaily.push({
          id: city.key + ".live.d." + i,
          dayLabel: i === 0 ? "Today" : String(dTimes[i]).slice(5),
          condition: weatherCodeToCondition(typeof dCodes[i] === "number" ? dCodes[i] : code, 1),
          minC: dMin[i],
          maxC: dMax[i],
          precipChance: null
        });
      }
      if (parsedDaily.length >= 3) {
        dailyPoints = parsedDaily;
      }
    }
  }

  return {
    cityKey: city.key,
    source: res.finalHost || "open-meteo",
    title: city.label,
    tempC: tempC,
    customTempText: null,
    condition: condEnum,
    conditionText: condText,
    highC: highC,
    lowC: lowC,
    feelsC: feelsC,
    windKmh: wind,
    humidity: humidity,
    uvIndex: uvIndex,
    aqi: city.aqi,
    sunrise: sunrise,
    sunset: sunset,
    solarProgress: solarProgress,
    hourlyPoints: hourlyPoints,
    dailyPoints: dailyPoints,
    detailText: "Wind " + wind.toFixed(1) + " km/h",
    updatedTime: updatedTime,
    fetchedAtMs: Date.now(),
    isCustom: false
  };
}

function syncIslandWing(reading, city) {
  if (!isWingBadgeEnabled()) {
    weave.withdrawWings();
    return;
  }
  const active = city || currentCity();
  const tempText = reading ? formatReadingTemperature(reading) : formatTemp(active.baseTempC, 1);
  weave.submitWing(
    WING_ID,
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
    temperature: formatReadingTemperature(reading),
    condition: reading.conditionText,
    updatedTime: reading.updatedTime,
    revision: revision
  });
  weave.storageWrite(path, payload);
  lastCachedAuditPath = path;
}

function fetchWeatherNow(explicitCity) {
  const city = explicitCity || currentCity();
  const customEndpoint = String(weave.settingGet("customEndpoint") || "").trim();

  let url;
  const headers = { Accept: "application/json" };

  if (customEndpoint.length > 0) {
    url = customEndpoint;
    if (weave.hasSecret("api_key")) {
      headers["Authorization"] = "Bearer {{secret:api_key}}";
    }
  } else {
    // Always request canonical Celsius with local timezone so cached readings reformat cleanly on °C ↔ °F toggle.
    url =
      "https://api.open-meteo.com/v1/forecast?latitude=" +
      city.lat +
      "&longitude=" +
      city.lon +
      "&current=temperature_2m,relative_humidity_2m,apparent_temperature,is_day,weather_code,wind_speed_10m" +
      "&hourly=temperature_2m,weather_code,precipitation_probability&forecast_hours=6" +
      "&daily=weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,uv_index_max&forecast_days=5" +
      "&temperature_unit=celsius&timezone=auto";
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
    weave.log("warning", "wanxiang weather fetch blocked/failed: " + lastErrorCode);
    return { ok: false, code: lastErrorCode, error: lastErrorMessage };
  }

  lastErrorCode = null;
  lastErrorMessage = null;
  const reading = buildLiveReadingFromResponse(city, res, customEndpoint);
  lastReadingsByCity[city.key] = reading;
  saveReadingsCache();
  persistReadingAudit(reading);
  syncIslandWing(reading, city);
  return { ok: true, reading: reading };
}

// MARK: - Custom Cities & Location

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
  const isAsciiQuery = /^[a-z0-9\s\-'.]+$/.test(q);
  for (let i = 0; i < CITY_GAZETTEER.length; i++) {
    const entry = CITY_GAZETTEER[i];
    for (let j = 0; j < entry.aliases.length; j++) {
      const alias = entry.aliases[j];
      if (!alias) continue;
      const isAsciiAlias = /^[a-z0-9\s\-'.]+$/.test(alias);
      if (isAsciiQuery && isAsciiAlias) {
        if (q.length >= 3 && alias.indexOf(q) === 0) {
          return { gazetteer: entry };
        }
        if (alias.length >= 4) {
          const escaped = alias.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
          if (new RegExp("(^|\\b)" + escaped + "(\\b|$)").test(q)) {
            return { gazetteer: entry };
          }
        }
      } else if (!isAsciiQuery && !isAsciiAlias) {
        if (q.length >= 2 && alias.indexOf(q) !== -1) {
          return { gazetteer: entry };
        }
        if (alias.length >= 2 && q.indexOf(alias) !== -1) {
          return { gazetteer: entry };
        }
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

function upsertCustomCity(candidate, options) {
  const opts = typeof options === "boolean" ? { autoFetch: options } : (options || {});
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
  selectCity(entry.key, {
    autoFetch: opts.autoFetch !== false,
    deferFetch: Boolean(opts.deferFetch)
  });
  return entry;
}

function addCustomCityFromInput(rawInput, options) {
  const opts = options || {};
  const deferFetch = Boolean(opts.deferFetch);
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
    }, { autoFetch: true, deferFetch: deferFetch });
    return { ok: true, city: added };
  }

  // 2. Preset or offline bilingual gazetteer match
  const localMatch = matchGazetteer(trimmed);
  if (localMatch && localMatch.preset) {
    selectCity(localMatch.preset.key, { autoFetch: true, deferFetch: deferFetch });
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
    }, { autoFetch: true, deferFetch: deferFetch });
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
          }, { autoFetch: true, deferFetch: deferFetch });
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
      : "City not in offline list — enable network or enter lat,lon"
  };
}

function removeCurrentCustomCity(options) {
  const opts = options || {};
  const city = currentCity();
  if (!city || !city.isCustom) return false;
  const list = loadCustomCities().filter(function (item) {
    return item.key !== city.key;
  });
  saveCustomCities(list);
  delete lastReadingsByCity[city.key];
  saveReadingsCache();
  selectCity("shanghai", { autoFetch: true, deferFetch: Boolean(opts.deferFetch) });
  return true;
}

function locateCurrentCity(options) {
  const opts = options || {};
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
  }, { autoFetch: true, deferFetch: Boolean(opts.deferFetch) });

  return { ok: true, city: located };
}

function buildCitySuggestions(allCities) {
  const addedKeys = {};
  for (let i = 0; i < allCities.length; i++) {
    addedKeys[allCities[i].key] = true;
  }
  const suggestions = [];
  for (let i = 0; i < PRESET_CITY_KEYS.length; i++) {
    const key = PRESET_CITY_KEYS[i];
    const preset = PRESET_CITIES[key];
    const meta = PRESET_SUGGESTION_META[key];
    suggestions.push({
      id: key,
      name: meta ? meta.name : preset.label,
      subtitle: meta ? meta.subtitle : null,
      query: key,
      aliases: meta ? meta.aliases : preset.aliases,
      isAdded: Boolean(addedKeys[key])
    });
  }
  for (let i = 0; i < CITY_GAZETTEER.length; i++) {
    const entry = CITY_GAZETTEER[i];
    suggestions.push({
      id: entry.key,
      name: entry.label,
      subtitle: entry.subtitle || null,
      query: entry.key,
      aliases: entry.aliases,
      isAdded: Boolean(addedKeys[entry.key])
    });
  }
  return suggestions;
}

// MARK: - Declarative UI Builders (Swift `Codable` Exact Schema)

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
    : (live ? formatReadingTemperature(live) : formatTemp(tempC, 1));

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
    ? formatCachedLiveForecast(live, city)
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
    solarProgress: overrideCond ? sceneMeta.solar : (live ? live.solarProgress : city.solarProgress),
    sunriseLabel: live ? live.sunrise : city.sunrise,
    sunsetLabel: live ? live.sunset : city.sunset,
    hourly: forecast.hourly,
    daily: forecast.daily,
    metrics: metrics,
    cities: cities,
    refreshActionID: "weather.refresh",
    nextCityActionID: "weather.nextCity",
    cycleSceneActionID: "weather.cycleScene",
    toggleUnitActionID: "weather.toggleUnit",
    locateActionID: "weather.locate",
    addCityActionID: layout === "compartment" ? "weather.addCustomCity" : null,
    addCityFieldID: layout === "compartment" ? "cityQuery" : null,
    addCityPlaceholder: layout === "compartment" ? "weather.city.inputPlaceholder" : null,
    removeCityActionID: layout === "compartment" && city.isCustom ? "weather.removeCurrentCity" : null,
    citySuggestions: layout === "compartment" ? buildCitySuggestions(allCities) : [],
    showsCardFrame: Boolean(opts.showsCardFrame || layout === "compartment")
  };
}

function buildHubSnapshot() {
  const city = currentCity();
  const live = lastReadingsByCity[city.key];
  const deckModel = buildWeatherDeckModel("compartment", { showsCardFrame: true });
  const deferred = pendingDeferredActionID;
  pendingDeferredActionID = null;

  return {
    title: "weather.title",
    subtitle: live ? formatReadingTemperature(live) : city.label,
    iconName: "sunHorizon",
    revision: revision,
    deferredActionID: deferred,
    nodes: [
      {
        weatherDeck: {
          id: "weather.hub.observatory",
          model: deckModel
        }
      }
    ]
  };
}

function buildIslandWidgetSnapshot(size, isCompartment, mode) {
  const isPreview = mode === "preview";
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
  const deferred = isPreview ? null : pendingDeferredActionID;
  if (!isPreview) {
    pendingDeferredActionID = null;
  }

  return {
    title: "weather.title",
    subtitle: model.temperatureLabel + " · " + city.label,
    iconName: "sunHorizon",
    revision: revision,
    deferredActionID: deferred,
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
  const t = !isNaN(tC) ? tC : 22.5;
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

// MARK: - Interactive Actions (Zero Toasts, Instant Switch + Async Deferred Fetch)

function selectCity(key, options) {
  const opts = options || {};
  const found = findCityByKey(key);
  if (!found) return false;
  if (!opts.fromSettingChange) {
    weave.settingSet("city", found.key);
  }
  scenePreviewIndex = -1;
  lastErrorCode = null;
  lastErrorMessage = null;
  revision += 1;
  if (opts.autoFetch !== false && weave.isNetworkEnabled()) {
    if (opts.deferFetch) {
      pendingDeferredActionID = isReadingFresh(lastReadingsByCity[found.key])
        ? null
        : "weather.fetchCurrentAsync";
    } else {
      pendingDeferredActionID = null;
      fetchWeatherNow(found);
    }
  } else {
    pendingDeferredActionID = null;
  }
  syncIslandWing(lastReadingsByCity[found.key], found);
  return true;
}

function cycleNextCity(options) {
  const opts = options || {};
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
  selectCity(nextCity.key, { autoFetch: true, deferFetch: Boolean(opts.deferFetch) });
  return nextCity;
}

function cycleSkyScene() {
  const current = activeSceneOverride();
  const baseIdx = current ? SCENE_ORDER.indexOf(current) : -1;
  const nextIdx = baseIdx + 1;
  if (nextIdx >= SCENE_ORDER.length) {
    // Wrap cleanly back to Auto live scene
    scenePreviewIndex = -1;
    if (persistedSceneOverride() !== null) {
      weave.settingSet("sceneOverride", "auto");
    }
    revision += 1;
    return "auto";
  }
  const nextScene = SCENE_ORDER[nextIdx];
  scenePreviewIndex = nextIdx;
  if (persistedSceneOverride() !== null) {
    weave.settingSet("sceneOverride", nextScene);
  }
  revision += 1;
  return nextScene;
}

function toggleUnits() {
  const next = currentUnits() === "fahrenheit" ? "celsius" : "fahrenheit";
  weave.settingSet("units", next);
  revision += 1;
  const city = currentCity();
  syncIslandWing(lastReadingsByCity[city.key], city);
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

function dispatchSharedAction(actionID, fieldValues, options) {
  const opts = options || {};
  const deferFetch = Boolean(opts.deferFetch);

  if (actionID === "weather.fetchCurrentAsync") {
    pendingDeferredActionID = null;
    if (weave.isNetworkEnabled() && !isReadingFresh(lastReadingsByCity[currentCity().key])) {
      fetchWeatherNow();
    }
    return true;
  }
  if (actionID === "weather.refresh") {
    pendingDeferredActionID = null;
    fetchWeatherNow();
    return true;
  }
  if (actionID === "weather.locate") {
    locateCurrentCity({ deferFetch: deferFetch });
    return true;
  }
  if (actionID === "weather.addCustomCity") {
    const query = fieldValues && fieldValues.cityQuery !== undefined ? String(fieldValues.cityQuery) : "";
    addCustomCityFromInput(query, { deferFetch: deferFetch });
    return true;
  }
  if (actionID === "weather.removeCurrentCity") {
    removeCurrentCustomCity({ deferFetch: deferFetch });
    return true;
  }
  if (actionID === "weather.cycleScene") {
    cycleSkyScene();
    return true;
  }
  if (actionID === "weather.nextCity") {
    cycleNextCity({ deferFetch: deferFetch });
    return true;
  }
  if (actionID === "weather.toggleUnit") {
    toggleUnits();
    return true;
  }
  if (actionID && actionID.indexOf("weather.selectCity.") === 0) {
    const cityKey = actionID.slice("weather.selectCity.".length);
    return selectCity(cityKey, { autoFetch: true, deferFetch: deferFetch });
  }
  return false;
}

// MARK: - Plugin Entry Export

const plugin = {
  activate: function () {
    // ADR-026: strictly zero outbound network calls during activation.
    // Restores only local cached live readings so Hub and Island open with fresh readings immediately.
    loadReadingsCache();
    weave.log("info", "wanxiang weather (v2.0.0) activated offline");
  },

  deactivate: function () {
    weave.withdrawWings();
  },

  onSettingChanged: function (key, value) {
    revision += 1;
    if (key === "city") {
      selectCity(String(value || "shanghai"), { fromSettingChange: true, autoFetch: true, deferFetch: false });
      return;
    }
    if (key === "units") {
      const city = currentCity();
      syncIslandWing(lastReadingsByCity[city.key], city);
      return;
    }
    if (key === "sceneOverride") {
      scenePreviewIndex = -1;
      return;
    }
    if (key === "showWingBadge") {
      if (value === false) {
        weave.withdrawWings();
      } else {
        const city = currentCity();
        syncIslandWing(lastReadingsByCity[city.key], city);
      }
      return;
    }
    if (key === "customEndpoint") {
      lastReadingsByCity = {};
      saveReadingsCache();
      lastErrorCode = null;
      lastErrorMessage = null;
      return;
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
    dispatchSharedAction(actionID, fieldValues || {}, { deferFetch: true });
    return buildHubSnapshot();
  },

  // 4-Size Island Bento + Dedicated Compartment + Menu Bar Popover
  renderIslandWidget: function (widgetID, size, isCompartment, fieldValues, renderContext) {
    const mode = (renderContext && renderContext.mode) || "live";
    return buildIslandWidgetSnapshot(size, Boolean(isCompartment), mode);
  },

  handleIslandWidgetAction: function (actionID, widgetID, size, isCompartment, fieldValues) {
    dispatchSharedAction(actionID, fieldValues || {}, { deferFetch: true });
    return buildIslandWidgetSnapshot(size, Boolean(isCompartment), "live");
  },

  // Dormant Island Live Wing (honors `showWingBadge` toggle)
  islandLiveWingSnapshot: function (widgetID) {
    if (!isWingBadgeEnabled()) {
      return null;
    }
    const city = currentCity();
    const live = lastReadingsByCity[city.key];
    return {
      widgetID: widgetID,
      iconName: "sunHorizon",
      leftLabel: city.label,
      rightLabel: live ? formatReadingTemperature(live) : formatTemp(city.baseTempC, 1),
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
        ? outcome.reading.title + ": " + formatReadingTemperature(outcome.reading) + " (" + outcome.reading.conditionText + ")"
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
      const temp = live ? formatReadingTemperature(live) : formatTemp(city.baseTempC, 1);
      const cond = live ? live.conditionText : (SCENE_META[city.condition] ? SCENE_META[city.condition].label : "Clear");
      const wind = (live ? live.windKmh : city.windKmh).toFixed(1) + " km/h";
      const note = inputs && inputs[0] && inputs[0].text ? "\n\n" + inputs[0].text : "";
      const card =
        "### Wanxiang · " + city.label + "\n" +
        "- Temperature: " + temp + " (" + cond + ")\n" +
        "- Wind: " + wind + " · Humidity: " + (live ? live.humidity : city.humidity) + "%" +
        note;
      return [
        {
          kind: "text",
          text: card,
          stem: "wanxiang-weather-card",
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
      selectCity(matched.key, { autoFetch: true });
    }
  },

  // Golden Weft / Desk Inline Asset Transform
  applyAssetTransform: function (transformID, text) {
    if (transformID !== "weather.transform.appendForecast") return text;
    const city = currentCity();
    const live = lastReadingsByCity[city.key];
    const temp = live ? formatReadingTemperature(live) : formatTemp(city.baseTempC, 1);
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
      selectCity(matched.key, { autoFetch: true });
      return "Wanxiang switched to " + matched.label;
    }
    return "Wanxiang inspected " + String((fileNames || []).length) + " item(s)";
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
      const city = currentCity();
      const live = lastReadingsByCity[city.key];
      return {
        controlID: controlID,
        subtitle: live ? formatReadingTemperature(live) : city.label,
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
      dispatchSharedAction(action.actionID, action.fieldValues || {}, { deferFetch: false });
      const updated = buildIslandWidgetSnapshot(widgetSize, false, "live");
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
          subtitle: live ? formatReadingTemperature(live) + " · " + live.conditionText : formatTemp(city.baseTempC, 1),
          iconName: city.isLocated ? "locationPin" : "sunHorizon",
          categoryLabel: "Wanxiang",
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
          subtitle: "Sky Scene",
          iconName: "sparkles",
          categoryLabel: "Wanxiang",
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
      selectCity(key, { autoFetch: true });
    } else if (raw.indexOf("scene:") === 0) {
      const key = raw.slice(6);
      const idx = SCENE_ORDER.indexOf(key);
      if (idx >= 0) {
        scenePreviewIndex = idx;
        revision += 1;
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
          ? outcome.reading.title + ": " + formatReadingTemperature(outcome.reading)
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
      if (selectCity(name.toLowerCase(), { autoFetch: true })) {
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
      showWingBadge: String(isWingBadgeEnabled()),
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

module.exports = plugin;
