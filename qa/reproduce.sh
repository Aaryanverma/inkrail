#!/bin/bash
# Standalone observations on macOS. No app launch, user preferences, or existing library.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/.build/qa-journeys"
mkdir -p "$out/ModuleCache"
flags=(-swift-version 5 -parse-as-library -sdk "$(xcrun --sdk macosx --show-sdk-path)"
       -target "$(uname -m)-apple-macos13.0" -module-cache-path "$out/ModuleCache")
xcrun swiftc "${flags[@]}" -emit-library -emit-module -module-name InkrailCore \
    -emit-module-path "$out/InkrailCore.swiftmodule" \
    -Xlinker -install_name -Xlinker @rpath/libInkrailCore.dylib \
    Sources/InkrailCore/*.swift -o "$out/libInkrailCore.dylib"
xcrun swiftc "${flags[@]}" -I "$out" -L "$out" -lInkrailCore \
    -Xlinker -rpath -Xlinker @loader_path \
    Sources/Inkrail/Editor/LetterEditor.swift Sources/Inkrail/AppModel.swift \
    scripts/fixtures/storage-model-support.swift qa/JourneyProbes.swift -o "$out/journeys"
"$out/journeys"
