#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
sdk="${ANDROID_HOME:-$HOME/Android/Sdk}"
platform="${ANDROID_PLATFORM:-android-36}"
build_tools="${ANDROID_BUILD_TOOLS:-36.0.0}"
toolchain="$sdk/build-tools/$build_tools"
android_jar="$sdk/platforms/$platform/android.jar"
mkdir -p build/classes build/generated build/dex
"$toolchain/aapt2" compile --dir res -o build/resources.zip
"$toolchain/aapt2" link -o build/resources.apk -I "$android_jar" --manifest AndroidManifest.xml --java build/generated build/resources.zip
find src build/generated -name '*.java' -print > build/sources.txt
javac -source 17 -target 17 -classpath "$android_jar" -d build/classes @build/sources.txt
jar cf build/classes.jar -C build/classes .
bash "$toolchain/d8" --lib "$android_jar" --min-api 31 --output build/dex build/classes.jar
cp build/resources.apk build/unsigned.apk
(cd build/dex && zip -q -u ../unsigned.apk classes.dex)
"$toolchain/zipalign" -f 4 build/unsigned.apk build/aligned.apk
if [[ ! -f signing.keystore ]]; then
    keytool -genkeypair -keystore signing.keystore -storepass android -keypass android \
        -alias powermodes -keyalg RSA -keysize 3072 -validity 10000 -dname 'CN=Local Power Modes'
    chmod 600 signing.keystore
fi
bash "$toolchain/apksigner" sign --ks signing.keystore --ks-key-alias powermodes \
    --ks-pass pass:android --key-pass pass:android --out build/power-modes.apk build/aligned.apk
bash "$toolchain/apksigner" verify build/power-modes.apk
printf '\nBuilt %s/build/power-modes.apk\n' "$PWD"
