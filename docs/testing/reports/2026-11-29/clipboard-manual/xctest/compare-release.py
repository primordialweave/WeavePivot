"""Compare the two Release app bundles from this run. Only reads its two arguments."""
import hashlib
import json
import struct
import subprocess
import sys
from pathlib import Path


def digest(data):
    return hashlib.sha256(data).hexdigest()


def file_map(app):
    return {str(f.relative_to(app)): digest(f.read_bytes()) for f in app.rglob("*") if f.is_file()}


def file_sections(binary):
    # FAT_MAGIC, fat_arch, mach_header_64, LC_SEGMENT_64, section_64 from <mach-o/...>.
    data = binary.read_bytes()
    magic, count = struct.unpack_from(">II", data)
    assert magic == 0xCAFEBABE
    result = {}
    for i in range(count):
        cpu, _, start, length, _ = struct.unpack_from(">5I", data, 8 + 20*i)
        arch = {0x01000007: "x86_64", 0x0100000C: "arm64"}[cpu]
        image = data[start:start+length]
        assert struct.unpack_from("<I", image)[0] == 0xFEEDFACF
        ncmds = struct.unpack_from("<I", image, 16)[0]
        index = 32
        sections = {}
        for _ in range(ncmds):
            cmd, size = struct.unpack_from("<II", image, index)
            if cmd == 0x19:
                nsects = struct.unpack_from("<I", image, index+64)[0]
                for j in range(nsects):
                    entry = index+72+80*j
                    section, segment, _, nbytes, offset = struct.unpack_from("<16s16sQQI", image, entry)
                    flags = struct.unpack_from("<I", image, entry+64)[0]
                    if flags & 0xFF in (1, 0xC, 0x12):  # No file payload for zero-fill sections.
                        continue
                    assert offset+nbytes <= len(image)
                    name = ",".join(s.rstrip(b"\0").decode() for s in (segment, section))
                    sections[name] = {"bytes": nbytes, "sha256": digest(image[offset:offset+nbytes])}
            index += size
        result[arch] = sections
    return result


def renditions(app):
    catalogue = app/"Contents/Resources/Assets.car"
    entries = json.loads(subprocess.check_output(["assetutil", "--info", str(catalogue)]))
    return entries[0], entries[1:]


original, fresh = map(Path, sys.argv[1:])
binary = "Contents/MacOS/WeavePivot"
files_a, files_b = file_map(original), file_map(fresh)
sections_a, sections_b = file_sections(original/binary), file_sections(fresh/binary)
header_a, images_a = renditions(original)
header_b, images_b = renditions(fresh)
result = {
    "providedExecutableSHA256": files_a[binary],
    "freshExecutableSHA256": files_b[binary],
    "providedFileCount": len(files_a),
    "rebuildFileCount": len(files_b),
    "differentOrMissingFiles": sorted(f for f in files_a.keys() | files_b.keys() if files_a.get(f) != files_b.get(f)),
    "machOFileBackedSections": {
        arch: {
            "providedCount": len(a),
            "rebuildCount": len(sections_b[arch]),
            "differentOrMissingSections": sorted(s for s in a.keys() | sections_b[arch].keys() if a.get(s) != sections_b[arch].get(s)),
            "providedMachineCode": a["__TEXT,__text"],
            "freshMachineCode": sections_b[arch]["__TEXT,__text"],
        } for arch, a in sections_a.items()
    },
    "assetutilInfo": {
        "providedRenditions": len(images_a), "freshRenditions": len(images_b),
        "allRenditionEntriesEqual": images_a == images_b,
        "differentHeaderFields": sorted(k for k in header_a.keys() | header_b.keys() if header_a.get(k) != header_b.get(k)),
    },
}
print(json.dumps(result, indent=2))
