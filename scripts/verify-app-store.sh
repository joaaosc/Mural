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
from xml.parsers.expat import ExpatError

app = pathlib.Path(sys.argv[1])
signature = pathlib.Path(sys.argv[3]).read_text()
errors = []

team = '33FPG9442W'
app_group = team + '.com.joaocosta.Mural'
user_selected_write = 'com.apple.security.files.user-selected.read-write'
scripting_targets = 'com.apple.security.scripting-targets'

def plist_dictionary(source, label, name):
    try:
        data = source.read_bytes() if isinstance(source, pathlib.Path) else source
        value = plistlib.loads(data)
    except (OSError, plistlib.InvalidFileException, ExpatError, ValueError, TypeError, OverflowError):
        errors.append(f'{label}: {name} ausente ou ilegível.')
        return {}
    if not isinstance(value, dict) or not all(isinstance(key, str) for key in value):
        errors.append(f'{label}: {name} deve ser um dicionário com chaves de texto.')
        return {}
    return value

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
        cloud_or_push = key == 'aps-environment' or key.startswith((
            'com.apple.developer.icloud', 'com.apple.developer.ubiquity',
            'com.apple.developer.aps-', 'com.apple.developer.pushkit.',
        ))
        forbidden = key.startswith(('com.apple.security.temporary-exception.', 'com.apple.security.cs.')) or \
            key in ('com.apple.security.get-task-allow', 'get-task-allow', 'com.apple.security.network.server')
        if cloud_or_push or (value and forbidden):
            errors.append(f'{label}: entitlement proibido em distribuição: {key}')

def check_local_info(label, info, usage_keys=()):
    for key in ('CKSharingSupported', 'NSUbiquitousContainers'):
        if key in info:
            errors.append(f'{label}: chave proibida no Info.plist de distribuição: {key}')
    for key, pattern in (
        ('CFBundleShortVersionString', r'[0-9]+(?:\.[0-9]+){2}'),
        ('CFBundleVersion', r'[0-9]+(?:\.[0-9]+){0,2}'),
    ):
        value = info.get(key)
        if not isinstance(value, str) or not re.fullmatch(pattern, value):
            errors.append(f'{label}: {key} ausente ou inválida no Info.plist.')
    for key in usage_keys:
        value = info.get(key)
        if not isinstance(value, str) or not value.strip():
            errors.append(f'{label}: Descrição de uso ausente ou inválida: {key}')

def entitlement_strings(label, executable_entitlements, key):
    value = executable_entitlements.get(key)
    if not isinstance(value, list) or not all(isinstance(item, str) for item in value):
        errors.append(f'{label}: {key} deve ser uma lista de strings.')
        return []
    return value

def check_ats(label, info):
    ats = info.get('NSAppTransportSecurity', {})
    if not isinstance(ats, dict):
        errors.append(f'{label}: NSAppTransportSecurity deve ser um dicionário.')
        return
    global_types = {
        'NSAllowsArbitraryLoads': bool,
        'NSAllowsArbitraryLoadsForMedia': bool,
        'NSAllowsArbitraryLoadsInWebContent': bool,
        'NSAllowsLocalNetworking': bool,
        'NSRequiresCertificateTransparency': bool,
        'NSRequiresNIAPTLSPackageVersion': str,
        'NSPinnedDomains': dict,
        'NSExceptionDomains': dict,
    }
    for key in ats.keys() - global_types.keys():
        errors.append(f'{label}: chave ATS desconhecida: {key}.')
    for key, expected_type in global_types.items():
        if key in ats and not isinstance(ats[key], expected_type):
            if key == 'NSExceptionDomains':
                errors.append(f'{label}: NSExceptionDomains deve ser um dicionário.')
            else:
                errors.append(f'{label}: NSAppTransportSecurity.{key} tem tipo inválido.')
        elif key in ats and ats[key] is True and key.startswith('NSAllows'):
            errors.append(f'{label}: política ATS do projeto (não regra geral da Mac App Store) rejeita {key}=YES.')
    domains = ats.get('NSExceptionDomains', {})
    if not isinstance(domains, dict):
        return
    domain_types = {
        'NSIncludesSubdomains': bool,
        'NSExceptionAllowsInsecureHTTPLoads': bool,
        'NSExceptionMinimumTLSVersion': str,
        'NSExceptionRequiresForwardSecrecy': bool,
        'NSRequiresCertificateTransparency': bool,
        'NSExceptionRequiresNIAPTLSPackageVersion': str,
    }
    tls_versions = {'TLSv1.0', 'TLSv1.1', 'TLSv1.2', 'TLSv1.3'}
    for domain, settings in domains.items():
        if not isinstance(domain, str) or not domain or domain != domain.lower() or domain.startswith('*.'):
            errors.append(f'{label}: NSExceptionDomains contém um domínio inválido.')
        if not isinstance(settings, dict):
            errors.append(f'{label}: NSExceptionDomains.{domain} deve ser um dicionário.')
            continue
        for key in settings.keys() - domain_types.keys():
            errors.append(f'{label}: NSExceptionDomains.{domain} contém chave ATS desconhecida: {key}.')
        for key, value in settings.items():
            expected_type = domain_types.get(key)
            if expected_type and not isinstance(value, expected_type):
                errors.append(f'{label}: NSExceptionDomains.{domain}.{key} tem tipo inválido.')
            elif key == 'NSExceptionAllowsInsecureHTTPLoads' and value is True:
                errors.append(f'{label}: política ATS do projeto (não regra geral da Mac App Store) rejeita HTTP inseguro em {domain}.')
            elif key == 'NSExceptionRequiresForwardSecrecy' and value is False:
                errors.append(f'{label}: política ATS do projeto (não regra geral da Mac App Store) rejeita Forward Secrecy desativado em {domain}.')
            elif key == 'NSExceptionMinimumTLSVersion' and isinstance(value, str):
                if value not in tls_versions:
                    errors.append(f'{label}: NSExceptionDomains.{domain}.{key} tem valor inválido.')
                elif value in ('TLSv1.0', 'TLSv1.1'):
                    errors.append(f'{label}: política ATS do projeto (não regra geral da Mac App Store) rejeita {value} em {domain}.')
    pinned_domains = ats.get('NSPinnedDomains', {})
    if isinstance(pinned_domains, dict):
        pin_keys = {'NSPinnedCAIdentities', 'NSPinnedLeafIdentities'}
        for domain, settings in pinned_domains.items():
            if not isinstance(domain, str) or not domain or domain != domain.lower() or domain.startswith('*.'):
                errors.append(f'{label}: NSPinnedDomains contém um domínio inválido.')
            if not isinstance(settings, dict):
                errors.append(f'{label}: NSPinnedDomains.{domain} deve ser um dicionário.')
                continue
            if settings.keys() - (pin_keys | {'NSIncludesSubdomains'}):
                errors.append(f'{label}: NSPinnedDomains.{domain} contém chave desconhecida.')
            if 'NSIncludesSubdomains' in settings and not isinstance(settings['NSIncludesSubdomains'], bool):
                errors.append(f'{label}: NSPinnedDomains.{domain}.NSIncludesSubdomains deve ser booleano.')
            identity_keys = settings.keys() & pin_keys
            if not identity_keys:
                errors.append(f'{label}: NSPinnedDomains.{domain} precisa de identidades de certificado.')
            for key in identity_keys:
                identities = settings[key]
                if not isinstance(identities, list) or not identities:
                    errors.append(f'{label}: NSPinnedDomains.{domain}.{key} deve ser uma lista não vazia.')
                    continue
                for identity in identities:
                    digest = identity.get('SPKI-SHA256-BASE64') if isinstance(identity, dict) and set(identity) == {'SPKI-SHA256-BASE64'} else None
                    if not isinstance(digest, str) or not re.fullmatch(r'[A-Za-z0-9+/]{43}=', digest):
                        errors.append(f'{label}: NSPinnedDomains.{domain}.{key} contém identidade inválida.')

def has_bundle_executable(bundle):
    info_paths = (
        bundle / 'Contents/Info.plist', bundle / 'Info.plist',
        bundle / 'Resources/Info.plist', bundle / 'Versions/A/Resources/Info.plist',
    )
    for info_path in info_paths:
        try:
            bundle_info = plistlib.loads(info_path.read_bytes())
        except (OSError, plistlib.InvalidFileException):
            continue
        executable = bundle_info.get('CFBundleExecutable') if isinstance(bundle_info, dict) else None
        if not isinstance(executable, str) or not executable or pathlib.Path(executable).name != executable:
            continue
        candidates = (
            bundle / 'Contents/MacOS' / executable, bundle / executable,
            bundle / 'Versions/A' / executable, bundle / 'Versions/Current' / executable,
        )
        if any(candidate.is_file() for candidate in candidates):
            return True
    return False

# O endereço provisório de AppLinks (pacote MuralEditorKit); some quando a base do site publicado entra no código.
placeholder_address = b'endereco-a-definir.invalid'
# Exige marcadores isolados para não confundir caminhos embutidos com modos de teste.
test_types = (
    rb'PerformanceBoardFixture|FakeCalendar|FakeReminders|FakeBookSearch|FakeMusic|FakeShortcutsLibrary'
    rb'|FakeWeather|FakePlaceSearch|FixtureLinkPage|FixtureLinkPreviewFetcher|FixtureMusicArtworkFetcher'
    rb'|PreviewBackdrop|MusicCardSamples|MusicPreviewData'
)
test_executable_marker = re.compile(
    rb'(?<![\x20-\x7e])(?:-uiTesting\w*|-manualTesting|-performanceFixture|-performanceStrokes'
    rb'|-fakeMusicDenied|-fakeMusicNoSubscription|Mural(?:UI|Manual|Performance)Tests|WelcomePreview'
    rb'|MuralPerformanceTests pid=(?:[0-9]+ items=[0-9]+)?|XCTestConfigurationFilePath|' + test_types +
    rb'|_?\$s(?:8MuralKit|5Mural)\d+(?P<fixture>' + test_types + rb')\w*)(?![\x20-\x7e])'
)

def check_executable(label, bundle, bundle_info):
    name = bundle_info.get('CFBundleExecutable')
    if not isinstance(name, str) or not name or pathlib.Path(name).name != name:
        errors.append(f'{label}: executável não encontrado: CFBundleExecutable inválido.')
        return
    executable = bundle / 'Contents/MacOS' / name
    if not executable.is_file():
        errors.append(f'{label}: executável não encontrado.')
        return
    try:
        data = executable.read_bytes()
    except OSError:
        errors.append(f'{label}: executável ilegível.')
        return
    if placeholder_address in data:
        errors.append(f'{label}: o pacote ainda tem o endereço provisório da política de privacidade (AppLinks).')
    for marker in (b'CloudKit.framework/', b'CloudSyncController', b'DriveMirrorController'):
        if marker in data:
            errors.append(f'{label}: código de sincronização presente na versão local ({marker.decode()}).')
    for marker in (b'x-apple-reminderkit://', b'com.apple.Notes.SharingExtension', b'x-apple.systempreferences:'):
        if marker in data:
            errors.append(f'{label}: identificador interno da Apple presente no executável ({marker.decode()}).')
    markers = {
        (match['fixture'] or match.group()).decode()
        for match in test_executable_marker.finditer(data)
    }
    for marker in sorted(markers):
        errors.append(f'{label}: marcador de teste ou desempenho presente no executável ({marker}).')

def check_unverified_code(app, verified_bundles):
    for suffix in ('.app', '.appex', '.xpc', '.framework', '.bundle'):
        for bundle in app.rglob('*' + suffix):
            if bundle.resolve() in verified_bundles:
                continue
            if suffix in ('.app', '.appex', '.xpc', '.framework') or has_bundle_executable(bundle):
                errors.append(f'Código embutido sem política de verificação: {bundle.relative_to(app)}.')
    for library in app.rglob('*.dylib'):
        errors.append(f'Biblioteca dinâmica sem política de verificação: {library.relative_to(app)}.')

# shortcut: atualizar a tabela quando Apple acrescentar categorias ou razões oficiais.
api_reason_codes = {
    'NSPrivacyAccessedAPICategoryActiveKeyboards': {'3EC4.1', '54BD.1'},
    'NSPrivacyAccessedAPICategoryDiskSpace': {'85F4.1', 'E174.1', '7D9E.1', 'B728.1'},
    'NSPrivacyAccessedAPICategoryFileTimestamp': {'DDA9.1', 'C617.1', '3B52.1', '0A2A.1'},
    'NSPrivacyAccessedAPICategorySystemBootTime': {'35F9.1', '8FFB.1', '3D61.1'},
    'NSPrivacyAccessedAPICategoryUserDefaults': {'CA92.1', '1C8F.1', 'C56D.1', 'AC6B.1'},
}
collected_data_types = {
    'NSPrivacyCollectedDataTypeName', 'NSPrivacyCollectedDataTypeEmailAddress',
    'NSPrivacyCollectedDataTypePhoneNumber', 'NSPrivacyCollectedDataTypePhysicalAddress',
    'NSPrivacyCollectedDataTypeOtherUserContactInfo', 'NSPrivacyCollectedDataTypeHealth',
    'NSPrivacyCollectedDataTypeFitness', 'NSPrivacyCollectedDataTypePaymentInfo',
    'NSPrivacyCollectedDataTypeCreditInfo', 'NSPrivacyCollectedDataTypeOtherFinancialInfo',
    'NSPrivacyCollectedDataTypePreciseLocation', 'NSPrivacyCollectedDataTypeCoarseLocation',
    'NSPrivacyCollectedDataTypeSensitiveInfo', 'NSPrivacyCollectedDataTypeContacts',
    'NSPrivacyCollectedDataTypeEmailsOrTextMessages', 'NSPrivacyCollectedDataTypePhotosorVideos',
    'NSPrivacyCollectedDataTypeAudioData', 'NSPrivacyCollectedDataTypeGameplayContent',
    'NSPrivacyCollectedDataTypeCustomerSupport', 'NSPrivacyCollectedDataTypeOtherUserContent',
    'NSPrivacyCollectedDataTypeBrowsingHistory', 'NSPrivacyCollectedDataTypeSearchHistory',
    'NSPrivacyCollectedDataTypeUserID', 'NSPrivacyCollectedDataTypeDeviceID',
    'NSPrivacyCollectedDataTypePurchaseHistory', 'NSPrivacyCollectedDataTypeProductInteraction',
    'NSPrivacyCollectedDataTypeAdvertisingData', 'NSPrivacyCollectedDataTypeOtherUsageData',
    'NSPrivacyCollectedDataTypeCrashData', 'NSPrivacyCollectedDataTypePerformanceData',
    'NSPrivacyCollectedDataTypeOtherDiagnosticData', 'NSPrivacyCollectedDataTypeEnvironmentScanning',
    'NSPrivacyCollectedDataTypeHands', 'NSPrivacyCollectedDataTypeHead',
    'NSPrivacyCollectedDataTypeOtherDataTypes',
}
collected_data_purposes = {
    'NSPrivacyCollectedDataTypePurposeThirdPartyAdvertising',
    'NSPrivacyCollectedDataTypePurposeDeveloperAdvertising',
    'NSPrivacyCollectedDataTypePurposeAnalytics',
    'NSPrivacyCollectedDataTypePurposeProductPersonalization',
    'NSPrivacyCollectedDataTypePurposeAppFunctionality', 'NSPrivacyCollectedDataTypePurposeOther',
}

def check_privacy_manifest(label, path, required_reasons):
    try:
        privacy = plistlib.loads(path.read_bytes())
    except (OSError, plistlib.InvalidFileException, ExpatError) as error:
        errors.append(f'{label}: PrivacyInfo.xcprivacy ausente ou ilegível ({error}).')
        return
    if not isinstance(privacy, dict):
        errors.append(f'{label}: raiz de PrivacyInfo.xcprivacy deve ser um dicionário.')
        return
    tracking = privacy.get('NSPrivacyTracking', False)
    if not isinstance(tracking, bool):
        errors.append(f'{label}: NSPrivacyTracking deve ser booleano.')
        tracking = False
    elif tracking:
        errors.append(f'{label}: política de privacidade do projeto exige NSPrivacyTracking=false; revisão explícita necessária.')
    domains = privacy.get('NSPrivacyTrackingDomains', [])
    if not isinstance(domains, list) or not all(isinstance(domain, str) and domain for domain in domains):
        errors.append(f'{label}: NSPrivacyTrackingDomains deve ser uma lista de domínios não vazios.')
    if not tracking and 'NSPrivacyTrackingDomains' in privacy:
        errors.append(f'{label}: NSPrivacyTrackingDomains deve ser omitida com NSPrivacyTracking=false.')
    collected = privacy.get('NSPrivacyCollectedDataTypes', [])
    if not isinstance(collected, list):
        errors.append(f'{label}: NSPrivacyCollectedDataTypes deve ser uma lista.')
        collected = []
    collected_keys = {
        'NSPrivacyCollectedDataType', 'NSPrivacyCollectedDataTypeLinked',
        'NSPrivacyCollectedDataTypeTracking', 'NSPrivacyCollectedDataTypePurposes',
    }
    for item in collected:
        if not isinstance(item, dict) or set(item) != collected_keys:
            errors.append(f'{label}: cada entrada NSPrivacyCollectedDataTypes deve conter exatamente as quatro chaves oficiais.')
            continue
        data_type = item['NSPrivacyCollectedDataType']
        data_tracking = item['NSPrivacyCollectedDataTypeTracking']
        if not isinstance(data_type, str) or data_type not in collected_data_types:
            errors.append(f'{label}: NSPrivacyCollectedDataType desconhecido ou inválido: {data_type}.')
        if not isinstance(item['NSPrivacyCollectedDataTypeLinked'], bool) or not isinstance(data_tracking, bool):
            errors.append(f'{label}: os indicadores Linked e Tracking de dados coletados devem ser booleanos.')
        elif data_tracking and not tracking:
            errors.append(f'{label}: NSPrivacyCollectedDataTypeTracking=true é inconsistente com NSPrivacyTracking=false.')
        purposes = item['NSPrivacyCollectedDataTypePurposes']
        if not isinstance(purposes, list) or not purposes or any(
            not isinstance(purpose, str) or purpose not in collected_data_purposes for purpose in purposes
        ):
            errors.append(f'{label}: NSPrivacyCollectedDataTypePurposes contém finalidade inválida ou desconhecida.')
    reasons = {}
    entries = privacy.get('NSPrivacyAccessedAPITypes', [])
    if not isinstance(entries, list):
        errors.append(f'{label}: NSPrivacyAccessedAPITypes inválido no PrivacyInfo.xcprivacy.')
        return
    api_keys = {'NSPrivacyAccessedAPIType', 'NSPrivacyAccessedAPITypeReasons'}
    for item in entries:
        if not isinstance(item, dict) or set(item) != api_keys:
            errors.append(f'{label}: cada entrada NSPrivacyAccessedAPITypes deve conter exatamente as duas chaves oficiais.')
            continue
        category = item.get('NSPrivacyAccessedAPIType')
        values = item.get('NSPrivacyAccessedAPITypeReasons')
        if not isinstance(category, str) or not isinstance(values, list) or not values or \
           not all(isinstance(value, str) for value in values) or category in reasons:
            errors.append(f'{label}: categorias ou razões inválidas/duplicadas no PrivacyInfo.xcprivacy.')
            continue
        if category not in api_reason_codes:
            errors.append(f'{label}: categoria de API desconhecida no PrivacyInfo.xcprivacy: {category}.')
            continue
        invalid = set(values) - api_reason_codes[category]
        if invalid:
            errors.append(f'{label}: motivo não aprovado para {category}: {", ".join(sorted(invalid))}.')
            continue
        reasons[category] = values
    for category, required in required_reasons.items():
        missing = required - set(reasons.get(category, []))
        if missing:
            errors.append(f'{label}: PrivacyInfo.xcprivacy sem {category}: {", ".join(sorted(missing))}.')

check_signature('Buvard.app', signature, 'com.joaocosta.Mural')
ent = plist_dictionary(pathlib.Path(sys.argv[2]), 'Buvard.app', 'entitlements')
for key in ('com.apple.security.app-sandbox', 'com.apple.security.network.client',
            user_selected_write, 'com.apple.security.files.bookmarks.app-scope',
            'com.apple.security.personal-information.calendars',
            # Só para listar os atalhos do app Atalhos (NSAppleEventsUsageDescription): uso deliberado.
            'com.apple.security.automation.apple-events'):
    if ent.get(key) is not True:
        errors.append(f'Permissão necessária ausente: {key}')
if ent.get(scripting_targets) != {'com.apple.shortcuts.events': ['com.apple.shortcuts.run']}:
    errors.append(f'Buvard.app: {scripting_targets} deve conter somente com.apple.shortcuts.events / com.apple.shortcuts.run.')
check_forbidden_entitlements('Buvard.app', ent)
app_groups = entitlement_strings('Buvard.app', ent, 'com.apple.security.application-groups')
if app_group not in app_groups:
    errors.append(f'Buvard.app: faltou o grupo {app_group}.')
info = plist_dictionary(app / 'Contents/Info.plist', 'Buvard.app', 'Info.plist')
check_local_info('Buvard.app', info, (
    'NSAppleMusicUsageDescription', 'NSRemindersFullAccessUsageDescription', 'NSAppleEventsUsageDescription',
    'NSCalendarsFullAccessUsageDescription',
))
check_ats('Buvard.app', info)
check_executable('Buvard.app', app, info)
if info.get('CFBundleIdentifier') != 'com.joaocosta.Mural':
    errors.append('Bundle ID diferente do projeto.')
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
# O espaço em disco vem do leitor de pacotes do MuralKit: a extensão não o consulta, mas a chamada está no binário dela.
extension_reasons = {
    'NSPrivacyAccessedAPICategoryFileTimestamp': {'3B52.1'},
    'NSPrivacyAccessedAPICategoryDiskSpace': {'E174.1'},
}
check_privacy_manifest('Buvard.app', app / 'Contents/Resources/PrivacyInfo.xcprivacy', app_reasons)
import subprocess

def check_embedded(bundle, identifier, required_reasons, usage_keys=()):
    # O que vale para tudo que vai dentro do app: assinatura, sandbox, Info.plist, executável, versão e manifesto. Devolve as permissões.
    label = bundle.name
    validity = subprocess.run([
        'codesign', '--verify', '--strict', '--all-architectures', '-R',
        f'=anchor apple generic and certificate leaf[subject.OU] = "{team}"', str(bundle),
    ], capture_output=True, text=True)
    if validity.returncode:
        errors.append(f'{label}: assinatura sem origem Apple/equipe esperada ou inválida: {validity.stderr.strip()}')
    details = subprocess.run(['codesign', '-d', '--verbose=4', str(bundle)], capture_output=True, text=True)
    check_signature(label, details.stderr + details.stdout, identifier)
    out = subprocess.run(['codesign', '-d', '--entitlements', '-', '--xml', str(bundle)], capture_output=True)
    if out.returncode:
        errors.append(f'{label}: falha ao extrair entitlements da assinatura.')
    entitlements = plist_dictionary(out.stdout, label, 'entitlements')
    if entitlements.get('com.apple.security.app-sandbox') is not True:
        errors.append(f'{label}: App Sandbox desligada.')
    if scripting_targets in entitlements:
        errors.append(f'{label}: entitlement proibido em distribuição: {scripting_targets}')
    check_forbidden_entitlements(label, entitlements)
    bundle_info = plist_dictionary(bundle / 'Contents/Info.plist', label, 'Info.plist')
    check_local_info(label, bundle_info, usage_keys)
    if bundle_info.get('CFBundleIdentifier') != identifier:
        errors.append(f'{label}: Bundle ID deveria ser {identifier}.')
    check_ats(label, bundle_info)
    check_executable(label, bundle, bundle_info)
    for key in ('CFBundleShortVersionString', 'CFBundleVersion'):
        if bundle_info.get(key) != info.get(key):
            errors.append(f'{label}: {key} {bundle_info.get(key)} diferente do app ({info.get(key)}).')
    check_privacy_manifest(label, bundle / 'Contents/Resources/PrivacyInfo.xcprivacy', required_reasons)
    return entitlements

# Auxiliar embutido (Editor do Buvard): além do comum, o mesmo App Group e a gravação do app, sem rede.
helpers = sorted((app / 'Contents/Helpers').glob('*.app'))
if len(helpers) != 1:
    errors.append('Política do Buvard exige exatamente um auxiliar em Contents/Helpers.')
for helper in helpers:
    label = helper.name
    hent = check_embedded(helper, 'com.joaocosta.Mural.Editor', helper_reasons, ('NSAppleMusicUsageDescription',))
    helper_groups = entitlement_strings(label, hent, 'com.apple.security.application-groups')
    if app_group not in helper_groups:
        errors.append(f'{label}: faltou o grupo {app_group}.')
    if 'com.apple.security.network.client' in hent:
        errors.append(f'{label}: entitlement proibido em distribuição: com.apple.security.network.client')
    if hent.get(user_selected_write) is not True:
        errors.append(f'{label}: permissão necessária ausente: {user_selected_write}.')
# A miniatura e a prévia do Finder: só leem o arquivo que o sistema entrega, sem rede e sem gravar.
extensions = []
for name, identifier in (
    ('MuralThumbnail.appex', 'com.joaocosta.Mural.Thumbnail'), ('MuralPreview.appex', 'com.joaocosta.Mural.Preview'),
):
    extension = app / 'Contents/PlugIns' / name
    if not extension.is_dir():
        errors.append(f'Falta a extensão do Quick Look: {name}.')
        continue
    extensions.append(extension)
    xent = check_embedded(extension, identifier, extension_reasons)
    for key in ('com.apple.security.network.client', user_selected_write):
        if xent.get(key):
            errors.append(f'{name}: a extensão do Quick Look não pode ter {key}.')
check_unverified_code(app, {app.resolve(), *(bundle.resolve() for bundle in (*helpers, *extensions))})
for test_store in sorted(app.rglob('*.storekit')):
    errors.append(f'arquivo de loja de testes dentro do app: {test_store.relative_to(app)}.')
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
