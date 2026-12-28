#!/bin/sh
# Testes do MathPackage (gráfico completo, tendência, função, totais e figura), das contas às telas. Uns 3 minutos com o build
# pronto; nenhum toma o mouse nem o teclado. Uma falha em qualquer parte faz o script falhar.
# Uso: scripts/test-mathpackage.sh          tudo
#      scripts/test-mathpackage.sh contas   só o pacote: contas, dados do gráfico, arquivo e iCloud
set -eu
cd "$(dirname "$0")/.."

echo "1/2 contas, dados do gráfico, arquivo e iCloud"
swift test --build-system native --package-path Packages/MuralKit --filter \
    'NumberKitTests|ChartSeriesTests|TableChartTests|NativeTableTests|PlotSnapshotTests|PlotWindowTests|BoardMergeTests|CardRecordMappingTests|CloudSchema'
[ "${1:-}" = "contas" ] && exit 0

echo "2/2 trava da compra, telas, desfazer e exportação"
scripts/check-tests-idle.sh
# Mesma pasta de build de scripts/verify.sh, onde está o motivo de ela ser separada.
xcodebuild -project Buvard.xcodeproj -scheme Buvard -destination platform=macOS -quiet \
    -derivedDataPath "${DERIVED_DATA:-$HOME/Library/Developer/Xcode/DerivedData/Mural-testes}" \
    -only-testing:MuralTests/MathPackageTests \
    -only-testing:MuralTests/BoardWindowSessionPlotTests \
    -only-testing:MuralTests/BoardWindowSessionTableTests \
    -only-testing:MuralTests/BoardWindowSessionRemoteTests test
echo "ok"
