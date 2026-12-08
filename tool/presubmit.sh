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

echo "==> Verifying production Web build..."
flutter build web --release --base-href /ambient_app/

echo "==> All presubmits passed!"
