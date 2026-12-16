#!/bin/zsh
# Hämtar det som är för stort för git: röstmotorn (sherpa-onnx, statiska bibliotek) och de svenska
# rösterna Alma (kvinna) och NST (man). De engelska rösterna hämtar appen själv när de behövs.
# Körs automatiskt av start.sh och scripts/release.sh när filerna saknas.
# Kontrollsummorna ser till att det är exakt de filer SAI är byggd och testad med.
set -euo pipefail
cd "$(dirname "$0")/.."

SHERPA_VERSION=v1.13.8
SHERPA_TAR=sherpa-onnx-$SHERPA_VERSION-osx-arm64-static-lib.tar.bz2
SHERPA_SHA=9091bf160dc7fdacedbc906b212badf53c2993f4e5277a0e03998e96c31d60da
VOICE=sv_SE-alma-medium
VOICE_TAR=vits-piper-$VOICE.tar.bz2
VOICE_SHA=4ab8212595575e52595bc95c37d0b4f79450c0f00b63496346cdc5941d913edc
MALE=sv_SE-nst-medium
MALE_SHA=5aed0f5ab75135fc3ba6a4f3567e171d72df753305b08a01ca42f79411587f67
BASE=https://github.com/k2-fsa/sherpa-onnx/releases/download

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

fetch() {  # url, fil, sha256
    echo "Hämtar $2…"
    curl -fsSL "$1" -o "$TMP/$2"
    echo "$3  $TMP/$2" | shasum -a 256 -c - > /dev/null || { echo "Fel kontrollsumma för $2"; exit 1; }
}

if [[ ! -f Vendor/sherpa-onnx/lib/libsherpa-onnx-c-api.a ]]; then
    fetch "$BASE/$SHERPA_VERSION/$SHERPA_TAR" "$SHERPA_TAR" "$SHERPA_SHA"
    tar xjf "$TMP/$SHERPA_TAR" -C "$TMP"
    rm -rf Vendor/sherpa-onnx/lib
    mv "$TMP/sherpa-onnx-$SHERPA_VERSION-osx-arm64-static-lib/lib" Vendor/sherpa-onnx/lib
    # Används inte av SAI.
    rm -f Vendor/sherpa-onnx/lib/libsherpa-onnx-portaudio_static.a Vendor/sherpa-onnx/lib/libsherpa-onnx-cxx-api.a
fi

if [[ ! -f Sources/SAI/Resources/piper/$VOICE.onnx ]]; then
    fetch "$BASE/tts-models/$VOICE_TAR" "$VOICE_TAR" "$VOICE_SHA"
    tar xjf "$TMP/$VOICE_TAR" -C "$TMP"
    mkdir -p Sources/SAI/Resources
    rm -rf Sources/SAI/Resources/piper
    mv "$TMP/vits-piper-$VOICE" Sources/SAI/Resources/piper
fi

if [[ ! -f Sources/SAI/Resources/piper/$MALE.onnx ]]; then
    fetch "$BASE/tts-models/vits-piper-$MALE.tar.bz2" "$MALE.tar.bz2" "$MALE_SHA"
    tar xjf "$TMP/$MALE.tar.bz2" -C "$TMP"
    mv "$TMP/vits-piper-$MALE/$MALE.onnx" "$TMP/vits-piper-$MALE/$MALE.onnx.json" Sources/SAI/Resources/piper/
    mv "$TMP/vits-piper-$MALE/MODEL_CARD" Sources/SAI/Resources/piper/MODEL_CARD-sv_SE-nst
fi
