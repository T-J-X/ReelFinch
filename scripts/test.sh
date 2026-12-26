#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
swift test --package-path Packages/ReelFinchKit
xcodebuild -project ReelFinch.xcodeproj -scheme ReelFinch -destination 'platform=macOS' -derivedDataPath .build/Xcode test "$@"
