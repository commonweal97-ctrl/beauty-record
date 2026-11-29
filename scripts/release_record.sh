#!/bin/bash
# release_record.sh — release-сборка Б-Запись (только iOS TestFlight)
#
# Использование: ~/release_record.sh [флаги]
#   --no-upload      — только сборка, без загрузки в TestFlight
#   --skip-bump      — не увеличивать build number
#   --whats-new="..." — что нового (для TestFlight)
#
# Что делает:
#   1. flutter clean + pub get
#   2. flutter analyze
#   3. flutter build ipa --release --obfuscate
#   4. Сохраняет symbols для Crashlytics
#   5. Загружает IPA в App Store Connect (TestFlight)

set -e
set -o pipefail

# ─── ПУТИ ───
PROJECT_DIR="/Users/iprosinaleksanlraleksandrovic/Documents/beauty_record"
cd "$PROJECT_DIR" || exit 1

SYMBOLS_DIR="build/symbols/$(date +%Y%m%d-%H%M%S)"

# ─── APP STORE CONNECT ───
APPLE_ID="commonweal@mail.ru"
KEYCHAIN_ITEM="AC_PASSWORD"

APPSTORE_KEY_ID="8826Z84MLX"
APPSTORE_ISSUER_ID="fdedcd9a-4b94-411f-985b-b2c78a45036b"
APPSTORE_KEY_FILE="$HOME/.appstoreconnect/private_keys/AuthKey_8826Z84MLX.p8"
APPSTORE_BUNDLE_ID="com.example.beautyRecord"

# ─── ФЛАГИ ───
UPLOAD_IOS=true
SKIP_BUMP=false
WHATS_NEW="Улучшения и исправления"

for arg in "$@"; do
    case $arg in
        --no-upload) UPLOAD_IOS=false ;;
        --skip-bump) SKIP_BUMP=true ;;
        --whats-new=*) WHATS_NEW="${arg#*=}" ;;
    esac
done

echo "═══════════════════════════════════════════════════"
echo " 🚀 RELEASE — Б-Запись (iOS)"
echo "═══════════════════════════════════════════════════"
echo ""

# ─── BUMP BUILD NUMBER ───
if [ "$SKIP_BUMP" = false ]; then
    CURRENT=$(grep '^version:' pubspec.yaml | awk '{print $2}' | tr -d "'")
    VERSION_NAME=$(echo "$CURRENT" | cut -d'+' -f1)
    VERSION_CODE=$(echo "$CURRENT" | cut -d'+' -f2)
    NEW_CODE=$((VERSION_CODE + 1))
    NEW_VERSION="$VERSION_NAME+$NEW_CODE"

    echo "📦 Bump: $CURRENT → $NEW_VERSION"

    # Заменяем в pubspec.yaml (macOS sed)
    sed -i '' "s/^version: .*/version: $NEW_VERSION/" pubspec.yaml

    VERSION="$NEW_VERSION"
else
    VERSION=$(grep '^version:' pubspec.yaml | awk '{print $2}' | tr -d "'")
    echo "📦 Версия (без bump): $VERSION"
fi

VERSION_NAME=$(echo "$VERSION" | cut -d'+' -f1)
VERSION_CODE=$(echo "$VERSION" | cut -d'+' -f2)

echo "📤 Upload: $UPLOAD_IOS"
echo "📝 What's new: $WHATS_NEW"
echo ""

# ─── 1. Очистка ───
echo "🧹 1. Очистка..."
flutter clean
flutter pub get
echo ""

# ─── 2. Analyze ───
echo "🔍 2. Analyze..."
flutter analyze
echo ""

# ─── 3. iOS IPA ───
echo "🔨 3. iOS IPA (release, obfuscated)..."
IPA_FILE=""
IPA_SIZE=""
IOS_IPA_LOG="$PROJECT_DIR/storage/logs/ios_ipa_$(date +%Y%m%d-%H%M%S).log"
mkdir -p "$PROJECT_DIR/storage/logs"

# 3.0. ExportOptions.plist (method=app-store-connect, teamID, signingStyle=automatic)
if [ ! -f ios/ExportOptions.plist ]; then
    echo "   ⚠️  ios/ExportOptions.plist нет — создаём..."
    cat > ios/ExportOptions.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>app-store-connect</string>
    <key>teamID</key>
    <string>6WDMYX4LRW</string>
    <key>signingStyle</key>
    <string>automatic</string>
    <key>stripSwiftSymbols</key>
    <true/>
    <key>uploadSymbols</key>
    <true/>
    <key>manageAppVersionAndBuildNumber</key>
    <false/>
</dict>
</plist>
PLIST
fi

# 3.1. Archive (создаём Runner.xcarchive, если ещё нет)
if [ ! -d build/ios/archive/Runner.xcarchive ]; then
    if ! flutter build ipa --release --obfuscate \
        --split-debug-info="$SYMBOLS_DIR/ios" >"$IOS_IPA_LOG" 2>&1; then
        echo "   ⚠️  flutter build ipa: non-zero (см. $IOS_IPA_LOG)"
    fi
fi

# 3.2. Экспорт IPA из archive
if [ -d build/ios/archive/Runner.xcarchive ]; then
    rm -rf build/ios/ipa
    mkdir -p build/ios/ipa
    chmod -R u+rwX build/ios/ipa
    if ! xcodebuild -exportArchive \
        -archivePath build/ios/archive/Runner.xcarchive \
        -exportOptionsPlist ios/ExportOptions.plist \
        -exportPath build/ios/ipa \
        -allowProvisioningUpdates >>"$IOS_IPA_LOG" 2>&1; then
        echo "   ⚠️  xcodebuild -exportArchive: non-zero (см. $IOS_IPA_LOG)"
    fi
fi

# 3.2b. ditto-fallback: обход rsync-бага macOS 26 (openrsync не понимает -E)
if ! find build/ios/ipa -name "*.ipa" 2>/dev/null | grep -q .; then
    STAGE_ROOT=$(ls -td /var/folders/*/*/T/XcodeDistPipeline.~~~*/Root 2>/dev/null | head -1)
    if [ -n "$STAGE_ROOT" ] && [ -d "$STAGE_ROOT/Payload/Runner.app" ]; then
        echo "   🔧 ditto-fallback: упаковка IPA из staging..."
        /usr/bin/ditto -c -k --sequesterRsrc --keepParent "$STAGE_ROOT/Payload" "$PROJECT_DIR/build/ios/ipa/Runner.ipa" \
            && echo "   ✅ ditto-fallback: IPA собран" \
            || echo "   ⚠️  ditto-fallback: не удалось упаковать"
    fi
fi

# 3.3. Проверка IPA
IPA_FILE=$(find build/ios/ipa -name "*.ipa" 2>/dev/null | head -1)
if [ -n "$IPA_FILE" ] && [ -f "$IPA_FILE" ]; then
    IPA_SIZE=$(du -h "$IPA_FILE" | cut -f1)
    echo "✅ IPA: $IPA_SIZE"
else
    echo "⚠️  iOS IPA не собрался (см. $IOS_IPA_LOG)"
fi

# ─── 4. Upload в TestFlight ───
IOS_UPLOADED=false
if [ "$UPLOAD_IOS" = true ] && [ -n "$IPA_FILE" ] && [ -f "$IPA_FILE" ]; then
    echo "📤 4. Загрузка IPA в App Store Connect (TestFlight)..."
    if xcrun altool --upload-app \
        --type ios \
        --file "$IPA_FILE" \
        --apiKey "$APPSTORE_KEY_ID" \
        --apiIssuer "$APPSTORE_ISSUER_ID" 2>&1 | tail -15; then
        echo "✅ IPA загружен в TestFlight"
        IOS_UPLOADED=true
    else
        echo "❌ Ошибка загрузки IPA"
        IOS_UPLOADED=false
    fi
else
    if [ "$UPLOAD_IOS" = false ]; then
        echo "ℹ️  Upload в TestFlight отключён (--no-upload)"
    fi
fi
echo ""

# ─── ИТОГ ───
echo "═══════════════════════════════════════════════════"
echo " ✅ СБОРКА ЗАВЕРШЕНА"
echo "═══════════════════════════════════════════════════"
echo ""
echo "📦 Версия:        $VERSION_NAME ($VERSION_CODE)"
echo "📁 IPA:           $IPA_FILE"
echo "📊 Размер:        $IPA_SIZE"
[ "$IOS_UPLOADED" = true ] && echo "📤 TestFlight:    ✅ загружен"
echo ""
echo "🔑 Symbols:       $SYMBOLS_DIR"
echo "   ⚠️  СОХРАНИ — нужны для Firebase Crashlytics!"
echo ""
echo "📝 Что дальше:"
echo "   1. Открой https://appstoreconnect.apple.com"
echo "   2. Выбери приложение Б-Запись"
echo "   3. TestFlight → дождись обработки (5-30 мин)"
echo "   4. Добавь тестировщиц в TestFlight"
echo "═══════════════════════════════════════════════════"
