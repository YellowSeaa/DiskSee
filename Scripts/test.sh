#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Some standalone Command Line Tools releases omit this search path.
frameworks="${DEVELOPER_DIR:-$(xcode-select -p)}/Library/Developer/Frameworks"
if [[ -d "$frameworks/Testing.framework" ]]; then
    exec swift test --disable-xctest --enable-swift-testing -Xswiftc "-F$frameworks" \
        -Xlinker -rpath -Xlinker "$frameworks" -Xlinker -rpath -Xlinker "$frameworks/../usr/lib" "$@"
fi
exec swift test "$@"
