import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// File name looked up when the CLI is invoked with a directory, e.g.
/// `tars_json_codegen .`.
const String defaultConfigFileName = 'tars_json_codegen.json';

/// Thrown when a config file cannot be found, read, or parsed.
final class ConfigException implements Exception {
  ConfigException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Values read from a `tars_json_codegen.json` config file.
///
/// Paths are kept exactly as written (they are resolved by the CLI against
/// either the config file directory or the root directory).
final class CodegenConfig {
  const CodegenConfig({
    this.root,
    this.inputs = const [],
    this.output,
    this.includeDirs = const [],
    this.recurse,
    this.write,
    this.modulePrefix,
    this.moduleSubdir,
  });

  /// Root directory; relative `inputs` are resolved against it.
  final String? root;

  /// Entry `.tars` files or directories, relative to [root].
  final List<String> inputs;

  /// Output directory for generated `.dart` files.
  final String? output;

  /// Extra include search directories.
  final List<String> includeDirs;

  final bool? recurse;
  final bool? write;
  final bool? modulePrefix;
  final bool? moduleSubdir;

  /// Reads and parses [filePath].
  static CodegenConfig loadFromFile(String filePath) {
    final normalizedPath = p.normalize(p.absolute(filePath));
    final file = File(normalizedPath);
    if (!file.existsSync()) {
      throw ConfigException('Config file not found: $normalizedPath');
    }

    String text;
    try {
      text = file.readAsStringSync();
    } on FileSystemException catch (e) {
      throw ConfigException(
        'Failed to read config file $normalizedPath: ${e.message}',
      );
    }

    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException catch (e) {
      throw ConfigException('Invalid JSON in $normalizedPath: ${e.message}');
    }

    if (decoded is! Map<String, dynamic>) {
      throw ConfigException(
        'Config file must contain a JSON object: $normalizedPath',
      );
    }

    return fromJson(decoded, source: normalizedPath);
  }

  /// Parses [json] (the decoded content of a config file).
  static CodegenConfig fromJson(
    Map<String, dynamic> json, {
    required String source,
  }) {
    final entries = <String, MapEntry<String, Object?>>{};
    for (final entry in json.entries) {
      final canonical = _canonicalKey(entry.key);
      if (canonical == null) {
        throw ConfigException(
          'Unknown config key "${entry.key}" in $source. '
          'Allowed keys: root, input, output, include, recurse, write, '
          'modulePrefix, moduleSubdir.',
        );
      }
      final existing = entries[canonical];
      if (existing != null) {
        throw ConfigException(
          'Conflicting config keys "${existing.key}" and "${entry.key}" '
          'in $source',
        );
      }
      entries[canonical] = MapEntry(entry.key, entry.value);
    }

    Object? raw(String canonical) => entries[canonical]?.value;

    String? readString(String canonical) {
      final value = raw(canonical);
      if (value == null) return null;
      if (value is! String) {
        throw ConfigException(
          '"${entries[canonical]!.key}" must be a string in $source',
        );
      }
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    List<String> readStringList(String canonical) {
      final value = raw(canonical);
      if (value == null) return const [];
      final list = value is String ? <Object?>[value] : value;
      if (list is! List) {
        throw ConfigException(
          '"${entries[canonical]!.key}" must be a string or an array of '
          'strings in $source',
        );
      }
      final out = <String>[];
      for (final item in list) {
        if (item is! String) {
          throw ConfigException(
            '"${entries[canonical]!.key}" must be a string or an array of '
            'strings in $source',
          );
        }
        final trimmed = item.trim();
        if (trimmed.isNotEmpty) out.add(trimmed);
      }
      return out;
    }

    bool? readBool(String canonical) {
      final value = raw(canonical);
      if (value == null) return null;
      if (value is! bool) {
        throw ConfigException(
          '"${entries[canonical]!.key}" must be true or false in $source',
        );
      }
      return value;
    }

    return CodegenConfig(
      root: readString('root'),
      inputs: readStringList('input'),
      output: readString('output'),
      includeDirs: readStringList('include'),
      recurse: readBool('recurse'),
      write: readBool('write'),
      modulePrefix: readBool('modulePrefix'),
      moduleSubdir: readBool('moduleSubdir'),
    );
  }

  /// Returns the normalized path of `tars_json_codegen.json` inside
  /// [directory], or `null` when the file does not exist.
  static String? findInDirectory(String directory) {
    final candidate = p.normalize(
      p.absolute(p.join(directory, defaultConfigFileName)),
    );
    return File(candidate).existsSync() ? candidate : null;
  }

  static String? _canonicalKey(String key) {
    final normalized = key.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    return _canonicalKeys[normalized];
  }

  /// Maps a normalized (lowercase, alphanumeric only) config key to its
  /// canonical name. This accepts `modulePrefix`, `module_prefix` and
  /// `module-prefix` alike.
  static const Map<String, String> _canonicalKeys = {
    'root': 'root',
    'input': 'input',
    'inputs': 'input',
    'file': 'input',
    'files': 'input',
    'output': 'output',
    'outdir': 'output',
    'outputdir': 'output',
    'include': 'include',
    'includes': 'include',
    'includedir': 'include',
    'includedirs': 'include',
    'recurse': 'recurse',
    'recursive': 'recurse',
    'write': 'write',
    'moduleprefix': 'modulePrefix',
    'modulesubdir': 'moduleSubdir',
  };
}
