/// Presubmit hygiene check validating:
/// 1. PWA manifest (`web/manifest.json`) validity and referenced icon existence
/// 2. Audio asset size budgets and license registry entries (`assets/ASSETS_LICENSE.md`)
/// 3. Cross-platform Android-readiness guardrail (no `package:web` / `dart:js_interop`
///    imports outside `lib/audio/web_*.dart` or `lib/platform/web_*.dart`)
library;

import 'dart:convert';
import 'dart:io';

const int _maxSingleAudioBytes = 2621440; // 2.5 MB
const int _maxTotalAudioBytes = 15728640; // 15 MB

void main() {
  final errors = <String>[];

  _checkPwaManifest(errors);
  _checkAudioAssets(errors);
  _checkPlatformImportIsolation(errors);

  if (errors.isNotEmpty) {
    stderr.writeln('Presubmit hygiene checks failed:');
    for (final error in errors) {
      stderr.writeln('  - $error');
    }
    exit(1);
  }

  stdout.writeln(
    'All asset, PWA manifest, and cross-platform import checks passed.',
  );
}

void _checkPwaManifest(List<String> errors) {
  final manifestFile = File('web/manifest.json');
  if (!manifestFile.existsSync()) {
    errors.add('Missing web/manifest.json');
    return;
  }

  final dynamic decoded;
  try {
    decoded = jsonDecode(manifestFile.readAsStringSync());
  } catch (e) {
    errors.add('Invalid JSON in web/manifest.json: $e');
    return;
  }

  if (decoded is! Map) {
    errors.add('web/manifest.json root must be a JSON object.');
    return;
  }

  for (final field in ['name', 'short_name', 'start_url', 'display', 'icons']) {
    if (!decoded.containsKey(field)) {
      errors.add('web/manifest.json missing required field "$field".');
    }
  }

  final icons = decoded['icons'];
  if (icons is List) {
    for (final icon in icons) {
      if (icon is Map && icon['src'] is String) {
        final iconPath = 'web/${icon['src']}';
        if (!File(iconPath).existsSync()) {
          errors.add('Manifest icon not found: $iconPath');
        }
      }
    }
  }

  if (!File('web/sw.js').existsSync()) {
    errors.add('Missing offline service worker: web/sw.js');
  }
}

void _checkAudioAssets(List<String> errors) {
  final licenseFile = File('assets/ASSETS_LICENSE.md');
  if (!licenseFile.existsSync()) {
    errors.add('Missing assets/ASSETS_LICENSE.md');
    return;
  }
  final licenseText = licenseFile.readAsStringSync();

  final audioDir = Directory('assets/audio');
  if (!audioDir.existsSync()) return;

  var totalBytes = 0;
  for (final entity in audioDir.listSync(recursive: true)) {
    if (entity is! File) continue;
    final name = entity.uri.pathSegments.last;
    if (name.startsWith('.')) continue;

    final size = entity.lengthSync();
    totalBytes += size;
    if (size > _maxSingleAudioBytes) {
      errors.add(
        'Audio asset ${entity.path} is ${(size / 1048576).toStringAsFixed(2)} MB '
        '(limit: 2.50 MB per file).',
      );
    }
    if (!licenseText.contains(name)) {
      errors.add(
        'Audio asset "$name" is not documented in assets/ASSETS_LICENSE.md.',
      );
    }
  }

  if (totalBytes > _maxTotalAudioBytes) {
    errors.add(
      'Total audio assets size is ${(totalBytes / 1048576).toStringAsFixed(2)} MB '
      '(limit: 15.00 MB).',
    );
  }
}

void _checkPlatformImportIsolation(List<String> errors) {
  final forbiddenDirs = ['lib/domain', 'lib/state', 'lib/ui'];
  final forbiddenPatterns = [
    RegExp(r'''import\s+['"]package:web/'''),
    RegExp(r'''import\s+['"]dart:js_interop'''),
    RegExp(r'''import\s+['"]dart:html'''),
  ];

  for (final dirPath in forbiddenDirs) {
    final dir = Directory(dirPath);
    if (!dir.existsSync()) continue;
    for (final entity in dir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final content = entity.readAsStringSync();
      for (final pattern in forbiddenPatterns) {
        if (pattern.hasMatch(content)) {
          errors.add(
            'Web-only import found in cross-platform file ${entity.path} '
            '(must stay isolated in lib/audio/web_*.dart for Android readiness).',
          );
        }
      }
    }
  }
}
