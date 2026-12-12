import 'dart:io';

import 'package:args/args.dart';
import 'package:path/path.dart' as p;

import '../codegen/code_generator.dart';
import '../idl/idl_loader.dart';
import '../idl/parser.dart';
import 'config_file.dart';

/// Runs the command line tool and returns the process exit code.
///
/// [out] and [error] default to stdout/stderr; tests can pass [StringBuffer]s
/// to capture output.
Future<int> runCli(
  List<String> args, {
  StringSink? out,
  StringSink? error,
}) async {
  final stdoutSink = out ?? stdout;
  final stderrSink = error ?? stderr;
  final parser = buildArgParser();

  ArgResults result;
  try {
    result = parser.parse(args);
  } catch (e) {
    stderrSink.writeln(e.toString());
    stderrSink.writeln();
    _writeUsage(stderrSink, parser);
    return 1;
  }

  if (result.flag('help')) {
    _writeUsage(stdoutSink, parser);
    return 0;
  }

  if (args.isEmpty) {
    _writeUsage(stdoutSink, parser);
    return 0;
  }

  final rest = result.rest;
  if (rest.length > 1) {
    stderrSink.writeln('Unexpected arguments: ${rest.skip(1).join(' ')}');
    stderrSink.writeln();
    _writeUsage(stderrSink, parser);
    return 1;
  }

  final configOption = result.option('config');
  if (configOption != null && rest.isNotEmpty) {
    stderrSink.writeln(
      'Use either --config/-f or a directory argument, not both.',
    );
    stderrSink.writeln();
    _writeUsage(stderrSink, parser);
    return 1;
  }

  String? configPath;
  CodegenConfig? fileConfig;
  try {
    final target = configOption ?? (rest.isEmpty ? null : rest.single);
    if (target != null) {
      configPath = _resolveConfigTarget(target);
      fileConfig = CodegenConfig.loadFromFile(configPath);
    }
  } on ConfigException catch (e) {
    stderrSink.writeln(e.message);
    return 1;
  }

  final configDir = configPath == null
      ? Directory.current.path
      : p.dirname(configPath);

  final root = _resolveRoot(result, fileConfig, configDir);

  final cliInputs = result
      .multiOption('input')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList(growable: false);
  final rawInputs = cliInputs.isNotEmpty
      ? cliInputs
      : (fileConfig?.inputs ?? const <String>[]);

  if (rawInputs.isEmpty) {
    _writeMissingOption(stderrSink, parser, 'input', '-i');
    return 1;
  }

  final inputPaths = <String>[];
  for (final rawInput in rawInputs) {
    if (p.isAbsolute(rawInput)) {
      stderrSink.writeln(
        'Input "$rawInput" must be a path relative to the root directory '
        '($root).',
      );
      return 1;
    }
    inputPaths.add(p.normalize(p.absolute(p.join(root, rawInput))));
  }

  for (final inputPath in inputPaths) {
    if (FileSystemEntity.typeSync(inputPath) == FileSystemEntityType.notFound) {
      stderrSink.writeln('Input not found: $inputPath');
      return 2;
    }
  }

  final cliOutput = result.wasParsed('output')
      ? result.option('output')?.trim()
      : null;
  final outputValue = (cliOutput != null && cliOutput.isNotEmpty)
      ? cliOutput
      : fileConfig?.output;
  if (outputValue == null || outputValue.isEmpty) {
    _writeMissingOption(stderrSink, parser, 'output', '-o');
    return 1;
  }

  final outputPath = result.wasParsed('output')
      ? p.normalize(p.absolute(outputValue))
      : _resolvePath(configDir, outputValue);

  final includeDirs = <String>{
    for (final dir in result.multiOption('include'))
      if (dir.trim().isNotEmpty) p.normalize(p.absolute(dir.trim())),
    for (final dir in fileConfig?.includeDirs ?? const <String>[])
      _resolvePath(configDir, dir),
  }.toList(growable: false);

  final recurse = _resolveFlag(
    result,
    'recurse',
    fileConfig?.recurse,
    defaultValue: true,
  );
  final write = _resolveFlag(
    result,
    'write',
    fileConfig?.write,
    defaultValue: true,
  );
  final modulePrefix = _resolveFlag(
    result,
    'module-prefix',
    fileConfig?.modulePrefix,
    defaultValue: true,
  );
  final moduleSubdir = _resolveFlag(
    result,
    'module-subdir',
    fileConfig?.moduleSubdir,
    defaultValue: true,
  );

  final loader = IdlLoader(
    rootPath: root,
    extraIncludeDirs: includeDirs,
    recurse: recurse,
  );

  final LoadedIdl parsed;
  try {
    parsed = await loader.loadAll(entryPaths: inputPaths);
  } on IdlParseException catch (e) {
    stderrSink.writeln(e.message);
    return 2;
  } on ArgumentError catch (e) {
    stderrSink.writeln(e.message);
    return 2;
  }

  final generator = CodeGenerator(
    prefixWithModule: modulePrefix,
    moduleAsSubdir: moduleSubdir,
  );

  try {
    final outputs = generator.generateAll(
      parsed,
      outputRoot: outputPath,
      rootForRelativize: root,
    );

    if (write) {
      for (final output in outputs) {
        await Directory(p.dirname(output.outputPath)).create(recursive: true);
        await File(output.outputPath).writeAsString(output.contents);
      }
    }

    stdoutSink.writeln('Generated ${outputs.length} file(s) into $outputPath');
  } on StateError catch (e) {
    stderrSink.writeln(e.message);
    return 2;
  }

  return 0;
}

ArgParser buildArgParser() {
  return ArgParser()
    ..addFlag(
      'help',
      abbr: 'h',
      negatable: false,
      help: 'Show usage information.',
    )
    ..addOption(
      'config',
      abbr: 'f',
      valueHelp: 'file',
      help:
          'JSON config file, used for batch inputs and other options. '
          'Can also be given as a positional directory containing '
          '$defaultConfigFileName.',
    )
    ..addMultiOption(
      'input',
      abbr: 'i',
      valueHelp: 'path',
      help:
          'Input .tars file or directory, relative to --root. '
          'Can be repeated.',
    )
    ..addOption(
      'root',
      abbr: 'r',
      valueHelp: 'dir',
      help:
          'Root directory. Input paths are resolved against it. '
          'Defaults to the current directory, or the config file directory.',
    )
    ..addOption(
      'output',
      abbr: 'o',
      valueHelp: 'dir',
      help: 'Output directory for generated .dart files.',
    )
    ..addMultiOption(
      'include',
      abbr: 'I',
      valueHelp: 'dir',
      help:
          'Extra include search directories. Can be repeated. '
          'Merged with the config file value.',
    )
    ..addFlag(
      'recurse',
      defaultsTo: true,
      help:
          'When an input is a directory, scan subdirectories for .tars '
          'files.',
    )
    ..addFlag('write', defaultsTo: true, help: 'Write generated files to disk.')
    ..addFlag(
      'module-prefix',
      defaultsTo: true,
      help:
          'Prefix generated type names with module to avoid name '
          'collisions. When disabled, colliding imports are instead '
          'aliased by module name.',
    )
    ..addFlag(
      'module-subdir',
      defaultsTo: true,
      help: 'Put generated files under a subdirectory named by module.',
    );
}

void _writeUsage(StringSink sink, ArgParser parser) {
  sink.writeln('Usage:');
  sink.writeln('  tars_json_codegen <dir>');
  sink.writeln('  tars_json_codegen -f <config.json> [options]');
  sink.writeln(
    '  tars_json_codegen -i <relative-path> -o <output-dir> [options]',
  );
  sink.writeln();
  sink.writeln(
    'When <dir> is given, $defaultConfigFileName inside that directory is '
    'used as the config file.',
  );
  sink.writeln();
  sink.writeln('Options:');
  sink.writeln(parser.usage);
}

void _writeMissingOption(
  StringSink sink,
  ArgParser parser,
  String name,
  String flag,
) {
  sink.writeln(
    'Missing required option: $name (use $flag or the "$name" config key).',
  );
  sink.writeln();
  _writeUsage(sink, parser);
}

String _resolveConfigTarget(String target) {
  final normalized = p.normalize(p.absolute(target));
  final type = FileSystemEntity.typeSync(normalized);
  if (type == FileSystemEntityType.directory) {
    final found = CodegenConfig.findInDirectory(normalized);
    if (found == null) {
      throw ConfigException('No $defaultConfigFileName found in $normalized');
    }
    return found;
  }
  if (type == FileSystemEntityType.file) {
    return normalized;
  }
  throw ConfigException('Config path not found: $normalized');
}

String _resolveRoot(
  ArgResults result,
  CodegenConfig? config,
  String configDir,
) {
  final cliRoot = result.wasParsed('root')
      ? result.option('root')?.trim()
      : null;
  if (cliRoot != null && cliRoot.isNotEmpty) {
    return p.normalize(p.absolute(cliRoot));
  }

  final configRoot = config?.root;
  if (configRoot != null) {
    return _resolvePath(configDir, configRoot);
  }

  if (config != null) {
    return p.normalize(p.absolute(configDir));
  }
  return p.normalize(p.absolute(Directory.current.path));
}

String _resolvePath(String base, String value) {
  if (p.isAbsolute(value)) return p.normalize(p.absolute(value));
  return p.normalize(p.absolute(p.join(base, value)));
}

bool _resolveFlag(
  ArgResults result,
  String name,
  bool? configValue, {
  required bool defaultValue,
}) {
  if (result.wasParsed(name)) return result.flag(name);
  return configValue ?? defaultValue;
}
