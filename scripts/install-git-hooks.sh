#!/usr/bin/env bash
set -euo pipefail

# Install (or remove) WeavePivot's lightweight local Git pre-commit hook.
# Runs sub-second static engineering standards + negative self-tests before each commit.
#
# Usage:
#   bash scripts/install-git-hooks.sh            # Install pre-commit hook
#   bash scripts/install-git-hooks.sh --remove   # Remove managed pre-commit hook

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
HOOKS_DIR="$(git -C "$ROOT_DIR" rev-parse --git-path hooks)"
HOOK_PATH="$HOOKS_DIR/pre-commit"
MARKER="# managed-by: weavepivot-install-git-hooks"

if [[ "${1:-}" == "--remove" || "${1:-}" == "--uninstall" ]]; then
  if [[ -e "$HOOK_PATH" || -L "$HOOK_PATH" ]]; then
    if [[ -f "$HOOK_PATH" && ! -L "$HOOK_PATH" ]] && grep -qF "$MARKER" "$HOOK_PATH"; then
      rm -f "$HOOK_PATH"
      echo "Removed WeavePivot pre-commit hook at $HOOK_PATH"
    else
      echo "No WeavePivot-managed pre-commit hook found at $HOOK_PATH"
    fi
  else
    echo "No WeavePivot-managed pre-commit hook found at $HOOK_PATH"
  fi
  exit 0
fi

if [[ -e "$HOOK_PATH" || -L "$HOOK_PATH" ]]; then
  if [[ ! -f "$HOOK_PATH" || -L "$HOOK_PATH" ]] || ! grep -qF "$MARKER" "$HOOK_PATH"; then
    echo "Error: $HOOK_PATH already exists and is not managed by WeavePivot." >&2
    echo "       Inspect or back it up manually before re-running." >&2
    exit 1
  fi
fi

mkdir -p "$HOOKS_DIR"
cat > "$HOOK_PATH" <<'HOOK'
#!/usr/bin/env bash
# managed-by: weavepivot-install-git-hooks
set -euo pipefail

REPO_ROOT="$(git rev-parse --show-toplevel)"
python3 "$REPO_ROOT/scripts/check-engineering-standards.py"
python3 "$REPO_ROOT/scripts/check-engineering-standards.py" --self-test
HOOK

chmod +x "$HOOK_PATH"
echo "Installed WeavePivot pre-commit hook at $HOOK_PATH"
