#!/usr/bin/env bash
# Produce a disposable debug-only Agysha tree from committed sources.
set -euo pipefail
source_root="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"
dest="${1:?Specify a new, nonexistent test directory outside the checkout}"
command -v python3 >/dev/null
dest="$(python3 - "$dest" "$source_root" <<'PY'
from pathlib import Path
import sys
dest = Path(sys.argv[1]).absolute()
root = Path(sys.argv[2]).resolve()
if dest.exists() or dest.is_symlink() or dest.resolve().is_relative_to(root):
    raise SystemExit("Use a fresh destination outside the checkout")
print(dest.resolve())
PY
)"
mkdir -- "$dest"
# Archive only committed tracked files. No user login data, local properties,
# signing keys, uncommitted changes, .git directory or credentials are copied.
git -C "$source_root" archive --format=tar HEAD | tar -xf - -C "$dest"
python3 - "$dest" <<'PY'
from pathlib import Path
import shutil
import sys
import xml.etree.ElementTree as ET

root = Path(sys.argv[1])
def replace_once(path, old, new):
    text = path.read_text()
    if text.count(old) != 1:
        raise SystemExit(f"Unexpected base source: {path.name}")
    path.write_text(text.replace(old, new, 1))

# This is a throwaway copy; the tracked production pubspec is never edited.
replace_once(root / "pubspec.yaml", "  http: ^1.2.0",
    "  http: ^1.2.0\n  web3auth_flutter: 8.1.0\n  web3dart: 3.0.3")
shutil.copyfile(root / "tool/wallet_devnet/pubspec.devnet.lock",
               root / "pubspec.lock")
shutil.copyfile(root / "tool/wallet_devnet/wallet_devnet_session.dart.in",
               root / "lib/services/wallet_devnet_session.dart")

replace_once(root / "android/build.gradle.kts", "        mavenCentral()",
    '        mavenCentral()\n        maven { url = uri("https://jitpack.io") }')
# web3auth_flutter 8.1.0 uses the legacy kotlin-android plugin. AGP 9
# supports the official opt-out flag; use it ONLY in this staged copy.
replace_once(root / "android/gradle.properties",
    "android.builtInKotlin=true", "android.builtInKotlin=false")
gradle = root / "android/app/build.gradle.kts"
replace_once(gradle, '    id("com.android.application")',
    '    id("com.android.application")\n    id("org.jetbrains.kotlin.android")')
replace_once(gradle, 'applicationId = "com.wetcorp.agysha"',
    'applicationId = "com.wetcorp.agysha.walletdevnet"')
replace_once(gradle, "minSdk = flutter.minSdkVersion", "minSdk = 26")
replace_once(gradle,
    'val selfUpdate = providers.gradleProperty("dart-defines").orNull.orEmpty()\n'
    '    .split(",").none { String(Base64.getDecoder().decode(it)) == "AGYSHA_NO_SELF_UPDATE=true" }',
    "val selfUpdate = false")
# No accidental signed release. The staged Dart adapter additionally checks kDebugMode.
replace_once(gradle, "flutter {\n    source = \"../..\"\n}",
    'androidComponents {\n    beforeVariants(selector().withBuildType("release")) { it.enable = false }\n}\n\nflutter {\n    source = "../.."\n}')
# Never connect to a real-ruble API even if a flag is mistakenly given.
replace_once(root / "lib/services/wallet_api_service.dart",
    "String.fromEnvironment('AGYSHA_WALLET_API_URL');", "'';")

# Remove the accessibility service from the staged manifest: it must not
# capture a Google/MetaMask sign-in screen. Change package ID and app label.
ns = "http://schemas.android.com/apk/res/android"
tools_ns = "http://schemas.android.com/tools"
ET.register_namespace("android", ns)
ET.register_namespace("tools", tools_ns)
a = lambda name: f"{{{ns}}}{name}"
manifest = root / "android/app/src/main/AndroidManifest.xml"
tree = ET.parse(manifest)
node = tree.getroot()
app = node.find("application")
if app is None:
    raise SystemExit("Application missing")
app.set(a("label"), "Agysha Devnet")
app.set(a("allowBackup"), "false")
services = [s for s in app.findall("service")
            if s.attrib.get(a("name")) == ".ScreenReaderService"]
if len(services) != 1:
    raise SystemExit("Screen reader declaration changed; inspect first")
app.remove(services[0])
activity = app.find("activity")
if activity is None or activity.attrib.get(a("name")) != ".MainActivity":
    raise SystemExit("Main activity changed")
ET.SubElement(activity, "meta-data", {
    a("name"): "flutter_deeplinking_enabled", a("value"): "false",
})
intent_filter = ET.SubElement(activity, "intent-filter")
ET.SubElement(intent_filter, "action", {a("name"): "android.intent.action.VIEW"})
for category in ("android.intent.category.DEFAULT", "android.intent.category.BROWSABLE"):
    ET.SubElement(intent_filter, "category", {a("name"): category})
ET.SubElement(intent_filter, "data", {
    a("scheme"): "w3a", a("host"): "com.wetcorp.agysha.walletdevnet",
})
ET.indent(tree, space="    ")
tree.write(manifest, encoding="utf-8", xml_declaration=True)

# The official SDK receives the callback through super.onNewIntent first.
# Do not leave its potentially sensitive URI in Activity.intent or forward it
# into existing Ada/notification/launch routing. No pending login on cold start.
activity_source = root / "android/app/src/main/kotlin/com/wetcorp/agysha/MainActivity.kt"
replace_once(activity_source, "    override fun onCreate(savedInstanceState: Bundle?) {\n        super.onCreate(savedInstanceState)",
    '    private fun isDevnetCallback(intent: Intent?): Boolean = '
    'intent?.data?.let { it.scheme == "w3a" && it.host == "com.wetcorp.agysha.walletdevnet" } == true\n\n'
    '    override fun onCreate(savedInstanceState: Bundle?) {\n'
    '        if (isDevnetCallback(intent)) intent.data = null\n'
    '        super.onCreate(savedInstanceState)')
replace_once(activity_source, "    override fun onNewIntent(intent: Intent) {\n        super.onNewIntent(intent)\n        setIntent(intent)",
    '    override fun onNewIntent(intent: Intent) {\n'
    '        val devnetCallback = isDevnetCallback(intent)\n'
    '        super.onNewIntent(intent)\n'
    '        if (devnetCallback) {\n'
    '            intent.data = null\n'
    '            setIntent(intent)\n'
    '            return\n'
    '        }\n'
    '        setIntent(intent)')
PY
printf 'Prepared isolated debug-only Agysha Devnet tree: %s\n' "$dest"

