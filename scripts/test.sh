#!/bin/sh
# Runs the tests. With only the Command Line Tools installed (no Xcode),
# Swift Testing ships outside the default search path, so point at it.
set -e
CLT=/Library/Developer/CommandLineTools/Library/Developer
if [ -d "$CLT/Frameworks/Testing.framework" ] && ! xcode-select -p | grep -q Xcode.app; then
    exec swift test \
        -Xswiftc -F"$CLT/Frameworks" -Xlinker -F"$CLT/Frameworks" \
        -Xlinker -rpath -Xlinker "$CLT/Frameworks" -Xlinker -rpath -Xlinker "$CLT/usr/lib" "$@"
fi
exec swift test "$@"
