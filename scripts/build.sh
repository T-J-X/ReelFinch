#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
xcodebuild -project ReelFinch.xcodeproj -scheme ReelFinch -destination 'platform=macOS' -derivedDataPath .build/Xcode build "$@"
