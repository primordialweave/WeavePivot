"""Create the release disk image with an offline, fixed Finder icon-view layout."""

from __future__ import annotations

from pathlib import Path
import filecmp
import os
import plistlib
import shutil
import stat
import struct
import subprocess
import tempfile

from . import ROOT
from .bundle_verify import VerificationError

VOLUME_NAME = "WeavePivot"
WINDOW_WIDTH = 660
# Finder sizes WindowBounds to the entire window including chrome. Matching
# 460 pt to the 660x432 pt canvas fits minimal chrome (28 pt titlebar -> 432 pt)
# with zero bottom gap, while keeping the 104 pt icons (y=198) and Finder labels
# (y=262..272) cleanly visible even when global Tab (40), Path (26), and Status
# (30) bars shrink the viewport to 336 pt.
WINDOW_HEIGHT = 460
APP_POSITION = (176, 198)
APPLICATIONS_POSITION = (484, 198)
ICON_SIZE = 104
HIDDEN_LEGAL_NOTICES: tuple[str, ...] = (
    "LICENSE",
    "NOTICE",
    "THIRD_PARTY_NOTICES.md",
)
BACKGROUND_ASSET = ROOT / "design/assets/backgrounds/installer/background-weavepivot-installer.tiff"
BACKGROUND_PATH = Path(".background") / "installer.tiff"
MAC_EPOCH_OFFSET = 2_082_844_800


def _alias_tag(tag: int, data: bytes) -> bytes:
    return struct.pack(">hH", tag, len(data)) + data + b"\0" * (len(data) % 2)


def _alias_unicode_tag(tag: int, text: str) -> bytes:
    encoded = text.encode("utf-16-be")
    return _alias_tag(tag, struct.pack(">H", len(encoded) // 2) + encoded)


def _background_alias(volume: Path) -> bytes:
    """Encode a version 2 alias for a file on this HFS+ volume.

    Both file-system IDs and a volume-relative path are included. The portable
    mount hint avoids embedding the packager's temporary mount directory.
    """
    background = volume / BACKGROUND_PATH
    info = background.stat()
    volume_time = volume.stat().st_birthtime + MAC_EPOCH_OFFSET
    file_time = info.st_birthtime + MAC_EPOCH_OFFSET
    directory_id = background.parent.stat().st_ino
    volume_name = VOLUME_NAME.encode("ascii")
    folder = BACKGROUND_PATH.parent.name.encode("ascii")
    filename = BACKGROUND_PATH.name.encode("ascii")
    fixed = struct.pack(
        ">h28pI2shI64pII4s4shhI2s10s",
        0, volume_name, int(volume_time), b"H+", 0, directory_id,
        filename, info.st_ino, int(file_time), b"\0" * 4, b"\0" * 4,
        -1, -1, 0, b"\0" * 2, b"\0" * 10,
    )
    fields = (
        _alias_tag(0, folder)
        + _alias_tag(16, struct.pack(">Q", int(volume_time * 65_536)))
        + _alias_tag(17, struct.pack(">Q", int(file_time * 65_536)))
        + _alias_tag(1, struct.pack(">I", directory_id))
        + _alias_tag(2, volume_name + b":" + folder + b":\0" + filename)
        + _alias_unicode_tag(14, BACKGROUND_PATH.name)
        + _alias_unicode_tag(15, VOLUME_NAME)
        + _alias_tag(18, ("/" + BACKGROUND_PATH.as_posix()).encode("ascii"))
        + _alias_tag(19, f"/Volumes/{VOLUME_NAME}".encode("ascii"))
        + struct.pack(">hH", -1, 0)
    )
    return struct.pack(">4sHH", b"\0" * 4, 8 + len(fixed) + len(fields), 2) + fixed + fields


def _icon_location(point: tuple[int, int]) -> bytes:
    return struct.pack(">IIII", point[0], point[1], 0xFFFFFFFF, 0xFFFF0000)


def _finder_store(background_alias: bytes) -> bytes:
    """Serialize the fixed layout as one leaf of a Finder buddy/B-tree store."""
    window = {
        "WindowBounds": f"{{{{112, 112}}, {{{WINDOW_WIDTH}, {WINDOW_HEIGHT}}}}}",
        "ContainerShowSidebar": False,
        "PreviewPaneVisibility": False,
        "SidebarWidth": 0,
        "ShowPathbar": False,
        "ShowSidebar": False,
        "ShowStatusBar": False,
        "ShowToolbar": False,
        "ShowTabView": False,
    }
    icon_view = {
        "viewOptionsVersion": 1,
        "backgroundType": 2,
        "backgroundColorRed": 0.345,
        "backgroundColorGreen": 0.490,
        "backgroundColorBlue": 0.443,
        "backgroundImageAlias": background_alias,
        "arrangeBy": "none",
        "gridOffsetX": 0.0,
        "gridOffsetY": 0.0,
        "gridSpacing": 56.0,
        "iconSize": float(ICON_SIZE),
        "labelOnBottom": True,
        "scrollPositionX": 0.0,
        "scrollPositionY": 0.0,
        "showIconPreview": False,
        "showItemInfo": False,
        "textSize": 13.0,
    }
    records = [
        (".", b"bwsp", b"blob", plistlib.dumps(window, fmt=plistlib.FMT_BINARY)),
        (".", b"icvp", b"blob", plistlib.dumps(icon_view, fmt=plistlib.FMT_BINARY)),
        (".", b"icvl", b"type", b"icnv"),
        (".", b"vSrn", b"long", struct.pack(">I", 1)),
        ("WeavePivot.app", b"Iloc", b"blob", _icon_location(APP_POSITION)),
        ("Applications", b"Iloc", b"blob", _icon_location(APPLICATIONS_POSITION)),
        ("LICENSE", b"Iloc", b"blob", _icon_location((176, 362))),
        ("NOTICE", b"Iloc", b"blob", _icon_location((330, 362))),
        ("THIRD_PARTY_NOTICES.md", b"Iloc", b"blob", _icon_location((484, 362))),
    ]
    leaf = bytearray(struct.pack(">II", 0, len(records)))
    for name, code, kind, value in sorted(records, key=lambda row: (row[0].casefold(), row[1])):
        encoded = name.encode("utf-16-be")
        leaf.extend(struct.pack(">I", len(encoded) // 2) + encoded + code + kind)
        if kind == b"blob":
            leaf.extend(struct.pack(">I", len(value)))
        leaf.extend(value)

    # The offsets are relative to byte 4 and carry the block width exponent in
    # their low five bits. The header reserves 32 bytes, and DSDB holds the root
    # leaf's index, depth, record count, node count and page size.
    directory_offset, directory_size = 2048, 2048
    superblock_offset, leaf_offset, leaf_size = 32, 8192, 8192
    page_size = 4096
    if len(leaf) > page_size:
        raise VerificationError("Finder layout exceeds a single store page")
    directory = bytearray(struct.pack(">II", 3, 0))
    directory.extend(struct.pack(">256I", directory_offset | 11, superblock_offset | 5, leaf_offset | 13, *([0] * 253)))
    directory.extend(struct.pack(">IB4sI", 1, 4, b"DSDB", 1))
    for width in range(32):
        if 6 <= width <= 10 or width == 12 or 14 <= width <= 30:
            directory.extend(struct.pack(">II", 1, 1 << width))
        else:
            directory.extend(struct.pack(">I", 0))
    header = struct.pack(">I4sIII4I", 1, b"Bud1", directory_offset, directory_size, directory_offset, 0x100C, 0x87, 0x200B, 0)
    store = bytearray(4 + leaf_offset + leaf_size)
    store[:len(header)] = header
    store[4 + superblock_offset:4 + superblock_offset + 20] = struct.pack(">IIIII", 2, 0, len(records), 1, page_size)
    store[4 + directory_offset:4 + directory_offset + len(directory)] = directory
    store[4 + leaf_offset:4 + leaf_offset + len(leaf)] = leaf
    return bytes(store)


def _hide_staged_legal_notices(volume: Path) -> None:
    """Keep GPL notice files readable at the volume root while hiding them from Finder icon view."""
    for name in HIDDEN_LEGAL_NOTICES:
        notice = volume / name
        if notice.is_file():
            os.chflags(notice, notice.stat().st_flags | stat.UF_HIDDEN)


def verify_finder_layout(volume: Path) -> None:
    """Check the final, read-only volume's artwork, hidden notices, and portable Finder records."""
    background = volume / BACKGROUND_PATH
    layout = volume / ".DS_Store"
    if not background.is_file() or not filecmp.cmp(BACKGROUND_ASSET, background, shallow=False):
        raise VerificationError("Installer background is missing or differs from the release artwork")
    if not layout.is_file() or layout.read_bytes() != _finder_store(_background_alias(volume)):
        raise VerificationError("Installer Finder layout or its volume-relative background alias is invalid")
    for name in HIDDEN_LEGAL_NOTICES:
        notice = volume / name
        if notice.is_file() and not (notice.stat().st_flags & stat.UF_HIDDEN):
            raise VerificationError(f"Installer legal notice is not hidden from Finder icon view: {name}")


def build_finder_dmg_image(dmg_src: Path, output_dmg: Path) -> None:
    """Stage artwork, write layout on a temporary HFS+ image and compress to UDZO."""
    if not BACKGROUND_ASSET.is_file():
        raise VerificationError(f"Missing installer background: {BACKGROUND_ASSET}")
    background = dmg_src / BACKGROUND_PATH
    background.parent.mkdir()
    shutil.copyfile(BACKGROUND_ASSET, background)
    output_dmg.parent.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix="weavepivot-dmg-", dir=output_dmg.parent) as directory:
        working_dir = Path(directory)
        image = working_dir / "writable.dmg"
        volume = working_dir / "mount"
        volume.mkdir()
        subprocess.run(
            ["hdiutil", "create", "-volname", VOLUME_NAME, "-fs", "HFS+",
             "-srcfolder", str(dmg_src), "-format", "UDRW", str(image)],
            check=True,
        )
        subprocess.run(
            ["hdiutil", "attach", "-readwrite", "-nobrowse", "-noautoopen", "-owners", "off",
             "-mountpoint", str(volume), str(image)],
            check=True,
        )
        try:
            if not (volume / BACKGROUND_PATH).is_file() or not volume.is_mount():
                raise VerificationError("Could not locate the staged installer artwork in the disk image")
            _hide_staged_legal_notices(volume)
            (volume / ".DS_Store").write_bytes(_finder_store(_background_alias(volume)))
        finally:
            detach = ["hdiutil", "detach", str(volume)]
            if subprocess.run(detach, check=False).returncode:
                subprocess.run([*detach, "-force"], check=True)
        subprocess.run(
            ["hdiutil", "convert", str(image), "-format", "UDZO", "-ov", "-o", str(output_dmg)],
            check=True,
        )
