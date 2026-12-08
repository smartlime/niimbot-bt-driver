#!/bin/sh
set -eu
case "${1:-}" in
    ""|--universal) ;;
    *) printf 'Usage: %s [--universal]\n' "$0" >&2; exit 2 ;;
esac
cd "$(dirname "$0")"
app="build/Niimbot BT Driver.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Helpers"
cp Info.plist "$app/Contents/"
cp printer.conf "$app/Contents/Resources/"
cp Resources/* "$app/Contents/Resources/"
install -m 755 submit.sh "$app/Contents/Resources/submit.sh"
skill=".agents/skills/niimbot-print"
mkdir -p "$app/Contents/Resources/AgentSkill/agents"
cp "$skill/SKILL.md" "$app/Contents/Resources/AgentSkill/"
cp "$skill/agents/openai.yaml" "$app/Contents/Resources/AgentSkill/agents/"
export MACOSX_DEPLOYMENT_TARGET=14.0
compile() {
    output=$1
    shift
    swiftc "$@" -swift-version 5 -I Sources/CUPS -module-cache-path build/ModuleCache -parse-as-library Shared/*.swift Sources/*.swift -o "$output/NiimbotBTDriver"
    swiftc "$@" -swift-version 5 -module-cache-path build/ModuleCache Shared/*.swift CLI/main.swift -o "$output/niimbot-print"
}
if [ "${1:-}" = --universal ]; then
    for arch in arm64 x86_64; do
        mkdir -p "build/$arch"
        compile "build/$arch" -target "$arch-apple-macosx14.0"
    done
    lipo -create build/arm64/NiimbotBTDriver build/x86_64/NiimbotBTDriver -output "$app/Contents/MacOS/NiimbotBTDriver"
    lipo -create build/arm64/niimbot-print build/x86_64/niimbot-print -output "$app/Contents/Helpers/niimbot-print"
else
    mkdir -p build/native
    compile build/native
    install -m 755 build/native/NiimbotBTDriver "$app/Contents/MacOS/NiimbotBTDriver"
    install -m 755 build/native/niimbot-print "$app/Contents/Helpers/niimbot-print"
fi
codesign --force --sign - "$app/Contents/Helpers/niimbot-print"
codesign --force --sign - "$app"
printf '%s\n' "$PWD/$app"
