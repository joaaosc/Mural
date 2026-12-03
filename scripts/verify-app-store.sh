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
warnings = []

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

def check_no_placeholder_address(label, bundle, bundle_info):
    name = bundle_info.get('CFBundleExecutable')
    executable = bundle / 'Contents/MacOS' / name if isinstance(name, str) and name else None
    if executable is None or not executable.is_file():
        errors.append(f'{label}: executável não encontrado para conferir o endereço da política de privacidade.')
    elif placeholder_address in executable.read_bytes():
        errors.append(f'{label}: o pacote ainda tem o endereço provisório da política de privacidade (AppLinks).')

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
    except (OSError, plistlib.InvalidFileException) as error:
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
        domains = []
    if not tracking and domains:
        errors.append(f'{label}: NSPrivacyTrackingDomains contém domínios com NSPrivacyTracking=false.')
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
# Nenhuma exportação real confirmou que a chave sempre vem: só o valor Development reprova; a ausência apenas avisa.
icloud_environment = ent.get('com.apple.developer.icloud-container-environment')
if icloud_environment == 'Development':
    errors.append('O iCloud está no ambiente Development; a distribuição usa Production.')
elif icloud_environment is None:
    warnings.append('com.apple.developer.icloud-container-environment ausente nos entitlements; confira o ambiente do iCloud na exportação.')
elif icloud_environment != 'Production':
    warnings.append(f'com.apple.developer.icloud-container-environment vale "{icloud_environment}"; a distribuição espera "Production".')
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
check_ats('Buvard.app', info)
check_no_placeholder_address('Buvard.app', app, info)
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
if len(helpers) != 1:
    errors.append('Política do Buvard exige exatamente um auxiliar em Contents/Helpers.')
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
    check_ats(label, hinfo)
    check_no_placeholder_address(label, helper, hinfo)
    for key in ('CFBundleShortVersionString', 'CFBundleVersion'):
        if hinfo.get(key) != info.get(key):
            errors.append(f'{label}: {key} {hinfo.get(key)} diferente do app ({info.get(key)}).')
    check_privacy_manifest(label, helper / 'Contents/Resources/PrivacyInfo.xcprivacy', helper_reasons)
check_unverified_code(app, {app.resolve(), *(helper.resolve() for helper in helpers)})
if ent.get('com.apple.developer.weatherkit') is not True:
    errors.append('com.apple.developer.weatherkit ausente; o cartão de Tempo ficará sem dados.')
for warning in warnings:
    print('AVISO:', warning, file=sys.stderr)
for error in errors:
    print('ERRO:', error, file=sys.stderr)
if errors:
    sys.exit(1)
print(f'OK: assinatura, sandbox e declarações dos PrivacyInfo.xcprivacy verificadas — versão {info.get("CFBundleShortVersionString")}, build {info.get("CFBundleVersion")}.')
print('Os manifestos são metadados declarados e não comprovam o comportamento de privacidade do app.')
print('A aprovação ainda depende da App Review, metadados e testes funcionais.')
PY
