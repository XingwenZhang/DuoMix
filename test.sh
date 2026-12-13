#!/bin/zsh
set -eu
cd "$(dirname "$0")"
mkdir -p .build
clang -fobjc-arc -Wall -Werror -O2 -mmacosx-version-min=14.2 Tests/AudioTests.m \
    -framework CoreAudio -framework AudioToolbox -framework AppKit -framework Foundation -o .build/AudioTests
.build/AudioTests
zsh Tests/boost.sh
swiftc -module-cache-path .build/modules Sources/Scale.swift Tests/ScaleTests.swift -o .build/ScaleTests
.build/ScaleTests
clang -mmacosx-version-min=14.2 -fobjc-arc -Wall -O2 -c Sources/Mixer.m -o .build/TestMixer.o
swiftc -target "$(uname -m)-apple-macosx14.2" -module-cache-path .build/modules \
    -import-objc-header Sources/Mixer.h Sources/Model.swift Tests/StartupTests.swift .build/TestMixer.o \
    -framework AppKit -framework CoreAudio -framework AudioToolbox -o .build/StartupTests
.build/StartupTests
