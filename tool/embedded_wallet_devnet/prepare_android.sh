#!/usr/bin/env bash
# Create a fresh disposable Android test app; never modify the production app.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
dest="${1:?Specify a new, nonexistent test directory}"
if [[ -e "$dest" || -L "$dest" ]]; then
  echo 'Refusing to overwrite an existing directory.' >&2
  exit 1
fi
command -v flutter >/dev/null
command -v python3 >/dev/null
flutter create --no-pub --platforms=android --org com.wetcorp \
  --project-name agysha_wallet_devnet "$dest"
cp "$root/pubspec.yaml" "$root/analysis_options.yaml" "$dest/"
if [[ -f "$root/pubspec.lock" ]]; then
  cp "$root/pubspec.lock" "$dest/"
fi
cp "$root"/lib/*.dart "$dest/lib/"
# The generated project is new, so this is only Flutter's sample test.
rm -f "$dest/test/widget_test.dart"
cp "$root"/test/*.dart "$dest/test/"
python3 - "$dest" <<'PY'
from pathlib import Path
import sys
import xml.etree.ElementTree as ET

root = Path(sys.argv[1])
def replace_once(path, old, new):
    text = path.read_text()
    if text.count(old) != 1:
        raise SystemExit(f"Unexpected Flutter template: {path.name}")
    path.write_text(text.replace(old, new, 1))

replace_once(root / "android/build.gradle.kts", "        mavenCentral()",
    '        mavenCentral()\n        maven { url = uri("https://jitpack.io") }')
replace_once(root / "android/app/build.gradle.kts",
    "minSdk = flutter.minSdkVersion", "minSdk = 26")
manifest = root / "android/app/src/main/AndroidManifest.xml"
ns = "http://schemas.android.com/apk/res/android"
ET.register_namespace("android", ns)
a = lambda name: f"{{{ns}}}{name}"
tree = ET.parse(manifest)
node = tree.getroot()
node.insert(0, ET.Element("uses-permission", {a("name"): "android.permission.INTERNET"}))
activity = node.find("application/activity")
if activity is None or activity.attrib.get(a("name")) != ".MainActivity":
    raise SystemExit("Unexpected Android main activity")
ET.SubElement(activity, "meta-data", {
    a("name"): "flutter_deeplinking_enabled", a("value"): "false",
})
intent = ET.SubElement(activity, "intent-filter")
ET.SubElement(intent, "action", {a("name"): "android.intent.action.VIEW"})
for category in ("android.intent.category.DEFAULT", "android.intent.category.BROWSABLE"):
    ET.SubElement(intent, "category", {a("name"): category})
ET.SubElement(intent, "data", {
    a("scheme"): "w3a", a("host"): "com.wetcorp.agysha_wallet_devnet",
})
ET.indent(tree, space="    ")
tree.write(manifest, encoding="utf-8", xml_declaration=True)
PY
printf 'Created isolated demo in %s\n' "$dest"
