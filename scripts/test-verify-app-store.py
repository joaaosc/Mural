#!/usr/bin/env python3
import os
import pathlib
import plistlib
import shutil
import subprocess
import tempfile
import textwrap
import unittest


SCRIPT = pathlib.Path(__file__).with_name("verify-app-store.sh")
TEAM = "33FPG9442W"
APP_GROUP = TEAM + ".com.joaocosta.Mural"
APP_REASONS = {
    "NSPrivacyAccessedAPICategoryUserDefaults": ["CA92.1", "1C8F.1"],
    "NSPrivacyAccessedAPICategoryFileTimestamp": ["C617.1", "3B52.1"],
    "NSPrivacyAccessedAPICategoryDiskSpace": ["E174.1"],
    "NSPrivacyAccessedAPICategorySystemBootTime": ["35F9.1"],
}
HELPER_REASONS = {
    "NSPrivacyAccessedAPICategoryUserDefaults": ["CA92.1", "1C8F.1"],
    "NSPrivacyAccessedAPICategoryFileTimestamp": ["C617.1", "3B52.1"],
    "NSPrivacyAccessedAPICategoryDiskSpace": ["E174.1"],
}
EXTENSION_REASONS = {
    "NSPrivacyAccessedAPICategoryFileTimestamp": ["3B52.1"],
    "NSPrivacyAccessedAPICategoryDiskSpace": ["E174.1"],
}


def write_plist(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(plistlib.dumps(value))


def write_manifest(path, reasons):
    write_plist(path, {
        "NSPrivacyAccessedAPITypes": [
            {
                "NSPrivacyAccessedAPIType": category,
                "NSPrivacyAccessedAPITypeReasons": codes,
            }
            for category, codes in reasons.items()
        ],
        "NSPrivacyCollectedDataTypes": [],
        "NSPrivacyTracking": False,
    })


def collected_data_entry(data_type="NSPrivacyCollectedDataTypeContacts", tracking=False,
                        purpose="NSPrivacyCollectedDataTypePurposeAppFunctionality"):
    return {
        "NSPrivacyCollectedDataType": data_type,
        "NSPrivacyCollectedDataTypeLinked": False,
        "NSPrivacyCollectedDataTypeTracking": tracking,
        "NSPrivacyCollectedDataTypePurposes": [purpose],
    }


def distribution_signature(bundle_id, team=TEAM, runtime=True):
    flags = "0x10000(runtime)" if runtime else "0x0(adhoc)"
    return "\n".join((
        f"Identifier={bundle_id}",
        f"Authority=Apple Distribution: Fixture ({team})",
        f"TeamIdentifier={team}",
        f"CodeDirectory v=20500 size=1234 flags={flags} hashes=32+7 location=embedded",
        "Runtime Version=15.0.0",
        "",
    ))


class VerifyAppStoreTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.root = pathlib.Path(self.temporary.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.app = self.root / "Buvard.app"
        self.helper = self.app / "Contents/Helpers/Editor.app"
        self.app_resources = self.app / "Contents/Resources"
        self.helper_resources = self.helper / "Contents/Resources"
        self.package_signature = self.root / "pkgutil-signature.txt"
        self.package_expanded = self.root / "pkg-expanded"
        self.write_command("codesign", """\
            #!/usr/bin/python3
            import pathlib, sys
            args = sys.argv[1:]
            target = pathlib.Path(args[-1])
            if args and args[0] == '--verify':
                if '-R' in args:
                    requirement = args[args.index('-R') + 1]
                    if requirement != '=anchor apple generic and certificate leaf[subject.OU] = "33FPG9442W"':
                        raise SystemExit(2)
                    if (target / 'Contents/Resources/test-untrusted').exists():
                        sys.stderr.write('Assinatura não foi emitida pela Apple.')
                        raise SystemExit(1)
                raise SystemExit(0)
            if '--entitlements' in args:
                sys.stdout.buffer.write((target / 'Contents/Resources/test-entitlements.plist').read_bytes())
                if (target / 'Contents/Resources/test-entitlements-error').exists():
                    raise SystemExit(1)
            elif '--verbose=4' in args:
                sys.stderr.write((target / 'Contents/Resources/test-signature.txt').read_text())
            elif '-r-' in args:
                print('designated => identifier fixture')
            else:
                raise SystemExit(2)
        """)
        self.write_command("xattr", """\
            #!/bin/sh
            exit 0
        """)
        self.write_command("pkgutil", """\
            #!/usr/bin/python3
            import os, pathlib, shutil, sys
            args = sys.argv[1:]
            if args[0] == '--check-signature':
                sys.stdout.write(pathlib.Path(os.environ['PACKAGE_SIGNATURE']).read_text())
            elif args[0] == '--expand-full':
                destination = pathlib.Path(args[2])
                destination.mkdir(parents=True)
                shutil.copytree(os.environ['FIXTURE_APP'], destination / 'Buvard.app')
                pathlib.Path(os.environ['PACKAGE_EXPANDED_MARKER']).touch()
            else:
                raise SystemExit(2)
        """)
        self.write_bundle(
            self.app,
            bundle_id="com.joaocosta.Mural",
            version="2.1.6",
            build="31",
            entitlements={
                "com.apple.security.app-sandbox": True,
                "com.apple.security.network.client": True,
                "com.apple.security.files.user-selected.read-write": True,
                "com.apple.security.files.bookmarks.app-scope": True,
                "com.apple.security.personal-information.calendars": True,
                "com.apple.security.automation.apple-events": True,
                "com.apple.security.scripting-targets": {"com.apple.shortcuts.events": ["com.apple.shortcuts.run"]},
                "com.apple.security.application-groups": [APP_GROUP],
                "com.apple.developer.weatherkit": True,
            },
            signature=distribution_signature("com.joaocosta.Mural"),
            reasons=APP_REASONS,
        )
        self.write_bundle(
            self.helper,
            bundle_id="com.joaocosta.Mural.Editor",
            version="2.1.6",
            build="31",
            entitlements={
                "com.apple.security.app-sandbox": True,
                "com.apple.security.application-groups": [APP_GROUP],
                "com.apple.security.files.user-selected.read-write": True,
            },
            signature=distribution_signature("com.joaocosta.Mural.Editor"),
            reasons=HELPER_REASONS,
            include_usage_descriptions=False,
        )
        for name in ("Thumbnail", "Preview"):
            self.write_bundle(
                self.app / f"Contents/PlugIns/Mural{name}.appex",
                bundle_id=f"com.joaocosta.Mural.{name}",
                version="2.1.6",
                build="31",
                entitlements={
                    "com.apple.security.app-sandbox": True,
                    "com.apple.security.files.user-selected.read-only": True,
                },
                signature=distribution_signature(f"com.joaocosta.Mural.{name}"),
                reasons=EXTENSION_REASONS,
                include_usage_descriptions=False,
            )

    def tearDown(self):
        self.temporary.cleanup()

    def write_command(self, name, contents):
        command = self.bin / name
        command.write_text(textwrap.dedent(contents))
        command.chmod(0o755)

    def write_bundle(
        self,
        bundle,
        *,
        bundle_id,
        version,
        build,
        entitlements,
        signature,
        reasons,
        include_usage_descriptions=True,
    ):
        contents = bundle / "Contents"
        resources = contents / "Resources"
        (contents / "MacOS").mkdir(parents=True, exist_ok=True)
        (contents / "MacOS" / bundle.stem).write_bytes(b"fixture executable")
        info = {
            "CFBundleExecutable": bundle.stem,
            "CFBundleIdentifier": bundle_id,
            "CFBundleShortVersionString": version,
            "CFBundleVersion": build,
        }
        if include_usage_descriptions:
            info.update({
                "NSRemindersFullAccessUsageDescription": "fixture",
                "NSAppleMusicUsageDescription": "fixture",
                "NSAppleEventsUsageDescription": "fixture",
                "NSCalendarsFullAccessUsageDescription": "fixture",
            })
        write_plist(contents / "Info.plist", info)
        write_plist(resources / "test-entitlements.plist", entitlements)
        (resources / "test-signature.txt").write_text(signature)
        write_manifest(resources / "PrivacyInfo.xcprivacy", reasons)

    def write_package(self, installer_certificate):
        package = self.root / "Buvard.pkg"
        package.write_bytes(b"fixture package")
        self.package_signature.write_text(
            f'Package "Buvard.pkg":\n'
            '   Status: signed by a certificate trusted by Mac OS X\n'
            '   Certificate Chain:\n'
            f'    1. {installer_certificate}\n'
            '    2. Apple Worldwide Developer Relations Certification Authority\n'
        )
        return package

    def run_verifier(self, input_path=None):
        env = os.environ.copy()
        env["PATH"] = f"{self.bin}{os.pathsep}{env['PATH']}"
        env["PACKAGE_SIGNATURE"] = str(self.package_signature)
        env["FIXTURE_APP"] = str(self.app)
        env["PACKAGE_EXPANDED_MARKER"] = str(self.package_expanded)
        return subprocess.run(
            ["bash", str(SCRIPT), str(input_path or self.app)],
            capture_output=True,
            text=True,
            env=env,
            check=False,
        )

    def test_accepts_distribution_like_app_and_helper_fixtures(self):
        result = self.run_verifier()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("não comprovam o comportamento de privacidade", result.stdout)

    def test_rejects_placeholder_privacy_address_in_app_and_helper_executables(self):
        for bundle in (self.app, self.helper):
            with self.subTest(bundle=bundle.name):
                executable = bundle / "Contents/MacOS" / bundle.stem
                executable.write_bytes(b"\0https://endereco-a-definir.invalid/privacidade/\0")
                result = self.run_verifier()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(
                    f"{bundle.name}: o pacote ainda tem o endereço provisório da política de privacidade (AppLinks)",
                    result.stderr,
                )
                executable.write_bytes(b"fixture executable")

    def test_rejects_sync_code_even_without_entitlements(self):
        for bundle in (self.app, self.helper):
            for marker in (b'CloudKit.framework/Versions/A/CloudKit', b'CloudSyncController', b'DriveMirrorController'):
                with self.subTest(bundle=bundle.name, marker=marker):
                    executable = bundle / "Contents/MacOS" / bundle.stem
                    executable.write_bytes(marker)
                    result = self.run_verifier()
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn(f"{bundle.name}: código de sincronização presente", result.stderr)
                    executable.write_bytes(b"fixture executable")

    def test_rejects_test_and_performance_markers_in_both_executables(self):
        markers = (
            b"-uiTesting", b"-uiTestingRestoresWindows", b"-manualTesting",
            b"-performanceFixture", b"-performanceStrokes",
            b"-fakeMusicDenied", b"-fakeMusicNoSubscription",
            b"MuralUITests", b"MuralManualTests", b"MuralPerformanceTests",
            b"XCTestConfigurationFilePath", b"PerformanceBoardFixture",
            b"MuralPerformanceTests pid=", b"MuralPerformanceTests pid=123 items=2000", b"FakeMusic", b"FakeWeather",
            b"FixtureLinkPreviewFetcher", b"FixtureMusicArtworkFetcher",
            b"PreviewBackdrop", b"MusicCardSamples", b"MusicPreviewData", b"WelcomePreview",
        )
        for bundle in (self.app, self.helper):
            with self.subTest(bundle=bundle.name):
                executable = bundle / "Contents/MacOS" / bundle.stem
                executable.write_bytes(b"\0".join((b"", *markers, b"")))
                result = self.run_verifier()
                self.assertNotEqual(result.returncode, 0)
                for marker in markers:
                    self.assertIn(
                        f"{bundle.name}: marcador de teste ou desempenho presente no executável ({marker.decode()})",
                        result.stderr,
                    )
                executable.write_bytes(b"fixture executable")

    def test_rejects_swift_fixture_symbol_without_separate_type_name(self):
        executable = self.helper / "Contents/MacOS" / self.helper.stem
        executable.write_bytes(b"\0_$s8MuralKit23PerformanceBoardFixtureON\0_$s5Mural12FakeCalendarCN\0")
        result = self.run_verifier()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(
            "Editor.app: marcador de teste ou desempenho presente no executável (PerformanceBoardFixture)",
            result.stderr,
        )

        self.assertIn("executável (FakeCalendar)", result.stderr)

    def test_accepts_test_marker_names_used_only_in_paths(self):
        for bundle in (self.app, self.helper):
            executable = bundle / "Contents/MacOS" / bundle.stem
            executable.write_bytes(
                b"\0/Volumes/Build -uiTesting Release/MuralPerformanceTests/PerformanceBoardFixture.swift"
                b"\0.build/MuralUITests/XCTestConfigurationFilePath"
                b"\0/tmp/_$s8MuralKit23PerformanceBoardFixtureON.swift\0"
            )
        directory = self.root / "MuralManualTests-XCTestConfigurationFilePath"
        directory.mkdir()
        moved_app = self.app.rename(directory / "PerformanceBoardFixture.app")
        result = self.run_verifier(moved_app)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_rejects_private_apple_identifiers_in_both_executables(self):
        markers = (b"x-apple-reminderkit://", b"com.apple.Notes.SharingExtension", b"x-apple.systempreferences:")
        for bundle in (self.app, self.helper):
            for marker in markers:
                with self.subTest(bundle=bundle.name, marker=marker):
                    executable = bundle / "Contents/MacOS" / bundle.stem
                    executable.write_bytes(b"prefix " + marker + b" suffix")
                    result = self.run_verifier()
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn(
                        f"{bundle.name}: identificador interno da Apple presente no executável ({marker.decode()})",
                        result.stderr,
                    )
                    executable.write_bytes(b"fixture executable")

    def test_rejects_bundle_without_executable_to_check(self):
        (self.helper / "Contents/MacOS" / self.helper.stem).unlink()
        result = self.run_verifier()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Editor.app: executável não encontrado", result.stderr)

    def test_rejects_untrusted_app_and_helper_despite_matching_certificate_names(self):
        for bundle in (self.app, self.helper):
            with self.subTest(bundle=bundle.name):
                marker = bundle / "Contents/Resources/test-untrusted"
                marker.touch()
                result = self.run_verifier()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("não foi emitida pela Apple", result.stderr)
                marker.unlink()

    def test_accepts_app_store_installer_certificate_for_pkg(self):
        package = self.write_package("3rd Party Mac Developer Installer: Fixture (33FPG9442W)")
        result = self.run_verifier(package)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(self.package_expanded.exists())

    def test_accepts_documented_team_id_installer_name(self):
        package = self.write_package("3rd Party Mac Developer Installer: 33FPG9442W")
        result = self.run_verifier(package)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(self.package_expanded.exists())

    def test_rejects_developer_id_installer_before_expanding_pkg(self):
        package = self.write_package("Developer ID Installer: Fixture (33FPG9442W)")
        result = self.run_verifier(package)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("3rd Party Mac Developer Installer", result.stderr)
        self.assertFalse(self.package_expanded.exists())

    def test_rejects_installer_certificate_for_another_team(self):
        package = self.write_package("3rd Party Mac Developer Installer: Fixture (OTHER)")
        result = self.run_verifier(package)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("TeamIdentifier do certificado instalador", result.stderr)
        self.assertFalse(self.package_expanded.exists())

    def test_rejects_team_id_only_inside_organization_name(self):
        package = self.write_package("3rd Party Mac Developer Installer: Empresa 33FPG9442W (OUTRATEAM)")
        result = self.run_verifier(package)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("TeamIdentifier do certificado instalador", result.stderr)
        self.assertFalse(self.package_expanded.exists())

    def test_rejects_invalid_helper_identity_signature_or_runtime(self):
        mutations = (
            ("team", distribution_signature("com.joaocosta.Mural.Editor", team="OTHER"), "TeamIdentifier"),
            ("identifier", distribution_signature("com.joaocosta.Mural.Wrong"), "Identifier da assinatura"),
            ("distribution", "Authority=Apple Development: Fixture\nTeamIdentifier=33FPG9442W\nCodeDirectory v=20500 size=1234 flags=0x10000(runtime) hashes=32+7 location=embedded\n", "assinatura de distribuição"),
            ("runtime", distribution_signature("com.joaocosta.Mural.Editor", runtime=False), "Hardened Runtime"),
        )
        for name, signature, message in mutations:
            with self.subTest(name=name):
                (self.helper_resources / "test-signature.txt").write_text(signature)
                result = self.run_verifier()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(message, result.stderr)
                (self.helper_resources / "test-signature.txt").write_text(
                    distribution_signature("com.joaocosta.Mural.Editor")
                )

    def test_rejects_wrong_helper_bundle_id(self):
        info_path = self.helper / "Contents/Info.plist"
        info = plistlib.loads(info_path.read_bytes())
        info["CFBundleIdentifier"] = "com.joaocosta.Mural.Other"
        write_plist(info_path, info)
        result = self.run_verifier()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Bundle ID deveria ser com.joaocosta.Mural.Editor", result.stderr)

    def test_rejects_duplicate_helpers(self):
        shutil.copytree(self.helper, self.app / "Contents/Helpers/EditorCopy.app")
        result = self.run_verifier()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("exatamente um auxiliar", result.stderr)

    def test_requires_write_access_for_both_and_bookmarks_for_app(self):
        writable = "com.apple.security.files.user-selected.read-write"
        bookmarks = "com.apple.security.files.bookmarks.app-scope"
        cases = ((self.app, writable), (self.helper, writable), (self.app, bookmarks))
        for bundle, key in cases:
            path = bundle / "Contents/Resources/test-entitlements.plist"
            original = plistlib.loads(path.read_bytes())
            for value in (None, False, "true", 1):
                with self.subTest(bundle=bundle.name, key=key, value=value):
                    entitlements = {**original, key: value}
                    if value is None:
                        entitlements.pop(key)
                    write_plist(path, entitlements)
                    result = self.run_verifier()
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn(key, result.stderr)
            write_plist(path, original)

    def test_limits_scripting_targets_to_shortcuts_in_app(self):
        key = "com.apple.security.scripting-targets"
        expected = {"com.apple.shortcuts.events": ["com.apple.shortcuts.run"]}
        for bundle, value in (
            (self.app, {}),
            (self.app, {"com.apple.shortcuts.events": "com.apple.shortcuts.run"}),
            (self.app, {"com.apple.shortcuts.events": ["com.apple.shortcuts.run", "com.apple.shortcuts.edit"]}),
            (self.app, {**expected, "com.apple.finder": ["com.apple.finder.read"]}),
            (self.helper, expected),
        ):
            with self.subTest(bundle=bundle.name, value=value):
                path = bundle / "Contents/Resources/test-entitlements.plist"
                original = plistlib.loads(path.read_bytes())
                write_plist(path, {**original, key: value})
                result = self.run_verifier()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(f"{bundle.name}:", result.stderr)
                self.assertIn(key, result.stderr)
                write_plist(path, original)

    def test_rejects_failed_entitlements_extraction_even_with_valid_output(self):
        (self.helper_resources / "test-entitlements-error").touch()
        result = self.run_verifier()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Editor.app: falha ao extrair entitlements da assinatura", result.stderr)

    def test_requires_valid_version_build_in_both_bundles_and_music_usage_only_in_app(self):
        originals = {
            bundle: plistlib.loads((bundle / "Contents/Info.plist").read_bytes())
            for bundle in (self.app, self.helper)
        }
        for key, invalid_values in (
            ("CFBundleShortVersionString", (None, 3, "", "3.0", "3.0.0-beta", "٣.0.0")),
            ("CFBundleVersion", (None, 35, "", "35.1.0.0", "35rc1", "35\n")),
        ):
            for value in invalid_values:
                with self.subTest(key=key, value=value):
                    for bundle, original in originals.items():
                        info = {**original, key: value}
                        if value is None:
                            info.pop(key)
                        write_plist(bundle / "Contents/Info.plist", info)
                    result = self.run_verifier()
                    self.assertNotEqual(result.returncode, 0)
                    for bundle in originals:
                        self.assertRegex(result.stderr, rf"{bundle.name}:[^\n]*{key}")
        for bundle, original in originals.items():
            write_plist(bundle / "Contents/Info.plist", original)
        # O auxiliar não usa MusicKit desde 24/12: deve passar sem NSAppleMusicUsageDescription, enquanto o app ainda exige.
        self.assertNotIn("NSAppleMusicUsageDescription", originals[self.helper])
        self.assertEqual(self.run_verifier().returncode, 0)
        for value in (None, True, "", "  \t"):
            with self.subTest(key="NSAppleMusicUsageDescription", value=value):
                info = {**originals[self.app], "NSAppleMusicUsageDescription": value}
                if value is None:
                    info.pop("NSAppleMusicUsageDescription")
                write_plist(self.app / "Contents/Info.plist", info)
                result = self.run_verifier()
                self.assertNotEqual(result.returncode, 0)
                self.assertRegex(result.stderr, r"Buvard\.app:[^\n]*NSAppleMusicUsageDescription")
                self.assertNotIn("Editor.app: NSAppleMusicUsageDescription", result.stderr)

    def test_accepts_matching_dotted_builds_and_rejects_version_mismatches(self):
        paths = [bundle / "Contents/Info.plist" for bundle in (self.app, self.helper, *(self.app / "Contents/PlugIns").iterdir())]
        infos = {path: plistlib.loads(path.read_bytes()) for path in paths}
        helper_path = self.helper / "Contents/Info.plist"
        helper_info = infos[helper_path]
        for build in ("31.1", "31.1.2"):
            with self.subTest(build=build):
                for path, info in infos.items():
                    write_plist(path, {**info, "CFBundleVersion": build})
                result = self.run_verifier()
                self.assertEqual(result.returncode, 0, result.stderr)

        write_plist(helper_path, {**helper_info, "CFBundleShortVersionString": "2.1.7"})
        result = self.run_verifier()
        self.assertNotEqual(result.returncode, 0)
        for key in ("CFBundleShortVersionString", "CFBundleVersion"):
            self.assertRegex(result.stderr, rf"Editor.app: {key} [^\n]*diferente do app")

    def test_rejects_forbidden_entitlements_in_app_and_helper(self):
        for bundle, key in (
            (self.app, "com.apple.security.get-task-allow"),
            (self.helper, "com.apple.security.cs.allow-jit"),
            (self.helper, "com.apple.security.network.client"),
            (self.helper, "com.apple.security.network.server"),
            (self.helper, "com.apple.security.temporary-exception.files.home-relative-path.read-write"),
        ):
            with self.subTest(bundle=bundle.name, key=key):
                path = bundle / "Contents/Resources/test-entitlements.plist"
                entitlements = plistlib.loads(path.read_bytes())
                entitlements[key] = True
                write_plist(path, entitlements)
                result = self.run_verifier()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(f"entitlement proibido em distribuição: {key}", result.stderr)
                entitlements.pop(key)
                write_plist(path, entitlements)

    def test_rejects_scalar_or_mixed_membership_entitlements(self):
        key = "com.apple.security.application-groups"
        for bundle in (self.app, self.helper):
            path = bundle / "Contents/Resources/test-entitlements.plist"
            entitlements = plistlib.loads(path.read_bytes())
            for value in (f"prefix{APP_GROUP}suffix", [APP_GROUP, 1]):
                with self.subTest(bundle=bundle.name, value=value):
                    write_plist(path, {**entitlements, key: value})
                    result = self.run_verifier()
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn(f"{key} deve ser uma lista de strings", result.stderr)
            write_plist(path, entitlements)

    def test_rejects_cloud_and_push_entitlements_regardless_of_value(self):
        cases = (
            ("com.apple.developer.icloud-container-environment", "Production"),
            ("com.apple.developer.icloud-services", ["CloudKit", "CloudDocuments"]),
            ("com.apple.developer.icloud-services", "CloudKit CloudDocuments"),
            ("com.apple.developer.icloud-container-identifiers", []),
            ("com.apple.developer.ubiquity-container-identifiers", ["iCloud.com.joaocosta.Mural"]),
            ("com.apple.developer.ubiquity-kvstore-identifier", ""),
            ("com.apple.developer.aps-environment", "production"),
            ("aps-environment", "development"),
            ("com.apple.developer.pushkit.unrestricted-voip", False),
        )
        for bundle in (self.app, self.helper):
            path = bundle / "Contents/Resources/test-entitlements.plist"
            entitlements = plistlib.loads(path.read_bytes())
            for key, value in cases:
                with self.subTest(bundle=bundle.name, key=key, value=value):
                    write_plist(path, {**entitlements, key: value})
                    result = self.run_verifier()
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn(f"{bundle.name}: entitlement proibido em distribuição: {key}", result.stderr)
            write_plist(path, entitlements)

    def test_rejects_cloud_info_keys_regardless_of_value(self):
        cases = (("CKSharingSupported", True), ("CKSharingSupported", False), ("CKSharingSupported", "YES"),
                 ("NSUbiquitousContainers", {"iCloud.com.joaocosta.Mural": {}}),
                 ("NSUbiquitousContainers", {}), ("NSUbiquitousContainers", "malformado"))
        for bundle in (self.app, self.helper):
            path = bundle / "Contents/Info.plist"
            info = plistlib.loads(path.read_bytes())
            for key, value in cases:
                with self.subTest(bundle=bundle.name, key=key, value=value):
                    write_plist(path, {**info, key: value})
                    result = self.run_verifier()
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn(f"{bundle.name}: chave proibida no Info.plist de distribuição: {key}", result.stderr)
            write_plist(path, info)

    def test_rejects_unreadable_and_non_dictionary_metadata(self):
        # Substitui uma chave de texto por um inteiro do mesmo tamanho no plist binário.
        binary = plistlib.dumps({"x": True}, fmt=plistlib.FMT_BINARY)
        non_string_key = binary.replace(b"\x51x", b"\x10\x01")
        self.assertEqual(plistlib.loads(non_string_key), {1: True})
        cases = ((b'<?xml version="1.0"?><plist><dict>', "ausente ou ilegível"),
                 (plistlib.dumps([]), "deve ser um dicionário"),
                 (non_string_key, "deve ser um dicionário com chaves de texto"))
        for bundle in (self.app, self.helper):
            for relative, name in (("Contents/Info.plist", "Info.plist"),
                                   ("Contents/Resources/test-entitlements.plist", "entitlements")):
                path = bundle / relative
                original = path.read_bytes()
                for data, error in cases:
                    with self.subTest(bundle=bundle.name, name=name, error=error):
                        path.write_bytes(data)
                        result = self.run_verifier()
                        self.assertNotEqual(result.returncode, 0)
                        self.assertIn(f"{bundle.name}: {name} {error}", result.stderr)
                        self.assertNotIn("Traceback", result.stderr)
                path.write_bytes(original)

    def test_requires_weatherkit_and_manifest_reasons_for_both_executables(self):
        app_entitlements_path = self.app_resources / "test-entitlements.plist"
        app_entitlements = plistlib.loads(app_entitlements_path.read_bytes())
        app_entitlements.pop("com.apple.developer.weatherkit")
        write_plist(app_entitlements_path, app_entitlements)
        result = self.run_verifier()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("com.apple.developer.weatherkit ausente", result.stderr)

        write_manifest(self.app_resources / "PrivacyInfo.xcprivacy", {})
        write_manifest(self.helper_resources / "PrivacyInfo.xcprivacy", {})
        result = self.run_verifier()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Buvard.app: PrivacyInfo.xcprivacy sem NSPrivacyAccessedAPICategorySystemBootTime: 35F9.1", result.stderr)
        self.assertIn("Editor.app: PrivacyInfo.xcprivacy sem NSPrivacyAccessedAPICategoryFileTimestamp", result.stderr)

    def test_rejects_permissive_or_malformed_ats_for_app_and_helper(self):
        original_info = {
            bundle: plistlib.loads((bundle / "Contents/Info.plist").read_bytes())
            for bundle in (self.app, self.helper)
        }
        cases = (
            (self.app, {"NSAllowsArbitraryLoads": True}, "política ATS do projeto"),
            (self.helper, {"NSAllowsArbitraryLoadsInWebContent": True}, "política ATS do projeto"),
            (self.app, {"NSExceptionDomains": {"api.example.com": {"NSExceptionAllowsInsecureHTTPLoads": True}}}, "HTTP inseguro"),
            (self.helper, {"NSExceptionDomains": {"api.example.com": {"NSExceptionMinimumTLSVersion": "TLSv1.1"}}}, "TLSv1.1"),
            (self.app, "not-a-dictionary", "NSAppTransportSecurity deve ser um dicionário"),
            (self.helper, {"NSExceptionDomains": "not-a-dictionary"}, "NSExceptionDomains deve ser um dicionário"),
            (self.app, {"UnknownATSKey": True}, "chave ATS desconhecida"),
            (self.helper, {"NSPinnedDomains": {"api.example.com": {}}}, "precisa de identidades de certificado"),
            (self.app, {"NSPinnedDomains": {"api.example.com": {"NSPinnedLeafIdentities": "invalid"}}}, "deve ser uma lista não vazia"),
            (self.helper, {"NSPinnedDomains": {"api.example.com": {"NSPinnedLeafIdentities": [{"SPKI-SHA256-BASE64": "bad"}]}}}, "identidade inválida"),
        )
        for bundle, ats, expected in cases:
            with self.subTest(bundle=bundle.name, ats=ats):
                info_path = bundle / "Contents/Info.plist"
                for candidate, baseline in original_info.items():
                    write_plist(candidate / "Contents/Info.plist", baseline)
                info = plistlib.loads(plistlib.dumps(original_info[bundle]))
                info["NSAppTransportSecurity"] = ats
                write_plist(info_path, info)
                result = self.run_verifier()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(expected, result.stderr)

    def test_accepts_secure_domain_specific_ats_exceptions(self):
        for bundle in (self.app, self.helper):
            info_path = bundle / "Contents/Info.plist"
            info = plistlib.loads(info_path.read_bytes())
            info["NSAppTransportSecurity"] = {
                "NSExceptionDomains": {
                    "api.example.com": {
                        "NSIncludesSubdomains": False,
                        "NSExceptionMinimumTLSVersion": "TLSv1.3",
                    },
                },
                "NSPinnedDomains": {
                    "api.example.com": {
                        "NSIncludesSubdomains": False,
                        "NSPinnedLeafIdentities": [{"SPKI-SHA256-BASE64": "A" * 43 + "="}],
                    },
                },
            }
            write_plist(info_path, info)
        result = self.run_verifier()
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_accepts_valid_extra_api_reasons_and_collection_declaration(self):
        manifest_path = self.app_resources / "PrivacyInfo.xcprivacy"
        manifest = plistlib.loads(manifest_path.read_bytes())
        manifest["NSPrivacyAccessedAPITypes"].append({
            "NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategoryActiveKeyboards",
            "NSPrivacyAccessedAPITypeReasons": ["54BD.1"],
        })
        manifest["NSPrivacyCollectedDataTypes"] = [
            collected_data_entry(data_type="NSPrivacyCollectedDataTypeEmailAddress"),
        ]
        write_plist(manifest_path, manifest)
        result = self.run_verifier()
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_rejects_tracking_domains_key_in_both_non_tracking_manifests(self):
        for resources in (self.app_resources, self.helper_resources):
            manifest_path = resources / "PrivacyInfo.xcprivacy"
            original = plistlib.loads(manifest_path.read_bytes())
            for domains in ([], ["tracker.example"]):
                with self.subTest(bundle=resources.parent.parent.name, domains=domains):
                    write_plist(manifest_path, {**original, "NSPrivacyTrackingDomains": domains})
                    result = self.run_verifier()
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn(
                        f"{resources.parent.parent.name}: NSPrivacyTrackingDomains deve ser omitida",
                        result.stderr,
                    )
            write_plist(manifest_path, original)

    def test_rejects_malformed_manifest_schema_and_invalid_api_reasons(self):
        manifest_path = self.app_resources / "PrivacyInfo.xcprivacy"
        original = manifest_path.read_bytes()

        def change(key, value):
            return lambda manifest: manifest.__setitem__(key, value) or manifest

        cases = (
            ("root", lambda _: [], "raiz de PrivacyInfo.xcprivacy deve ser um dicionário"),
            ("tracking type", change("NSPrivacyTracking", "false"), "NSPrivacyTracking deve ser booleano"),
            ("project tracking policy", change("NSPrivacyTracking", True), "política de privacidade do projeto exige NSPrivacyTracking=false"),
            ("domains type", change("NSPrivacyTrackingDomains", "tracker.example"), "NSPrivacyTrackingDomains deve ser uma lista"),
            ("collection type", change("NSPrivacyCollectedDataTypes", "contacts"), "NSPrivacyCollectedDataTypes deve ser uma lista"),
            ("collection entry", change("NSPrivacyCollectedDataTypes", [{}]), "exatamente as quatro chaves oficiais"),
            ("invalid collected data type", change("NSPrivacyCollectedDataTypes", [collected_data_entry(data_type="INVALID_TYPE")]), "NSPrivacyCollectedDataType desconhecido"),
            ("invalid collection purpose", change("NSPrivacyCollectedDataTypes", [collected_data_entry(purpose="INVALID_PURPOSE")]), "finalidade inválida ou desconhecida"),
            ("item tracking with global false", change("NSPrivacyCollectedDataTypes", [collected_data_entry(tracking=True)]), "inconsistente com NSPrivacyTracking=false"),
            ("API extra key", lambda m: m["NSPrivacyAccessedAPITypes"][0].update({"Extra": True}) or m, "exatamente as duas chaves oficiais"),
            ("unknown category", lambda m: m["NSPrivacyAccessedAPITypes"].append({"NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategoryUnknown", "NSPrivacyAccessedAPITypeReasons": ["CA92.1"]}) or m, "categoria de API desconhecida"),
            ("reason/category mismatch", lambda m: next(e for e in m["NSPrivacyAccessedAPITypes"] if e["NSPrivacyAccessedAPIType"].endswith("FileTimestamp" )).__setitem__("NSPrivacyAccessedAPITypeReasons", ["35F9.1"]) or m, "motivo não aprovado para NSPrivacyAccessedAPICategoryFileTimestamp"),
        )
        for name, mutate, expected in cases:
            with self.subTest(name=name):
                manifest = plistlib.loads(original)
                write_plist(manifest_path, mutate(manifest))
                result = self.run_verifier()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(expected, result.stderr)
        write_plist(manifest_path, plistlib.loads(original))

    def test_requires_both_quick_look_extensions_read_only_and_without_network(self):
        extension = self.app / "Contents/PlugIns/MuralPreview.appex"
        entitlements_path = extension / "Contents/Resources/test-entitlements.plist"
        original = plistlib.loads(entitlements_path.read_bytes())
        for change, expected in (
            ({"com.apple.security.network.client": True}, "não pode ter com.apple.security.network.client"),
            ({"com.apple.security.files.user-selected.read-write": True}, "não pode ter com.apple.security.files.user-selected.read-write"),
            ({"com.apple.security.app-sandbox": False}, "MuralPreview.appex: App Sandbox desligada"),
        ):
            with self.subTest(change=change):
                write_plist(entitlements_path, {**original, **change})
                result = self.run_verifier()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(expected, result.stderr)
        write_plist(entitlements_path, original)

        info_path = extension / "Contents/Info.plist"
        info = plistlib.loads(info_path.read_bytes())
        write_plist(info_path, {**info, "CFBundleVersion": "30"})
        result = self.run_verifier()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("MuralPreview.appex: CFBundleVersion 30 diferente do app (31)", result.stderr)

        shutil.rmtree(extension)
        result = self.run_verifier()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Falta a extensão do Quick Look: MuralPreview.appex", result.stderr)

    def test_allows_resource_bundle_and_rejects_unverified_executable_code(self):
        resource_bundle = self.app_resources / "Theme.bundle"
        write_plist(resource_bundle / "Info.plist", {"CFBundleIdentifier": "com.joaocosta.Mural.Theme"})
        result = self.run_verifier()
        self.assertEqual(result.returncode, 0, result.stderr)

        empty_framework = self.app / "Contents/Frameworks/Empty.framework"
        empty_framework.mkdir(parents=True)
        result = self.run_verifier()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Código embutido sem política de verificação", result.stderr)
        shutil.rmtree(empty_framework.parent)

        empty_app = self.app / "Contents/PlugIns/Empty.app"
        empty_app.mkdir(parents=True)
        result = self.run_verifier()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Código embutido sem política de verificação", result.stderr)
        shutil.rmtree(empty_app)

        write_plist(resource_bundle / "Info.plist", {"CFBundleExecutable": "Theme"})
        (resource_bundle / "Contents/MacOS").mkdir(parents=True)
        (resource_bundle / "Contents/MacOS/Theme").write_bytes(b"fixture executable")
        result = self.run_verifier()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Código embutido sem política de verificação", result.stderr)
        shutil.rmtree(resource_bundle)

        extension = self.app / "Contents/PlugIns/Fixture.appex"
        write_plist(extension / "Contents/Info.plist", {"CFBundleExecutable": "Fixture"})
        (extension / "Contents/MacOS").mkdir(parents=True)
        (extension / "Contents/MacOS/Fixture").write_bytes(b"fixture executable")
        result = self.run_verifier()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Código embutido sem política de verificação", result.stderr)
        shutil.rmtree(extension)

        framework = self.app / "Contents/Frameworks/Fixture.framework/Versions/A"
        write_plist(framework / "Resources/Info.plist", {"CFBundleExecutable": "Fixture"})
        (framework / "Fixture").write_bytes(b"fixture executable")
        result = self.run_verifier()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Código embutido sem política de verificação", result.stderr)
        shutil.rmtree(framework.parents[2])

        library = self.app / "Contents/Frameworks/Fixture.dylib"
        library.parent.mkdir(parents=True)
        library.write_bytes(b"fixture library")
        result = self.run_verifier()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Biblioteca dinâmica sem política de verificação", result.stderr)


if __name__ == "__main__":
    unittest.main()
