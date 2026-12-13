#!/bin/zsh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
clang -fobjc-arc -Wall -Werror -O2 -mmacosx-version-min=14.2 Tests/Boost.m \
    -framework CoreAudio -framework AudioToolbox -framework AppKit -framework Foundation -o .build/Boost
.build/Boost
