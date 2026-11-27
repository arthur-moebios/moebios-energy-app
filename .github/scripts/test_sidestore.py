from __future__ import annotations

import io
import json
import plistlib
import struct
import sys
import tarfile
import tempfile
import unittest
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import sidestore


def make_ipa(
    version: str,
    build: str,
    permission: bool = False,
    bundle_identifier: str = sidestore.BUNDLE_IDENTIFIER,
    display_name: str = sidestore.APP_NAME,
) -> bytes:
    info = {
        "CFBundleIdentifier": bundle_identifier,
        "CFBundleDisplayName": display_name,
        "CFBundleShortVersionString": version,
        "CFBundleVersion": build,
        "MinimumOSVersion": "15.0",
    }
    if permission:
        info["NSCameraUsageDescription"] = "Acesso à câmera para anexos."
    output = io.BytesIO()
    with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        archive.writestr("Payload/Runner.app/Info.plist", plistlib.dumps(info))
        if permission:
            archive.writestr(
                "Payload/Runner.app/Runner.entitlements",
                plistlib.dumps({"com.apple.developer.networking.wifi-info": True}),
            )
    return output.getvalue()


def make_icon() -> bytes:
    return b"\x89PNG\r\n\x1a\n" + b"\x00\x00\x00\rIHDR" + struct.pack(">IIBBBBB", 512, 512, 8, 6, 0, 0, 0)


def make_android_apk() -> bytes:
    output = io.BytesIO()
    with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        archive.writestr("AndroidManifest.xml", b"Android manifest fixture")
        archive.writestr("classes.dex", b"dex fixture")
    return output.getvalue()


def make_android_bundle(
    apk: bytes,
    version: str,
    build_version: str,
    application_id: str = "com.moebiosenergy.mobile",
) -> bytes:
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        apk_path = root / "app.apk"
        archive_path = root / "android-deploy.tar"
        apk_path.write_bytes(apk)
        sidestore.package_android_release(
            apk_path,
            archive_path,
            application_id,
            version,
            build_version,
        )
        return archive_path.read_bytes()


def make_bundle(
    ipa: bytes,
    version: str,
    build: str,
    icon: bytes,
    app_metadata: dict[str, str] | None = None,
) -> bytes:
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        ipa_path = root / "app.ipa"
        icon_path = root / "icon.png"
        archive_path = root / "deploy.tar"
        ipa_path.write_bytes(ipa)
        icon_path.write_bytes(icon)
        sidestore.package_release(
            ipa_path,
            icon_path,
            archive_path,
            expected_version=version,
            release_notes=f"Versão {version}.",
            **(app_metadata or {}),
        )
        return archive_path.read_bytes()


class SideStorePackageTest(unittest.TestCase):
    def test_android_package_records_real_artifact_size_and_download_urls(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            apk_path = root / "app.apk"
            apk_path.write_bytes(make_android_apk())

            metadata = sidestore.package_android_release(
                apk_path,
                root / "android-deploy.tar",
                "com.moebiosenergy.mobile",
                "1.0.1",
                "102",
            )

            self.assertEqual(metadata["size"], apk_path.stat().st_size)
            self.assertEqual(
                metadata["downloadURL"],
                "https://app.moebiosenergy.com.br/sidestore/apps/android/"
                "com.moebiosenergy.mobile/1.0.1/102.apk",
            )
            self.assertEqual(
                metadata["latestURL"],
                "https://app.moebiosenergy.com.br/sidestore/apps/android/"
                "com.moebiosenergy.mobile/latest.apk",
            )

    def test_android_receiver_publishes_versioned_and_latest_apk_atomically(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            apk = make_android_apk()
            bundle = make_android_bundle(apk, "1.0.0", "101")

            result = sidestore.receive_archive(io.BytesIO(bundle), root)

            self.assertIn("Published Android 1.0.0 (101)", result)
            versioned_apk = root / "apps/android/com.moebiosenergy.mobile/1.0.0/101.apk"
            latest_apk = root / "apps/android/com.moebiosenergy.mobile/latest.apk"
            latest_metadata = root / "apps/android/com.moebiosenergy.mobile/latest.json"
            self.assertEqual(versioned_apk.read_bytes(), apk)
            self.assertEqual(latest_apk.read_bytes(), apk)
            self.assertEqual(json.loads(latest_metadata.read_text())["sha256"], sidestore.hashlib.sha256(apk).hexdigest())
            self.assertFalse((root / "source.json").exists())

    def test_android_receiver_is_idempotent_and_rejects_old_or_changed_builds(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            first_apk = make_android_apk()
            first_bundle = make_android_bundle(first_apk, "1.0.1", "105")
            sidestore.receive_archive(io.BytesIO(first_bundle), root)
            self.assertIn("already published", sidestore.receive_archive(io.BytesIO(first_bundle), root))

            older_bundle = make_android_bundle(first_apk, "1.0.0", "104")
            with self.assertRaisesRegex(sidestore.SideStoreError, "out-of-order"):
                sidestore.receive_archive(io.BytesIO(older_bundle), root)

            changed_apk = make_android_apk() + b"different"
            changed_bundle = make_android_bundle(changed_apk, "1.0.1", "105")
            with self.assertRaisesRegex(sidestore.SideStoreError, "different APK bytes"):
                sidestore.receive_archive(io.BytesIO(changed_bundle), root)

    def test_android_package_rejects_paths_and_non_apk_files(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            apk_path = root / "app.apk"
            apk_path.write_bytes(b"not an APK")

            with self.assertRaisesRegex(sidestore.SideStoreError, "valid APK archive"):
                sidestore.package_android_release(
                    apk_path,
                    root / "android-deploy.tar",
                    "com.moebiosenergy.mobile",
                    "1.0.0",
                    "101",
                )

            with self.assertRaisesRegex(sidestore.SideStoreError, "application ID"):
                sidestore.package_android_release(
                    apk_path,
                    root / "android-deploy.tar",
                    "../outside",
                    "1.0.0",
                    "101",
                )

    def test_ipa_metadata_is_taken_from_info_plist_and_permissions(self) -> None:
        metadata = sidestore.inspect_ipa(make_ipa("1.2.3", "987", permission=True))

        self.assertEqual(metadata["bundleIdentifier"], "com.moebiosenergy.mobile")
        self.assertEqual(metadata["version"], "1.2.3")
        self.assertEqual(metadata["buildVersion"], "987")
        self.assertEqual(metadata["minOSVersion"], "15.0")
        self.assertEqual(metadata["appPermissions"]["entitlements"], [
            "com.apple.developer.networking.wifi-info",
        ])
        self.assertEqual(metadata["appPermissions"]["privacy"], {
            "NSCameraUsageDescription": "Acesso à câmera para anexos.",
        })

    def test_package_rejects_a_version_that_does_not_match_the_ipa(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            ipa_path = root / "app.ipa"
            icon_path = root / "icon.png"
            ipa_path.write_bytes(make_ipa("1.0.0", "1"))
            icon_path.write_bytes(make_icon())

            with self.assertRaisesRegex(sidestore.SideStoreError, "does not match"):
                sidestore.package_release(ipa_path, icon_path, root / "deploy.tar", "1.0.1", "Notas")

    def test_receiver_publishes_ipa_before_source_and_keeps_history(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            icon = make_icon()
            first_ipa = make_ipa("1.0.0", "100", permission=True)
            first_result = sidestore.receive_archive(
                io.BytesIO(make_bundle(first_ipa, "1.0.0", "100", icon)), root
            )
            self.assertIn("Published 1.0.0 (100)", first_result)

            source_path = root / "source.json"
            source = json.loads(source_path.read_text())
            first_version = source["apps"][0]["versions"][0]
            ipa_path = root / "apps/com.moebiosenergy.mobile/1.0.0/100.ipa"
            self.assertTrue(ipa_path.is_file())
            self.assertEqual(first_version["size"], len(first_ipa))
            self.assertEqual(first_version["sha256"], sidestore.hashlib.sha256(first_ipa).hexdigest())
            self.assertEqual(source["apps"][0]["appPermissions"]["privacy"]["NSCameraUsageDescription"], "Acesso à câmera para anexos.")

            second_ipa = make_ipa("1.0.1", "101", permission=True)
            sidestore.receive_archive(
                io.BytesIO(make_bundle(second_ipa, "1.0.1", "101", icon)), root
            )
            updated_source = json.loads(source_path.read_text())
            versions = updated_source["apps"][0]["versions"]
            self.assertEqual([(v["version"], v["buildVersion"]) for v in versions], [
                ("1.0.1", "101"),
                ("1.0.0", "100"),
            ])
            self.assertTrue((root / "apps/com.moebiosenergy.mobile/1.0.0/100.ipa").is_file())
            self.assertTrue((root / "apps/com.moebiosenergy.mobile/1.0.1/101.ipa").is_file())

    def test_receiver_rejects_out_of_order_publication_and_accepts_idempotent_retry(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            icon = make_icon()
            ipa = make_ipa("1.0.1", "101")
            bundle = make_bundle(ipa, "1.0.1", "101", icon)
            sidestore.receive_archive(io.BytesIO(bundle), root)
            self.assertIn("Already published", sidestore.receive_archive(io.BytesIO(bundle), root))

            old_ipa = make_ipa("1.0.0", "100")
            with self.assertRaisesRegex(sidestore.SideStoreError, "out-of-order"):
                sidestore.receive_archive(
                    io.BytesIO(make_bundle(old_ipa, "1.0.0", "100", icon)), root
                )

    def test_side_store_source_contains_no_marketplace_only_fields(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            sidestore.receive_archive(
                io.BytesIO(make_bundle(make_ipa("1.0.0", "100"), "1.0.0", "100", make_icon())),
                root,
            )
            source = json.loads((root / "source.json").read_text())
            app = source["apps"][0]
            self.assertEqual(source["identifier"], sidestore.SOURCE_IDENTIFIER)
            self.assertNotIn("marketplaceID", app)
            self.assertNotIn("Build", app)
            self.assertEqual(app["versions"][0]["downloadURL"],
                "https://app.moebiosenergy.com.br/sidestore/apps/com.moebiosenergy.mobile/1.0.0/100.ipa")

    def test_receiver_adds_other_apps_without_replacing_existing_app_history(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            icon = make_icon()
            first_ipa = make_ipa("1.0.0", "100")
            sidestore.receive_archive(
                io.BytesIO(make_bundle(first_ipa, "1.0.0", "100", icon)), root
            )

            other_bundle_identifier = "com.moebiosenergy.companion"
            other_ipa = make_ipa(
                "0.8.0",
                "1",
                bundle_identifier=other_bundle_identifier,
                display_name="Moebios Companion",
            )
            sidestore.receive_archive(
                io.BytesIO(
                    make_bundle(
                        other_ipa,
                        "0.8.0",
                        "1",
                        icon,
                        {
                            "developer_name": "Moebios Energy",
                            "app_subtitle": "Integrações de campo.",
                            "app_description": "Aplicativo de apoio para os dispositivos Moebios.",
                        },
                    )
                ),
                root,
            )

            source = json.loads((root / "source.json").read_text())
            apps = {app["bundleIdentifier"]: app for app in source["apps"]}
            self.assertEqual(set(apps), {
                sidestore.BUNDLE_IDENTIFIER,
                other_bundle_identifier,
            })
            self.assertEqual(apps[sidestore.BUNDLE_IDENTIFIER]["versions"][0]["version"], "1.0.0")
            self.assertEqual(apps[other_bundle_identifier]["versions"][0]["buildVersion"], "1")
            self.assertEqual(apps[other_bundle_identifier]["name"], "Moebios Companion")
            self.assertTrue(
                (root / "apps/com.moebiosenergy.companion/0.8.0/1.ipa").is_file()
            )
            self.assertTrue(
                (root / "icons/com.moebiosenergy.companion/0.8.0/1.png").is_file()
            )

    def test_unknown_app_requires_explicit_presentation_metadata(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            ipa_path = root / "app.ipa"
            icon_path = root / "icon.png"
            ipa_path.write_bytes(
                make_ipa(
                    "1.0.0",
                    "1",
                    bundle_identifier="com.moebiosenergy.other",
                    display_name="Another App",
                )
            )
            icon_path.write_bytes(make_icon())

            with self.assertRaisesRegex(sidestore.SideStoreError, "developerName"):
                sidestore.package_release(
                    ipa_path,
                    icon_path,
                    root / "deploy.tar",
                    "1.0.0",
                    "Notas",
                )


if __name__ == "__main__":
    unittest.main()
