#!/bin/sh
set -eu
run_dir=$(cd "$(dirname "$0")" && pwd)
products="$run_dir/DerivedData/Build/Products/Debug"
native="$products/WeavePivot.app/Contents/MacOS"
xcrun swiftc -swift-version 5 -parse-as-library -target arm64-apple-macos26.0 -I "$products" -Xlinker -rpath -Xlinker "$native" "$native/WeavePivot.debug.dylib" "$run_dir/$1.swift" -o "$run_dir/$1"

