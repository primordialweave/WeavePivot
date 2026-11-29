#!/bin/sh
set -eu
run_dir=$(cd "$(dirname "$0")" && pwd)
repo_root=$1
products="$run_dir/DerivedData/Build/Products/Debug"
native="$products/WeavePivot.app/Contents/MacOS"
python3 - "$repo_root/WeavePivot/Plugins/ClipboardPlugin/ClipboardHubView.swift" "$run_dir/ObservedHub.swift" <<'PYTHON'
import sys
from pathlib import Path
source, out = map(Path,sys.argv[1:])
view = source.read_text()
original = """                if asset.isRichText {
                    JadePill(
                        localize("clipboard.action.copyPlainText"),"""
before = """                    }
                }

""" + original
after = """                    }
                    .observeMT08()
                }

""" + original
assert view.count(before) == 1
out.write_text("@testable import WeavePivot\n" + view.replace(before, after))
PYTHON
xcrun swiftc -swift-version 6 -parse-as-library -target arm64-apple-macos26.0 -I "$products" -Xlinker -rpath -Xlinker "$native" "$native/WeavePivot.debug.dylib" "$run_dir/ObservedHub.swift" "$run_dir/Feedback.swift" -o "$run_dir/Feedback"
"$run_dir/Feedback" "$products/WeavePivot.app/Contents/Resources"

