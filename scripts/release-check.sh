#!/bin/zsh
# As regras do Buvard para um release, chamadas pelo comando geral antes de mudar qualquer coisa. Uso: release-check.sh <tag>
# A regra de qual tag vira release é a do Xcode Cloud: o erro aparece aqui, e não depois de a build falhar.
set -euo pipefail
root="${0:A:h:h}"
source "$root/ci_scripts/release_rules.sh"

# Um número fixo no projeto passa por cima do xcconfig, aqui e no Xcode Cloud.
check_setting() {
    local key="$1" expected="$2" settings
    settings="$(grep -F "\"$key\"" "$root/Buvard.xcodeproj/project.xcproj")" || { echo "não foi possível ler $key no projeto" >&2; exit 1 }
    if grep -v -F "\"$expected\"" <<< "$settings" >&2; then
        echo "o projeto fixa $key; para o alvo Mural, use: xcrun xcodeproj setting set $key '$expected' --target Mural" >&2
        exit 1
    fi
}
check_setting CURRENT_PROJECT_VERSION '$(CLOUD_BUILD_NUMBER)'
check_setting MARKETING_VERSION '$(CLOUD_MARKETING_VERSION)'
mural_release_tag_version "$1" "$root" >/dev/null
