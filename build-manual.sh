#!/bin/bash
# Build manual do APK (sem Gradle): aapt2 + javac + d8 + zipalign + apksigner.
set -euo pipefail

export JAVA_HOME="$HOME/.local/toolchain/jdk17"
export PATH="$JAVA_HOME/bin:$PATH"
SDK="$HOME/.local/toolchain/android-sdk"
BT="$SDK/build-tools/35.0.0"
ANDROID_JAR="$SDK/platforms/android-35/android.jar"
PROJ="$HOME/workspace/terminal-dev-apk"
OUT="$PROJ/manual-build"
PKG="com.wpcapucho.terminaldev"

rm -rf "$OUT"
mkdir -p "$OUT/gen" "$OUT/classes" "$OUT/dex"

# Manifesto com package (o do projeto usa namespace do Gradle).
sed "s|<manifest |<manifest package=\"$PKG\" |" \
  "$PROJ/app/src/main/AndroidManifest.xml" > "$OUT/AndroidManifest.xml"

echo "== aapt2 compile =="
"$BT/aapt2" compile --dir "$PROJ/app/src/main/res" -o "$OUT/compiled.zip"

echo "== aapt2 link =="
"$BT/aapt2" link \
  -o "$OUT/unsigned.apk" \
  -I "$ANDROID_JAR" \
  --manifest "$OUT/AndroidManifest.xml" \
  -A "$PROJ/app/src/main/assets" \
  --java "$OUT/gen" \
  --min-sdk-version 26 \
  --target-sdk-version 35 \
  --version-code 1 \
  --version-name 1.0.0 \
  "$OUT/compiled.zip"

echo "== javac =="
find "$OUT/gen" -name "*.java" > "$OUT/sources.txt"
echo "$PROJ/app/src/main/java/com/wpcapucho/terminaldev/MainActivity.java" >> "$OUT/sources.txt"
javac -encoding UTF-8 -source 8 -target 8 -bootclasspath "$ANDROID_JAR" \
  -d "$OUT/classes" @"$OUT/sources.txt"

echo "== d8 =="
jar cf "$OUT/classes.jar" -C "$OUT/classes" .
"$BT/d8" --lib "$ANDROID_JAR" --min-api 26 --output "$OUT/dex" "$OUT/classes.jar"

echo "== empacotar dex =="
cd "$OUT/dex" && zip -q "$OUT/unsigned.apk" classes.dex && cd "$PROJ"

echo "== zipalign =="
"$BT/zipalign" -p -f 4 "$OUT/unsigned.apk" "$OUT/aligned.apk"

echo "== assinar =="
# Senhas lidas do arquivo privado, nunca impressas.
KS_FILE=$(grep '^storeFile=' "$HOME/workspace/terminal-dev-private/keystore.properties" | cut -d= -f2-)
KS_PASS=$(grep '^storePassword=' "$HOME/workspace/terminal-dev-private/keystore.properties" | cut -d= -f2-)
KS_ALIAS=$(grep '^keyAlias=' "$HOME/workspace/terminal-dev-private/keystore.properties" | cut -d= -f2-)
KEY_PASS=$(grep '^keyPassword=' "$HOME/workspace/terminal-dev-private/keystore.properties" | cut -d= -f2-)
"$BT/apksigner" sign \
  --ks "$KS_FILE" \
  --ks-pass "pass:$KS_PASS" \
  --ks-key-alias "$KS_ALIAS" \
  --key-pass "pass:$KEY_PASS" \
  --out "$OUT/terminal-dev.apk" \
  "$OUT/aligned.apk"

echo "== verificar =="
"$BT/apksigner" verify --verbose "$OUT/terminal-dev.apk" | head -20
"$BT/aapt" dump badging "$OUT/terminal-dev.apk" | head -8
"$BT/aapt" dump permissions "$OUT/terminal-dev.apk" || true
ls -lh "$OUT/terminal-dev.apk"
sha256sum "$OUT/terminal-dev.apk"
echo "BUILD_OK"
