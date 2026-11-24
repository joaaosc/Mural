#!/bin/bash
# Verifica o .app de distribuição ou o .pkg exportado pelo Xcode, antes do upload.
# O .app dentro do archive normalmente ainda tem assinatura de desenvolvimento.
set -euo pipefail
if [[ $# != 1 || "$1" == --help ]]; then
    echo 'Uso: scripts/verify-app-store.sh /caminho/Buvard.pkg (ou Buvard.app exportado)'
    [[ "${1:-}" == --help ]] && exit 0
    exit 2
fi
input="$1"
work="$(mktemp -d "${TMPDIR:-/tmp}/mural-store-check.XXXXXX")"
trap 'rm -rf "$work"' EXIT
if [[ "$input" == *.pkg ]]; then
    pkgutil --check-signature "$input"
    pkgutil --expand-full "$input" "$work/package"
    app="$(find "$work/package" -type d -name Buvard.app -print -quit)"
else
    app="$input"
fi
[[ -d "$app/Contents" ]] || { echo 'Buvard.app não encontrado.' >&2; exit 1; }
# Imprime os diagnósticos mesmo se a validação falhar (inclusive o DR problemático).
codesign -d --verbose=4 "$app" 2> "$work/signature.txt"
cat "$work/signature.txt"
codesign -d -r- "$app"
if ! codesign --verify --deep --strict --all-architectures --verbose=4 "$app"; then
    echo 'ERRO: a assinatura não passa na verificação estrita.' >&2
    echo 'Se a mensagem for "does not satisfy its designated Requirement", compare acima o nome do certificado' >&2
    echo '(Authority=) com o subject.CN do requisito: nomes com acento podem vir em formas Unicode diferentes.' >&2
    exit 1
fi
codesign -d --entitlements - --xml "$app" > "$work/entitlements.plist"
# Quarentena em qualquer arquivo do pacote indica cópia baixada/não exportada.
if quarantined="$(xattr -r "$app" 2>/dev/null | grep 'com.apple.quarantine' || true)"; [[ -n "$quarantined" ]]; then
    echo 'ERRO: arquivos com com.apple.quarantine no pacote:' >&2
    echo "$quarantined" >&2
    exit 1
fi
/usr/bin/python3 - "$app" "$work/entitlements.plist" "$work/signature.txt" <<'PY'
import pathlib, plistlib, sys
app = pathlib.Path(sys.argv[1])
ent = plistlib.loads(pathlib.Path(sys.argv[2]).read_bytes())
signature = pathlib.Path(sys.argv[3]).read_text()
errors = []
for key in ('com.apple.security.app-sandbox', 'com.apple.security.network.client',
            'com.apple.security.files.user-selected.read-write',
            'com.apple.security.personal-information.calendars',
            # Só para listar os atalhos do app Atalhos (NSAppleEventsUsageDescription): uso deliberado.
            'com.apple.security.automation.apple-events'):
    if ent.get(key) is not True:
        errors.append(f'Permissão necessária ausente: {key}')
for key, value in ent.items():
    if value and (key.startswith('com.apple.security.temporary-exception.') or
                  key.startswith('com.apple.security.cs.') or
                  key in ('com.apple.security.get-task-allow', 'get-task-allow',
                          'com.apple.security.network.server')):
        errors.append(f'Permissão inesperada em distribuição: {key}')
# O arquivo de entitlements do projeto diz "development"; a exportação para a loja troca para "production".
if ent.get('com.apple.developer.aps-environment') != 'production':
    errors.append('com.apple.developer.aps-environment deveria ser "production" na distribuição.')
if ent.get('com.apple.developer.icloud-container-environment') == 'Development':
    errors.append('O iCloud está no ambiente Development; a distribuição usa Production.')
# Murais compartilhados (CloudKit), cópias na pasta Buvard do iCloud Drive (CloudDocuments).
container = 'iCloud.com.joaocosta.Mural'
for service in ('CloudKit', 'CloudDocuments'):
    if service not in (ent.get('com.apple.developer.icloud-services') or []):
        errors.append(f'Serviço do iCloud ausente: {service} (com.apple.developer.icloud-services).')
for key in ('com.apple.developer.icloud-container-identifiers', 'com.apple.developer.ubiquity-container-identifiers'):
    if container not in (ent.get(key) or []):
        errors.append(f'{key} deveria trazer {container}.')
if 'Authority=Apple Distribution:' not in signature and 'Authority=3rd Party Mac Developer Application:' not in signature:
    errors.append('Exige assinatura Mac App Store de distribuição; desenvolvimento/Developer ID/ad hoc não servem.')
if 'TeamIdentifier=33FPG9442W' not in signature:
    errors.append('TeamIdentifier diferente do projeto.')
info = plistlib.loads((app / 'Contents/Info.plist').read_bytes())
if info.get('CFBundleIdentifier') != 'com.joaocosta.Mural':
    errors.append('Bundle ID diferente do projeto.')
for key in ('NSRemindersFullAccessUsageDescription', 'NSAppleMusicUsageDescription',
            'NSAppleEventsUsageDescription', 'NSCalendarsFullAccessUsageDescription'):
    if not info.get(key):
        errors.append(f'Descrição de uso ausente: {key}')
if info.get('CKSharingSupported') is not True:
    errors.append('CKSharingSupported deveria ser YES: sem ele o convite do iCloud não abre o app.')
drive = (info.get('NSUbiquitousContainers') or {}).get(container) or {}
if drive.get('NSUbiquitousContainerIsDocumentScopePublic') is not True or drive.get('NSUbiquitousContainerName') != 'Buvard':
    errors.append('NSUbiquitousContainers sem a pasta pública "Buvard" do iCloud Drive.')
manifest = app / 'Contents/Resources/PrivacyInfo.xcprivacy'
if not manifest.exists():
    errors.append('PrivacyInfo.xcprivacy não foi incluído no produto.')
else:
    privacy = plistlib.loads(manifest.read_bytes())
    reasons = {item['NSPrivacyAccessedAPIType']: item['NSPrivacyAccessedAPITypeReasons']
               for item in privacy.get('NSPrivacyAccessedAPITypes', [])}
    for category, reason in [('UserDefaults', 'CA92.1'), ('FileTimestamp', 'C617.1'), ('DiskSpace', 'E174.1')]:
        if reason not in reasons.get('NSPrivacyAccessedAPICategory' + category, []):
            errors.append(f'Manifesto sem {category}: {reason}')
# Auxiliar embutido (Editor do Buvard): sandbox, mesmo App Group, manifesto e mesma versão do app.
import subprocess
helpers = sorted((app / 'Contents/Helpers').glob('*.app'))
if not helpers:
    errors.append('Nenhum auxiliar em Contents/Helpers.')
for helper in helpers:
    out = subprocess.run(['codesign', '-d', '--entitlements', '-', '--xml', str(helper)], capture_output=True)
    try:
        hent = plistlib.loads(out.stdout)
    except Exception:
        errors.append(f'{helper.name}: entitlements ilegíveis.')
        hent = {}
    if hent.get('com.apple.security.app-sandbox') is not True:
        errors.append(f'{helper.name}: App Sandbox desligada.')
    if '33FPG9442W.com.joaocosta.Mural' not in (hent.get('com.apple.security.application-groups') or []):
        errors.append(f'{helper.name}: faltou o grupo 33FPG9442W.com.joaocosta.Mural.')
    if not (helper / 'Contents/Resources/PrivacyInfo.xcprivacy').exists():
        errors.append(f'{helper.name}: PrivacyInfo.xcprivacy ausente.')
    hinfo = plistlib.loads((helper / 'Contents/Info.plist').read_bytes())
    for key in ('CFBundleShortVersionString', 'CFBundleVersion'):
        if hinfo.get(key) != info.get(key):
            errors.append(f'{helper.name}: {key} {hinfo.get(key)} diferente do app ({info.get(key)}).')
# WeatherKit exige o serviço no portal também; ausente só avisa (o cartão de clima fica sem dados).
if not ent.get('com.apple.developer.weatherkit'):
    print('AVISO: com.apple.developer.weatherkit ausente nos entitlements.', file=sys.stderr)
for error in errors:
    print('ERRO:', error, file=sys.stderr)
if errors:
    sys.exit(1)
print(f'OK: assinatura, sandbox e verificações locais de distribuição — versão {info.get("CFBundleShortVersionString")}, build {info.get("CFBundleVersion")}.')
print('A aprovação ainda depende da App Review, metadados e testes funcionais.')
PY
