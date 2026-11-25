import 'dart:io';

import 'package:path/path.dart' as p;

import 'ast.dart';
import 'lexer.dart';
import 'parser.dart';

final class LoadedIdl {
  const LoadedIdl({required this.files});

  final Map<String, IdlFile> files;
}

final class IdlLoader {
  IdlLoader({
    required this.rootPath,
    required this.extraIncludeDirs,
    required this.recurse,
  });

  final String rootPath;
  final List<String> extraIncludeDirs;
  final bool recurse;

  Future<LoadedIdl> loadAll({required List<String> entryPaths}) async {
    if (entryPaths.isEmpty) {
      throw ArgumentError('entryPaths must not be empty');
    }

    final initial = <String>{};
    for (final entryPath in entryPaths) {
      final entryType = FileSystemEntity.typeSync(entryPath);
      if (entryType == FileSystemEntityType.directory) {
        initial.addAll(_scanTarsFiles(entryPath, recurse: recurse));
      } else if (entryType == FileSystemEntityType.file) {
        initial.add(p.normalize(p.absolute(entryPath)));
      } else {
        throw ArgumentError('entryPath not found: $entryPath');
      }
    }

    final queue = List<String>.from(initial);
    final parsed = <String, IdlFile>{};

    while (queue.isNotEmpty) {
      final filePath = queue.removeLast();
      if (parsed.containsKey(filePath)) continue;
      final source = await File(filePath).readAsString();
      final tokens = Lexer(source).lex();
      final file = IdlParser(filePath, tokens).parse();
      parsed[filePath] = file;

      for (final include in file.includes) {
        final resolved = _resolveInclude(
          currentFilePath: filePath,
          includePath: include,
        );
        if (resolved == null) {
          throw IdlParseException(
            'include not found: "$include" from $filePath',
          );
        }
        if (!parsed.containsKey(resolved)) queue.add(resolved);
      }
    }

    return LoadedIdl(files: parsed);
  }

  List<String> _scanTarsFiles(String dir, {required bool recurse}) {
    final out = <String>[];
    final entities = Directory(
      dir,
    ).listSync(recursive: recurse, followLinks: false);
    for (final e in entities) {
      if (e is File && e.path.toLowerCase().endsWith('.tars')) {
        out.add(p.normalize(p.absolute(e.path)));
      }
    }
    out.sort();
    return out;
  }

  String? _resolveInclude({
    required String currentFilePath,
    required String includePath,
  }) {
    final normalizedInclude = includePath.replaceAll('\\', '/');
    if (p.isAbsolute(normalizedInclude)) {
      final abs = p.normalize(p.absolute(normalizedInclude));
      return File(abs).existsSync() ? abs : null;
    }

    final candidates = <String>[
      p.normalize(
        p.absolute(p.join(p.dirname(currentFilePath), normalizedInclude)),
      ),
      for (final dir in extraIncludeDirs)
        p.normalize(p.absolute(p.join(dir, normalizedInclude))),
      p.normalize(p.absolute(p.join(rootPath, normalizedInclude))),
    ];

    for (final c in candidates) {
      if (File(c).existsSync()) return c;
    }
    return null;
  }
}
