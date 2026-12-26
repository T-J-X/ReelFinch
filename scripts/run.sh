#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
if [[ ! -d .build/Xcode/Build/Products/Release/ReelFinch.app ]]; then
  ./scripts/build.sh -configuration Release
fi
open .build/Xcode/Build/Products/Release/ReelFinch.app
