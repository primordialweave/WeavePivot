"""Managed Git pre-commit hook installer (delegates directly to Python CLI)."""

from __future__ import annotations

from pathlib import Path
import os
import stat
import subprocess

from . import ROOT
from .bundle_verify import VerificationError

HOOK_MARKER = "# managed-by: weavepivot-wp-hooks"
LEGACY_MARKER = "# managed-by: weavepivot-install-git-hooks"

HOOK_CONTENT = f"""#!/usr/bin/env bash
{HOOK_MARKER}
set -euo pipefail

REPO_ROOT="$(git rev-parse --show-toplevel)"
python3 "$REPO_ROOT/scripts/wp.py" check --self-test
"""


def _git_hooks_dir(root: Path = ROOT) -> Path:
    rel = subprocess.check_output(
        ["git", "-C", str(root), "rev-parse", "--git-path", "hooks"],
        text=True,
    ).strip()
    path = Path(rel)
    return path if path.is_absolute() else (root / path)


def _is_managed(hook_path: Path) -> bool:
    if not hook_path.is_file() or hook_path.is_symlink():
        return False
    text = hook_path.read_text(encoding="utf-8", errors="replace")
    return HOOK_MARKER in text or LEGACY_MARKER in text


def install_hooks(root: Path = ROOT) -> Path:
    hooks_dir = _git_hooks_dir(root)
    hook_path = hooks_dir / "pre-commit"
    if hook_path.exists() or hook_path.is_symlink():
        if not _is_managed(hook_path):
            raise VerificationError(
                f"{hook_path} already exists and is not managed by WeavePivot. Back it up manually first."
            )
    hooks_dir.mkdir(parents=True, exist_ok=True)
    hook_path.write_text(HOOK_CONTENT, encoding="utf-8")
    current_mode = hook_path.stat().st_mode
    hook_path.chmod(current_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
    print(f"Installed WeavePivot pre-commit hook at {hook_path}", flush=True)
    return hook_path


def remove_hooks(root: Path = ROOT) -> bool:
    hooks_dir = _git_hooks_dir(root)
    hook_path = hooks_dir / "pre-commit"
    if _is_managed(hook_path):
        os.unlink(hook_path)
        print(f"Removed WeavePivot pre-commit hook at {hook_path}", flush=True)
        return True
    print(f"No WeavePivot-managed pre-commit hook found at {hook_path}", flush=True)
    return False
