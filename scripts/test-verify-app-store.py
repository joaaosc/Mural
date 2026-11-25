#!/usr/bin/env python3
import os
import pathlib
import plistlib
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
        "NSPrivacyTrackingDomains": [],
    })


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
                "com.apple.security.personal-information.calendars": True,
                "com.apple.security.automation.apple-events": True,
                "com.apple.security.application-groups": [APP_GROUP],
                "com.apple.developer.aps-environment": "production",
                "com.apple.developer.icloud-container-environment": "Production",
                "com.apple.developer.icloud-services": ["CloudKit", "CloudDocuments"],
                "com.apple.developer.icloud-container-identifiers": ["iCloud.com.joaocosta.Mural"],
                "com.apple.developer.ubiquity-container-identifiers": ["iCloud.com.joaocosta.Mural"],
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
                "com.apple.security.network.client": True,
            },
            signature=distribution_signature("com.joaocosta.Mural.Editor"),
            reasons=HELPER_REASONS,
        )

    def tearDown(self):
        self.temporary.cleanup()

    def write_command(self, name, contents):
        command = self.bin / name
        command.write_text(textwrap.dedent(contents))
        command.chmod(0o755)

    def write_bundle(self, bundle, *, bundle_id, version, build, entitlements, signature, reasons):
        contents = bundle / "Contents"
        resources = contents / "Resources"
        write_plist(contents / "Info.plist", {
            "CFBundleIdentifier": bundle_id,
            "CFBundleShortVersionString": version,
            "CFBundleVersion": build,
            "NSRemindersFullAccessUsageDescription": "fixture",
            "NSAppleMusicUsageDescription": "fixture",
            "NSAppleEventsUsageDescription": "fixture",
            "NSCalendarsFullAccessUsageDescription": "fixture",
            "CKSharingSupported": True,
            "NSUbiquitousContainers": {
                "iCloud.com.joaocosta.Mural": {
                    "NSUbiquitousContainerIsDocumentScopePublic": True,
                    "NSUbiquitousContainerName": "Buvard",
                },
            },
        })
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

    def test_rejects_forbidden_entitlements_in_app_and_helper(self):
        for bundle, key in (
            (self.app, "com.apple.security.get-task-allow"),
            (self.helper, "com.apple.security.cs.allow-jit"),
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
        cases = (
            (self.app, "com.apple.security.application-groups", f"prefix{APP_GROUP}suffix"),
            (self.app, "com.apple.developer.icloud-services", "CloudKit CloudDocuments"),
            (self.app, "com.apple.developer.icloud-container-identifiers", "prefixiCloud.com.joaocosta.MuralSuffix"),
            (self.app, "com.apple.developer.ubiquity-container-identifiers", "prefixiCloud.com.joaocosta.MuralSuffix"),
            (self.helper, "com.apple.security.application-groups", f"prefix{APP_GROUP}suffix"),
            (self.app, "com.apple.developer.icloud-services", ["CloudKit", 1, "CloudDocuments"]),
        )
        for bundle, key, value in cases:
            with self.subTest(bundle=bundle.name, key=key, value=value):
                path = bundle / "Contents/Resources/test-entitlements.plist"
                entitlements = plistlib.loads(path.read_bytes())
                entitlements[key] = value
                write_plist(path, entitlements)
                result = self.run_verifier()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(f"{key} deve ser uma lista de strings", result.stderr)
                entitlements = plistlib.loads(path.read_bytes())
                if bundle == self.app:
                    correct = {
                        "com.apple.security.application-groups": [APP_GROUP],
                        "com.apple.developer.icloud-services": ["CloudKit", "CloudDocuments"],
                        "com.apple.developer.icloud-container-identifiers": ["iCloud.com.joaocosta.Mural"],
                        "com.apple.developer.ubiquity-container-identifiers": ["iCloud.com.joaocosta.Mural"],
                    }
                else:
                    correct = {"com.apple.security.application-groups": [APP_GROUP]}
                entitlements[key] = correct[key]
                write_plist(path, entitlements)

    def test_requires_production_icloud_environment(self):
        path = self.app_resources / "test-entitlements.plist"
        entitlements = plistlib.loads(path.read_bytes())
        for value in ("Development", None):
            with self.subTest(environment=value):
                if value is None:
                    entitlements.pop("com.apple.developer.icloud-container-environment", None)
                else:
                    entitlements["com.apple.developer.icloud-container-environment"] = value
                write_plist(path, entitlements)
                result = self.run_verifier()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('icloud-container-environment deveria ser "Production"', result.stderr)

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


if __name__ == "__main__":
    unittest.main()
