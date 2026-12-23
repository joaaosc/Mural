#!/bin/zsh
set -euo pipefail

root="${0:A:h}"
cd "$root"
source ci_scripts/release_rules.sh

current="$(mural_project_version "$root")"
parts=("${(@s:.:)current}")
echo "Versão atual: $current"
echo "1) Major  2) Minor  3) Patch  4) Manter $current (só a build sobe)"
read -r "choice?Qual número deseja aumentar? [1/2/3/4] "
case "$choice" in
    1) version="$(( parts[1] + 1 )).0.0" ;;
    2) version="${parts[1]}.$(( parts[2] + 1 )).0" ;;
    3) version="${parts[1]}.${parts[2]}.$(( parts[3] + 1 ))" ;;
    4) version="$current" ;;
    *) echo "Opção inválida." >&2; exit 1 ;;
esac

exec scripts/release.sh "$version" --stable
