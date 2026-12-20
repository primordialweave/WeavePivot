"""Safe local build artifact reclamation (.build caches & poc/*/.build)."""

from __future__ import annotations

from pathlib import Path
import shutil

from . import ROOT
from .bundle_verify import unregister_app_if_present


def _dir_size_bytes(path: Path) -> int:
    if not path.exists():
        return 0
    if path.is_file() or path.is_symlink():
        try:
            return path.lstat().st_size
        except OSError:
            return 0
    total = 0
    for child in path.rglob("*"):
        if child.is_file() and not child.is_symlink():
            try:
                total += child.lstat().st_size
            except OSError:
                pass
    return total


def _format_bytes(num_bytes: int) -> str:
    value = float(num_bytes)
    for unit in ("B", "KB", "MB", "GB"):
        if value < 1024.0 or unit == "GB":
            return f"{value:.1f} {unit}"
        value /= 1024.0
    return f"{num_bytes} B"


def collect_clean_targets(
    *,
    root: Path = ROOT,
    include_poc: bool = True,
    include_derived: bool = True,
    include_all: bool = False,
) -> list[Path]:
    targets: list[Path] = []
    build_dir = root / ".build"
    if include_all:
        if build_dir.exists():
            targets.append(build_dir)
    elif include_derived and build_dir.exists():
        # Preserve local built app bundles and .dSYMs by default so local TCC grants stay intact
        keep = {
            "WeavePivot.app",
            "WeavePivot.app.dSYM",
            "WeavePivot Dev.app",
            "WeavePivot Dev.app.dSYM",
        }
        for child in sorted(build_dir.iterdir()):
            if child.name not in keep:
                targets.append(child)

    if include_poc or include_all:
        poc_dir = root / "poc"
        if poc_dir.is_dir():
            for poc_build in sorted(poc_dir.glob("*/.build")):
                targets.append(poc_build)
            for poc_out in sorted(poc_dir.glob("*/output")):
                targets.append(poc_out)

    return targets


def clean_artifacts(
    *,
    root: Path = ROOT,
    include_poc: bool = True,
    include_derived: bool = True,
    include_all: bool = False,
    dry_run: bool = False,
) -> int:
    targets = collect_clean_targets(
        root=root,
        include_poc=include_poc,
        include_derived=include_derived,
        include_all=include_all,
    )
    if not targets:
        print("No local build artifacts found to clean.", flush=True)
        return 0

    total_bytes = 0
    for target in targets:
        size = _dir_size_bytes(target)
        total_bytes += size
        rel = target.relative_to(root).as_posix()
        verb = "[dry-run] Would remove" if dry_run else "Removing"
        print(f"{verb} {rel} ({_format_bytes(size)})", flush=True)
        if not dry_run:
            unregister_app_if_present(target)
            if target.is_dir() and not target.is_symlink():
                shutil.rmtree(target)
            elif target.exists() or target.is_symlink():
                target.unlink()

    summary_verb = "Reclaimable" if dry_run else "Reclaimed"
    print(f"{summary_verb} total: {_format_bytes(total_bytes)}", flush=True)
    return total_bytes
