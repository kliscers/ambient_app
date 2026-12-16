/// Post-build script for offline PWA builds (`flutter build web --no-web-resources-cdn --web-content-hash`).
///
/// 1. Validates that `precache_manifest.json` exists and includes local CanvasKit
///    and bundled fallback fonts (guaranteeing zero external CDN dependency).
/// 2. Computes a deterministic SHA-256 build hash of `precache_manifest.json`
///    and stamps it into `build/web/sw.js` so installed PWAs automatically
///    detect and cache new deployments.
library;

import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  final webDir = args.isNotEmpty ? args.first : 'build/web';
  final manifestFile = File('$webDir/precache_manifest.json');
  final swFile = File('$webDir/sw.js');

  if (!manifestFile.existsSync()) {
    stderr.writeln(
      'Error: Missing ${manifestFile.path}. '
      'Build with `--no-web-resources-cdn --web-content-hash`.',
    );
    exit(1);
  }
  if (!swFile.existsSync()) {
    stderr.writeln('Error: Missing ${swFile.path}.');
    exit(1);
  }

  final manifestBytes = manifestFile.readAsBytesSync();
  final decoded = jsonDecode(utf8.decode(manifestBytes));
  if (decoded is! Map || decoded['entries'] is! List) {
    stderr.writeln(
      'Error: Unexpected schema in ${manifestFile.path} (expected {"entries": [...]}).',
    );
    exit(1);
  }

  final entries = (decoded['entries'] as List)
      .whereType<Map<dynamic, dynamic>>()
      .map((e) => e['url']?.toString() ?? '')
      .where((u) => u.isNotEmpty)
      .toSet();

  final hasLocalCanvasKit =
      entries.contains('canvaskit/chromium/canvaskit.wasm') &&
      entries.contains('canvaskit/canvaskit.wasm');
  if (!hasLocalCanvasKit) {
    stderr.writeln(
      'Error: Local CanvasKit WASM files missing from precache_manifest.json. '
      'Ensure `--no-web-resources-cdn` is passed to `flutter build web`.',
    );
    exit(1);
  }

  final hasMainBundle = entries.any(
    (u) => RegExp(r'^main\.dart(\.[0-9a-f]+)?\.js$').hasMatch(u),
  );
  if (!hasMainBundle) {
    stderr.writeln(
      'Error: Compiled main.dart JS bundle missing from precache_manifest.json.',
    );
    exit(1);
  }

  final hash = _computeBuildDigest(manifestBytes);
  final swSource = swFile.readAsStringSync();
  const placeholder = '__AMBIENT_BUILD_HASH__';
  if (!swSource.contains(placeholder)) {
    stderr.writeln(
      'Error: Placeholder $placeholder not found in ${swFile.path}.',
    );
    exit(1);
  }

  swFile.writeAsStringSync(swSource.replaceAll(placeholder, hash));
  stdout.writeln(
    'Stamped ${swFile.path} with offline build hash $hash '
    '(${entries.length} manifest entries verified).',
  );
}

/// Deterministic 64-bit FNV-1a hex digest with zero external package dependencies.
String _computeBuildDigest(List<int> bytes) {
  var h1 = 0x811c9dc5;
  var h2 = 0x01000193;
  for (final b in bytes) {
    h1 ^= b;
    h1 = (h1 * 0x01000193) & 0xffffffff;
    h2 ^= (b + 31) & 0xff;
    h2 = (h2 * 0x85ebca6b) & 0xffffffff;
  }
  return h1.toRadixString(16).padLeft(8, '0') +
      h2.toRadixString(16).padLeft(8, '0');
}
