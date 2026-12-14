# WeavePivot Reference Plugins (`examples/`)

This directory ships installable, zero-dependency `.weaveplugin` reference bundles demonstrating WeavePivot's plugin contracts and `ADR-026` opt-in networking + Keychain secret injection.

## Included Examples

### `weave-weather.weaveplugin` — 晴岚 · Qinglan Weather (`v2.0.0`, Full-Stack Reference Plugin)
- **Tier**: `jscScript` (executes inside the out-of-process `WeaveJSCWorker`)
- **Declared Capabilities**: `networkOutbound` (optional `localProcessStatus`)
- **Declared Domain Allowlist**: `api.open-meteo.com` (plus optional `allowLocalhost` and `allowUserCustomEndpoints`)
- **Demonstrates (Complete WeavePivot Plugin Surface)**:
  - **Adaptive Animated Weather Deck (`weatherDeck`)**: Purpose-built layouts for all 4 Island Bento footprints (`small1x1`, `wide2x1`, `tall1x2`, `canvas2x2`) plus the full Observatory `compartment` view with 8 GPU-composited animated sky conditions, Mercury-style proportional thermal range bars, and a sunrise-to-sunset Solar Arc
  - **Standalone Menu Bar Icon & Popover**: Vector `icon-template.pdf` + `supportsMenuBarPin: true` + `menuBarItems` — left-click opens the live Obsidian Gold weather observatory popover, right-click opens the Jade command menu
  - **Island Dormant Live Wing & Active Wing**: `islandLiveWingSnapshot` + `weave.submitWing` / `weave.withdrawWings`
  - **Hub Observatory Studio**: Combines native `weatherDeck` with standard declarative cards, badges, key-value rows, and action buttons
  - **Offline Toolbox Micro-Tool**: `weather.comfortCalc` (local apparent temperature + °C/°F/K conversion with zero network calls)
  - **Weave Flow, Desk, Golden Weft & Island Drop**: 2 Flow steps (`weather.fetchSummary`, `weather.formatWeatherCard`), Desk city extractor (`weather.desk.extractCity`), Golden Weft weather stamp transform (`weather.transform.appendForecast`), and `handleIslandDrop`
  - **Quick Commands, Global Shortcut, Federated Search (`⌘K`), Deep Links & Diagnostics**: `searchWorkspace`, `handleDeepLink` (`refresh`, `city`, `scene` with `mistSafeDeepLinkActions`), `weave.storageWrite` audit, and `diagnosticMetrics`
  - **Strict `ADR-026` Zero-Trust Networking & Keychain Injection**: Default-OFF offline startup (zero outbound calls in `activate()` or `render*()`), manual per-domain opt-in in **Settings → Plugins → Qinglan Weather**, and host-side `Authorization: Bearer {{secret:api_key}}` injection (raw secrets never enter JS)

## Developer CLI (`scripts/weave-plugin.py`)

```bash
# Validate a plugin bundle offline
python3 scripts/weave-plugin.py validate examples/weave-weather.weaveplugin

# Scaffold a new plugin bundle
python3 scripts/weave-plugin.py init com.example.myplugin --network --island-widget

# Pack a clean symlink-free zip archive
python3 scripts/weave-plugin.py pack examples/weave-weather.weaveplugin -o /tmp/weave-weather.weaveplugin.zip
```
