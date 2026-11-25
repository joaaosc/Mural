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
    if ! pkgutil --check-signature "$input" > "$work/package-signature.txt" 2>&1; then
        cat "$work/package-signature.txt" >&2
        exit 1
    fi
    /usr/bin/python3 - "$work/package-signature.txt" <<'PY'
import pathlib, re, sys

signature = pathlib.Path(sys.argv[1]).read_text()
chain = re.search(r'(?m)^[ \t]*Certificate Chain:[ \t]*\r?\n[ \t]*1\.[ \t]*(.+)$', signature)
leaf = chain.group(1).strip() if chain else ''
if not leaf.startswith('3rd Party Mac Developer Installer:'):
    print('ERRO: o .pkg exige certificado 3rd Party Mac Developer Installer da Mac App Store; Developer ID Installer não serve.', file=sys.stderr)
    sys.exit(1)
if leaf != '3rd Party Mac Developer Installer: 33FPG9442W' and \
   not leaf.endswith('(33FPG9442W)'):
    print('ERRO: TeamIdentifier do certificado instalador diferente do projeto.', file=sys.stderr)
    sys.exit(1)
PY
    cat "$work/package-signature.txt"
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
if ! codesign --verify --deep --strict --all-architectures --verbose=4 \
    -R '=anchor apple generic and certificate leaf[subject.OU] = "33FPG9442W"' "$app"; then
    echo 'ERRO: a assinatura não passa na verificação estrita.' >&2
    echo 'O requisito externo exige certificado emitido pela Apple para a equipe 33FPG9442W.' >&2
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
import pathlib, plistlib, re, sys
app = pathlib.Path(sys.argv[1])
ent = plistlib.loads(pathlib.Path(sys.argv[2]).read_bytes())
signature = pathlib.Path(sys.argv[3]).read_text()
errors = []

team = '33FPG9442W'
app_group = team + '.com.joaocosta.Mural'

def check_signature(label, details, identifier):
    signed_identifiers = [line.removeprefix('Identifier=') for line in details.splitlines()
                          if line.startswith('Identifier=')]
    if identifier not in signed_identifiers:
        errors.append(f'{label}: Identifier da assinatura deveria ser {identifier}.')
    authorities = [line.removeprefix('Authority=') for line in details.splitlines()
                   if line.startswith('Authority=')]
    if not any(name.startswith(('Apple Distribution:', '3rd Party Mac Developer Application:'))
               for name in authorities):
        errors.append(f'{label}: exige assinatura de distribuição da Mac App Store.')
    if not re.search(rf'(?m)^TeamIdentifier={re.escape(team)}$', details):
        errors.append(f'{label}: TeamIdentifier diferente do projeto.')
    flags = re.search(r'\bflags=0x[0-9a-fA-F]+\(([^)]*)\)', details)
    if not flags or 'runtime' not in {flag.strip().lower() for flag in flags.group(1).split(',')}:
        errors.append(f'{label}: Hardened Runtime ausente na assinatura.')

def check_forbidden_entitlements(label, executable_entitlements):
    for key, value in executable_entitlements.items():
        forbidden = key.startswith(('com.apple.security.temporary-exception.', 'com.apple.security.cs.')) or \
            key in ('com.apple.security.get-task-allow', 'get-task-allow', 'com.apple.security.network.server')
        if value and forbidden:
            errors.append(f'{label}: entitlement proibido em distribuição: {key}')

def entitlement_strings(label, executable_entitlements, key):
    value = executable_entitlements.get(key)
    if not isinstance(value, list) or not all(isinstance(item, str) for item in value):
        errors.append(f'{label}: {key} deve ser uma lista de strings.')
        return []
    return value

def check_privacy_manifest(label, path, required_reasons):
    try:
        privacy = plistlib.loads(path.read_bytes())
    except (OSError, plistlib.InvalidFileException) as error:
        errors.append(f'{label}: PrivacyInfo.xcprivacy ausente ou ilegível ({error}).')
        return
    reasons = {}
    entries = privacy.get('NSPrivacyAccessedAPITypes', [])
    if not isinstance(entries, list):
        errors.append(f'{label}: NSPrivacyAccessedAPITypes inválido no PrivacyInfo.xcprivacy.')
        return
    for item in entries:
        if not isinstance(item, dict):
            errors.append(f'{label}: entrada inválida no PrivacyInfo.xcprivacy.')
            continue
        category = item.get('NSPrivacyAccessedAPIType')
        values = item.get('NSPrivacyAccessedAPITypeReasons')
        if not isinstance(category, str) or not isinstance(values, list) or \
           not all(isinstance(value, str) for value in values) or category in reasons:
            errors.append(f'{label}: categorias ou razões inválidas/duplicadas no PrivacyInfo.xcprivacy.')
            continue
        reasons[category] = values
    for category, required in required_reasons.items():
        missing = required - set(reasons.get(category, []))
        if missing:
            errors.append(f'{label}: PrivacyInfo.xcprivacy sem {category}: {", ".join(sorted(missing))}.')

check_signature('Buvard.app', signature, 'com.joaocosta.Mural')
for key in ('com.apple.security.app-sandbox', 'com.apple.security.network.client',
            'com.apple.security.files.user-selected.read-write',
            'com.apple.security.personal-information.calendars',
            # Só para listar os atalhos do app Atalhos (NSAppleEventsUsageDescription): uso deliberado.
            'com.apple.security.automation.apple-events'):
    if ent.get(key) is not True:
        errors.append(f'Permissão necessária ausente: {key}')
check_forbidden_entitlements('Buvard.app', ent)
# O arquivo de entitlements do projeto diz "development"; a exportação para a loja troca para "production".
if ent.get('com.apple.developer.aps-environment') != 'production':
    errors.append('com.apple.developer.aps-environment deveria ser "production" na distribuição.')
if ent.get('com.apple.developer.icloud-container-environment') != 'Production':
    errors.append('com.apple.developer.icloud-container-environment deveria ser "Production" na distribuição.')
app_groups = entitlement_strings('Buvard.app', ent, 'com.apple.security.application-groups')
icloud_services = entitlement_strings('Buvard.app', ent, 'com.apple.developer.icloud-services')
icloud_containers = entitlement_strings('Buvard.app', ent, 'com.apple.developer.icloud-container-identifiers')
ubiquity_containers = entitlement_strings('Buvard.app', ent, 'com.apple.developer.ubiquity-container-identifiers')
if app_group not in app_groups:
    errors.append(f'Buvard.app: faltou o grupo {app_group}.')
# Murais compartilhados (CloudKit), cópias na pasta Buvard do iCloud Drive (CloudDocuments).
container = 'iCloud.com.joaocosta.Mural'
for service in ('CloudKit', 'CloudDocuments'):
    if service not in icloud_services:
        errors.append(f'Serviço do iCloud ausente: {service} (com.apple.developer.icloud-services).')
if container not in icloud_containers:
    errors.append(f'com.apple.developer.icloud-container-identifiers deveria trazer {container}.')
if container not in ubiquity_containers:
    errors.append(f'com.apple.developer.ubiquity-container-identifiers deveria trazer {container}.')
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
# Razões conhecidas no código; a declaração não comprova o comportamento de privacidade.
app_reasons = {
    'NSPrivacyAccessedAPICategoryUserDefaults': {'CA92.1', '1C8F.1'},
    'NSPrivacyAccessedAPICategoryFileTimestamp': {'C617.1', '3B52.1'},
    'NSPrivacyAccessedAPICategoryDiskSpace': {'E174.1'},
    'NSPrivacyAccessedAPICategorySystemBootTime': {'35F9.1'},
}
helper_reasons = {
    'NSPrivacyAccessedAPICategoryUserDefaults': {'CA92.1', '1C8F.1'},
    'NSPrivacyAccessedAPICategoryFileTimestamp': {'C617.1', '3B52.1'},
    'NSPrivacyAccessedAPICategoryDiskSpace': {'E174.1'},
}
check_privacy_manifest('Buvard.app', app / 'Contents/Resources/PrivacyInfo.xcprivacy', app_reasons)
# Auxiliar embutido (Editor do Buvard): sandbox, mesmo App Group, manifesto e mesma versão do app.
import subprocess
helpers = sorted((app / 'Contents/Helpers').glob('*.app'))
if not helpers:
    errors.append('Nenhum auxiliar em Contents/Helpers.')
for helper in helpers:
    label = helper.name
    validity = subprocess.run([
        'codesign', '--verify', '--strict', '--all-architectures', '-R',
        f'=anchor apple generic and certificate leaf[subject.OU] = "{team}"', str(helper),
    ], capture_output=True, text=True)
    if validity.returncode:
        errors.append(f'{label}: assinatura sem origem Apple/equipe esperada ou inválida: {validity.stderr.strip()}')
    hsignature = subprocess.run(['codesign', '-d', '--verbose=4', str(helper)], capture_output=True, text=True)
    check_signature(label, hsignature.stderr + hsignature.stdout, 'com.joaocosta.Mural.Editor')
    out = subprocess.run(['codesign', '-d', '--entitlements', '-', '--xml', str(helper)], capture_output=True)
    try:
        hent = plistlib.loads(out.stdout)
    except Exception:
        errors.append(f'{label}: entitlements ilegíveis.')
        hent = {}
    if hent.get('com.apple.security.app-sandbox') is not True:
        errors.append(f'{label}: App Sandbox desligada.')
    helper_groups = entitlement_strings(label, hent, 'com.apple.security.application-groups')
    if app_group not in helper_groups:
        errors.append(f'{label}: faltou o grupo {app_group}.')
    if hent.get('com.apple.security.network.client') is not True:
        errors.append(f'{label}: network.client ausente.')
    check_forbidden_entitlements(label, hent)
    try:
        hinfo = plistlib.loads((helper / 'Contents/Info.plist').read_bytes())
    except (OSError, plistlib.InvalidFileException) as error:
        errors.append(f'{label}: Info.plist ausente ou ilegível ({error}).')
        hinfo = {}
    if hinfo.get('CFBundleIdentifier') != 'com.joaocosta.Mural.Editor':
        errors.append(f'{label}: Bundle ID deveria ser com.joaocosta.Mural.Editor.')
    for key in ('CFBundleShortVersionString', 'CFBundleVersion'):
        if hinfo.get(key) != info.get(key):
            errors.append(f'{label}: {key} {hinfo.get(key)} diferente do app ({info.get(key)}).')
    check_privacy_manifest(label, helper / 'Contents/Resources/PrivacyInfo.xcprivacy', helper_reasons)
if ent.get('com.apple.developer.weatherkit') is not True:
    errors.append('com.apple.developer.weatherkit ausente; o cartão de Tempo ficará sem dados.')
for error in errors:
    print('ERRO:', error, file=sys.stderr)
if errors:
    sys.exit(1)
print(f'OK: assinatura, sandbox e declarações dos PrivacyInfo.xcprivacy verificadas — versão {info.get("CFBundleShortVersionString")}, build {info.get("CFBundleVersion")}.')
print('Os manifestos são metadados declarados e não comprovam o comportamento de privacidade do app.')
print('A aprovação ainda depende da App Review, metadados e testes funcionais.')
PY
