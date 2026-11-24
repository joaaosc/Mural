#!/bin/sh
# Testes de interface: tomam a tela e o mouse por alguns minutos.
# Só começam com o Mac livre de outros testes e sem nenhum Buvard aberto (scripts/check-tests-idle.sh).
# Uso: scripts/ui-tests.sh [MuralUITests/MuralUITests/testNome]   (sem argumento: todos)
# Medições de desempenho (testPerformanceFixtureScrollAndZoom, testFolderHoverLeavePerformance) só rodam com a variável:
#   TEST_RUNNER_MURAL_PERF=1 scripts/ui-tests.sh MuralUITests/MuralUITests/testFolderHoverLeavePerformance
set -eu
cd "$(dirname "$0")/.."

scripts/check-tests-idle.sh ui
# Mesma pasta de build de scripts/verify.sh, onde está o motivo de ela ser separada.
xcodebuild -project Buvard.xcodeproj -scheme Buvard -destination platform=macOS -quiet \
    -derivedDataPath "$HOME/Library/Developer/Xcode/DerivedData/Mural-testes" \
    "-only-testing:${1:-MuralUITests}" test
