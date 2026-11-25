import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tars_json_codegen/src/cli/config_file.dart';
import 'package:tars_json_codegen/src/cli/runner.dart';
import 'package:test/test.dart';

const _companyTars = '''
module company {
  struct User {
    0 optional int id;
  };
};
''';

const _otherTars = '''
module other {
  struct Item {
    0 optional int id;
  };
};
''';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('tars_json_codegen_cli_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  String path(String relative) => p.join(tempDir.path, relative);

  void writeFile(String relative, String contents) {
    final file = File(path(relative));
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(contents);
  }

  Future<({int code, String out, String err})> invoke(List<String> args) async {
    final out = StringBuffer();
    final err = StringBuffer();
    final code = await runCli(args, out: out, error: err);
    return (code: code, out: out.toString(), err: err.toString());
  }

  group('config file', () {
    test('accepts key aliases and typed values', () {
      final config = CodegenConfig.fromJson({
        'root': 'idl',
        'inputs': ['a.tars', 'sub'],
        'out_dir': 'generated',
        'includes': ['inc'],
        'recurse': false,
        'write': false,
        'module_prefix': false,
        'module-subdir': true,
      }, source: 'test.json');

      expect(config.root, 'idl');
      expect(config.inputs, ['a.tars', 'sub']);
      expect(config.output, 'generated');
      expect(config.includeDirs, ['inc']);
      expect(config.recurse, isFalse);
      expect(config.write, isFalse);
      expect(config.modulePrefix, isFalse);
      expect(config.moduleSubdir, isTrue);
    });

    test('rejects unknown keys', () {
      expect(
        () => CodegenConfig.fromJson({
          'output': 'out',
          'typo': true,
        }, source: 'test.json'),
        throwsA(
          isA<ConfigException>().having(
            (e) => e.message,
            'message',
            contains('Unknown config key "typo"'),
          ),
        ),
      );
    });

    test('rejects conflicting aliases', () {
      expect(
        () => CodegenConfig.fromJson({
          'modulePrefix': true,
          'module_prefix': false,
        }, source: 'test.json'),
        throwsA(
          isA<ConfigException>().having(
            (e) => e.message,
            'message',
            contains('Conflicting config keys'),
          ),
        ),
      );
    });
  });

  group('directory argument', () {
    test('uses tars_json_codegen.json and generates batch inputs', () async {
      writeFile('idl/company.tars', _companyTars);
      writeFile('idl/sub/other.tars', _otherTars);
      writeFile('tars_json_codegen.json', '''
{
  "root": "idl",
  "input": ["company.tars", "sub"],
  "output": "generated",
  "modulePrefix": false
}
''');

      final result = await invoke([tempDir.path]);

      expect(result.code, 0, reason: result.err);
      expect(result.out, contains('Generated 2 file(s)'));

      final companyOut = File(path('generated/company/company.dart'));
      final otherOut = File(path('generated/other/sub/other.dart'));
      expect(companyOut.existsSync(), isTrue);
      expect(otherOut.existsSync(), isTrue);
      expect(companyOut.readAsStringSync(), contains('class User'));
      expect(otherOut.readAsStringSync(), contains('class Item'));
    });

    test('fails when the directory has no config file', () async {
      writeFile('idl/company.tars', _companyTars);

      final result = await invoke([tempDir.path]);

      expect(result.code, 1);
      expect(result.err, contains('No tars_json_codegen.json found'));
    });
  });

  group('--input', () {
    test('resolves relative paths against --root', () async {
      writeFile('idl/company.tars', _companyTars);
      final outDir = path('out');

      final result = await invoke([
        '-r',
        path('idl'),
        '-i',
        'company.tars',
        '-o',
        outDir,
      ]);

      expect(result.code, 0, reason: result.err);
      final generated = File(p.join(outDir, 'company', 'company.dart'));
      expect(generated.existsSync(), isTrue);
      expect(generated.readAsStringSync(), contains('class CompanyUser'));
    });

    test('rejects absolute paths', () async {
      writeFile('idl/company.tars', _companyTars);

      final result = await invoke([
        '-r',
        path('idl'),
        '-i',
        path('idl/company.tars'),
        '-o',
        path('out'),
      ]);

      expect(result.code, 1);
      expect(result.err, contains('must be a path relative to the root'));
    });

    test('can be repeated', () async {
      writeFile('idl/company.tars', _companyTars);
      writeFile('idl/other.tars', _otherTars);

      final result = await invoke([
        '-r',
        path('idl'),
        '-i',
        'company.tars',
        '-i',
        'other.tars',
        '-o',
        path('out'),
      ]);

      expect(result.code, 0, reason: result.err);
      expect(File(path('out/company/company.dart')).existsSync(), isTrue);
      expect(File(path('out/other/other.dart')).existsSync(), isTrue);
    });
  });

  group('option precedence', () {
    test('CLI options override config file values', () async {
      writeFile('idl/company.tars', _companyTars);
      writeFile('idl/other.tars', _otherTars);
      writeFile('tars_json_codegen.json', '''
{
  "root": "idl",
  "input": ["company.tars", "other.tars"],
  "output": "from_config"
}
''');

      final result = await invoke([
        tempDir.path,
        '-o',
        path('cli_out'),
        '--no-module-prefix',
      ]);

      expect(result.code, 0, reason: result.err);
      expect(result.out, contains('Generated 2 file(s)'));
      expect(Directory(path('from_config')).existsSync(), isFalse);

      final generated = File(path('cli_out/company/company.dart'));
      expect(generated.readAsStringSync(), contains('class User'));
      expect(
        generated.readAsStringSync(),
        isNot(contains('class CompanyUser')),
      );
    });

    test('CLI --input replaces config inputs', () async {
      writeFile('idl/company.tars', _companyTars);
      writeFile('idl/other.tars', _otherTars);
      writeFile('tars_json_codegen.json', '''
{
  "root": "idl",
  "input": ["company.tars", "other.tars"],
  "output": "out"
}
''');

      final result = await invoke([tempDir.path, '-i', 'company.tars']);

      expect(result.code, 0, reason: result.err);
      expect(result.out, contains('Generated 1 file(s)'));
      expect(File(path('out/company/company.dart')).existsSync(), isTrue);
      expect(File(path('out/other/sub/other.dart')).existsSync(), isFalse);
    });
  });
}
