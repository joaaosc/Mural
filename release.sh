#!/bin/zsh
# O release do Buvard. Quem faz o trabalho é o comando geral `release`, da pasta mac-scripts; as regras do Buvard ficam em
# scripts/release-check.sh, que ele chama antes de mudar qualquer coisa. Ajuda: ./release.sh --help
set -euo pipefail
cd "${0:A:h}"

tool="${RELEASE_TOOL:-$HOME/Projects/mac-scripts/release}"
[[ -x "$tool" ]] || { echo "release: não achei o comando em $tool; informe o caminho em RELEASE_TOOL" >&2; exit 1 }

# Sem argumentos, pergunta tudo, e a tag final termina em -stable, que o Xcode Cloud sempre aceita.
(( $# )) || set -- --stable
exec "$tool" "$@"
