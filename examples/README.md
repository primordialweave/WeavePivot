# WeavePivot Reference Plugins (`examples/`)

This directory ships installable, zero-dependency `.weaveplugin` reference bundles demonstrating WeavePivot's plugin contracts and `ADR-026` opt-in networking + Keychain secret injection.

## Included Examples

### `weave-weather.weaveplugin` — Weave Weather & Endpoint Probe (`ADR-026`)
- **Tier**: `jscScript` (executes inside the out-of-process `WeaveJSCWorker`)
- **Declared Capabilities**: `networkOutbound`
- **Declared Domain Allowlist**: `api.open-meteo.com` (plus optional `allowLocalhost` and `allowUserCustomEndpoints`)
- **Demonstrates**:
  - Default-OFF offline startup (zero background calls in `activate()`)
  - Manual per-plugin network authorization & per-domain toggle in **Settings → Plugins → Weave Weather**
  - Keychain-backed `.secret` credential (`api_key`) injected on the host side via `Authorization: Bearer {{secret:api_key}}`
  - Weave Island 3.0 widget (`wide2x1` / `small1x1`), Hub tab, Quick Command, Flow Step, and redacted audit log

## Developer CLI (`scripts/weave-plugin.py`)

```bash
# Validate a plugin bundle offline
python3 scripts/weave-plugin.py validate examples/weave-weather.weaveplugin

# Scaffold a new plugin bundle
python3 scripts/weave-plugin.py init com.example.myplugin --network --island-widget

# Pack a clean symlink-free zip archive
python3 scripts/weave-plugin.py pack examples/weave-weather.weaveplugin -o /tmp/weave-weather.weaveplugin.zip
```
