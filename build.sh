#!/bin/zsh
set -eu
cd "$(dirname "$0")"
dst=.build/DuoMix.app/Contents
mkdir -p .build "$dst/MacOS" "$dst/Resources"
clang -mmacosx-version-min=14.2 -fobjc-arc -Wall -O2 -c Sources/Mixer.m -o .build/Mixer.o
swiftc -target "$(uname -m)-apple-macosx14.2" -module-cache-path .build/modules \
  -import-objc-header Sources/Mixer.h Sources/*.swift .build/Mixer.o \
  -framework AppKit -framework CoreAudio -framework AudioToolbox -o .build/DuoMix
cp Info.plist "$dst/"
cp Artwork/DuoMix.icns LICENSE "$dst/Resources/"
cp .build/DuoMix "$dst/MacOS/"
codesign --force --sign - .build/DuoMix.app
codesign --verify --strict .build/DuoMix.app
if [[ -d DuoMix.app ]]; then
    mv DuoMix.app ".build/previous-$(date +%s).app"
fi
mv .build/DuoMix.app DuoMix.app
