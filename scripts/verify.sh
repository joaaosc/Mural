#!/bin/sh
# Verificação completa antes de um commit: formatação, arquivo de projeto,
# testes do domínio, build e testes do app. UI=1 inclui os testes de interface.
# Os testes do app e os de interface só começam com o Mac livre de outros testes.
set -eu
cd "$(dirname "$0")/.."

SOURCES="Mural Editor QuickLook MuralTests MuralUITests Packages/MuralKit/Sources Packages/MuralKit/Tests Packages/MuralEditorKit/Sources Packages/MuralEditorKit/Tests"
XCODEBUILD="xcodebuild -project Buvard.xcodeproj -scheme Buvard -destination platform=macOS -quiet"
# Pasta de build só dos testes (a mesma de scripts/ui-tests.sh). O teste grava o pacote como framework e a build do Xcode
# como biblioteca estática; na mesma pasta, o teste lê o módulo estático antigo e falha com "has no member".
DERIVED_DATA="$HOME/Library/Developer/Xcode/DerivedData/Mural-testes"

echo "1/5 formatação"
# shellcheck disable=SC2086
swift format lint --strict -r $SOURCES

echo "2/5 arquivo de projeto"
scripts/check-xcproj.sh

echo "3/5 domínio (MuralKit) e editor de texto (MuralEditorKit)"
swift test --package-path Packages/MuralKit
swift test --package-path Packages/MuralEditorKit

echo "4/5 build e testes do app"
scripts/check-tests-idle.sh
$XCODEBUILD -derivedDataPath "$DERIVED_DATA" -only-testing:MuralTests test

if [ "${UI:-0}" = "1" ]; then
    echo "5/5 testes de interface"
    scripts/ui-tests.sh
else
    echo "5/5 testes de interface: pulados (rode com UI=1)"
fi
echo "ok"
