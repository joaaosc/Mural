#!/bin/sh
# Testes de interface: tomam a tela e o mouse por alguns minutos.
# Só começam com o Mac livre de outros testes e sem nenhum Mural aberto (scripts/check-tests-idle.sh).
# Uso: scripts/ui-tests.sh [MuralUITests/MuralUITests/testNome]   (sem argumento: todos)
set -eu
cd "$(dirname "$0")/.."

scripts/check-tests-idle.sh ui
# Mesma pasta de build de scripts/verify.sh, onde está o motivo de ela ser separada.
xcodebuild -project Mural.xcodeproj -scheme Mural -destination platform=macOS -quiet \
    -derivedDataPath "$HOME/Library/Developer/Xcode/DerivedData/Mural-testes" \
    "-only-testing:${1:-MuralUITests}" test
