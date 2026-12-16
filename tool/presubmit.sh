#!/usr/bin/env bash
set -euo pipefail

echo "==> Checking Dart formatting..."
dart format --output=none --set-exit-if-changed lib test tool

echo "==> Running Flutter static analyzer..."
flutter analyze --fatal-infos --fatal-warnings

echo "==> Running asset, PWA, and cross-platform import checks..."
dart run tool/check_assets.dart

echo "==> Running unit and widget tests..."
flutter test

echo "==> Verifying self-hosted offline production Web build..."
flutter build web --release --base-href /ambient_app/ --no-web-resources-cdn --web-content-hash
dart run tool/stamp_sw.dart build/web

echo "==> All presubmits passed!"
