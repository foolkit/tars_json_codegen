import 'dart:io';

import 'package:args/args.dart';
import 'package:path/path.dart' as p;

import 'package:tars_json_codegen/src/codegen/code_generator.dart';
import 'package:tars_json_codegen/src/idl/idl_loader.dart';

Future<void> main(List<String> args) async {
  final parser = ArgParser()
    ..addFlag(
      'help',
      abbr: 'h',
      negatable: false,
      help: 'Show usage information.',
    )
    ..addOption(
      'input',
      abbr: 'i',
      help: 'Input .tars file or directory (required).',
    )
    ..addOption(
      'root',
      abbr: 'r',
      help: 'Root directory used to resolve output relative paths and includes.',
    )
    ..addOption(
      'output',
      abbr: 'o',
      help: 'Output directory for generated .dart files (required).',
    )
    ..addMultiOption(
      'include',
      abbr: 'I',
      help: 'Extra include search directories. Can be repeated.',
      valueHelp: 'dir',
    )
    ..addFlag(
      'recurse',
      defaultsTo: true,
      help: 'When input is a directory, scan subdirectories for .tars files.',
    )
    ..addFlag(
      'write',
      defaultsTo: true,
      help: 'Write generated files to disk.',
    )
    ..addFlag(
      'module-prefix',
      defaultsTo: true,
      help: 'Prefix generated type names with module to avoid name collisions.',
    )
    ..addFlag(
      'module-subdir',
      defaultsTo: true,
      help: 'Put generated files under a subdirectory named by module.',
    );

  ArgResults result;
  try {
    result = parser.parse(args);
  } catch (e) {
    stderr.writeln(e.toString());
    stderr.writeln();
    stderr.writeln('Usage: tars_json_codegen [options]');
    stderr.writeln(parser.usage);
    exitCode = 1;
    return;
  }

  if (args.isEmpty || result.flag('help')) {
    stdout.writeln('Usage: tars_json_codegen [options]');
    stdout.writeln(parser.usage);
    return;
  }

  final input = result.option('input');
  final output = result.option('output');

  if (input == null || output == null) {
    stderr.writeln('Missing required options: --input and --output are required.');
    stderr.writeln();
    stderr.writeln('Usage: tars_json_codegen [options]');
    stderr.writeln(parser.usage);
    exitCode = 1;
    return;
  }

  final rootOpt = result.option('root');
  final recurse = result.flag('recurse');
  final includeDirs = (result.multiOption('include')).where((e) => e.trim().isNotEmpty).toList();
  final modulePrefix = result.flag('module-prefix');
  final moduleSubdir = result.flag('module-subdir');

  final inputAbs = p.normalize(p.absolute(input));
  final outputAbs = p.normalize(p.absolute(output));
  final inputEntityType = FileSystemEntity.typeSync(inputAbs);
  if (inputEntityType == FileSystemEntityType.notFound) {
    stderr.writeln('Input not found: $inputAbs');
    exitCode = 2;
    return;
  }

  final rootAbs = rootOpt == null || rootOpt.trim().isEmpty ? null : p.normalize(p.absolute(rootOpt));
  final rootForRelativize = rootAbs ??
      (inputEntityType == FileSystemEntityType.directory ? inputAbs : p.dirname(inputAbs));

  final loader = IdlLoader(
    rootPath: rootForRelativize,
    extraIncludeDirs: includeDirs.map((d) => p.normalize(p.absolute(d))).toList(),
    recurse: recurse,
  );

  final parsed = await loader.loadAll(entryPath: inputAbs);
  final generator = CodeGenerator(prefixWithModule: modulePrefix, moduleAsSubdir: moduleSubdir);
  final outputs = generator.generateAll(parsed, outputRoot: outputAbs, rootForRelativize: rootForRelativize);

  if (result.flag('write')) {
    for (final out in outputs) {
      await Directory(p.dirname(out.outputPath)).create(recursive: true);
      await File(out.outputPath).writeAsString(out.contents);
    }
  }

  stdout.writeln('Generated ${outputs.length} file(s) into $outputAbs');
}
