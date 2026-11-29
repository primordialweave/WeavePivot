#!/bin/zsh
set -eu
dir=${0:A:h}
cd "$dir"
product="$dir/DerivedData/Build/Products/Debug"
binary="$product/WeavePivot.app/Contents/MacOS/WeavePivot.debug.dylib"
xcrun clang -target arm64-apple-macos26 -fobjc-arc -c "$dir/DropFixture.m" -o "$dir/DropFixture.o"
xcrun swiftc -parse-as-library -target arm64-apple-macos26 -I "$product" "$dir/Probe.swift" -import-objc-header "$dir/DropFixture.h" "$dir/DropFixture.o" "$binary" -Xlinker -rpath -Xlinker "${binary:h}" -o "$dir/Probe"
"$dir/Probe" "$dir" "$product/WeavePivot.app/Contents/Resources/zh-Hans.lproj" > "$dir/results.jsonl" 2> "$dir/stderr.log"
