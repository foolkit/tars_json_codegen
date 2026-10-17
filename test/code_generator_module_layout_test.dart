import 'package:path/path.dart' as p;
import 'package:tars_json_codegen/src/codegen/code_generator.dart';
import 'package:tars_json_codegen/src/idl/ast.dart';
import 'package:tars_json_codegen/src/idl/idl_loader.dart';
import 'package:tars_json_codegen/src/idl/lexer.dart';
import 'package:tars_json_codegen/src/idl/parser.dart';
import 'package:test/test.dart';

void main() {
  IdlFile parse({required String filePath, required String src}) {
    final tokens = Lexer(src).lex();
    return IdlParser(filePath, tokens).parse();
  }

  test('moduleAsSubdir controls output path layout', () {
    const src = '''
module M {
  struct S {
    0 optional int a;
  };
};
''';

    final root = p.normalize(p.absolute('test', '_root'));
    final outRoot = p.normalize(p.absolute('test', '_out'));
    final filePath = p.join(root, 'a.tars');
    final file = parse(filePath: filePath, src: src);

    final loaded = LoadedIdl(files: {filePath: file});

    final g1 = CodeGenerator(moduleAsSubdir: true);
    final o1 = g1.generateAll(loaded, outputRoot: outRoot, rootForRelativize: root);
    expect(o1.single.outputPath, p.normalize(p.absolute(p.join(outRoot, 'M', 'a.dart'))));

    final g2 = CodeGenerator(moduleAsSubdir: false);
    final o2 = g2.generateAll(loaded, outputRoot: outRoot, rootForRelativize: root);
    expect(o2.single.outputPath, p.normalize(p.absolute(p.join(outRoot, 'a.dart'))));
  });

  test('module-prefix controls generated type names', () {
    const src = '''
module M {
  struct User {
    0 optional int id;
  };
};
''';

    final root = p.normalize(p.absolute('test', '_root'));
    final outRoot = p.normalize(p.absolute('test', '_out'));
    final filePath = p.join(root, 'a.tars');
    final file = parse(filePath: filePath, src: src);
    final loaded = LoadedIdl(files: {filePath: file});

    final g1 = CodeGenerator(prefixWithModule: true, moduleAsSubdir: false);
    final o1 = g1.generateAll(loaded, outputRoot: outRoot, rootForRelativize: root);
    expect(o1.single.contents, contains('class MUser'));

    final g2 = CodeGenerator(prefixWithModule: false, moduleAsSubdir: false);
    final o2 = g2.generateAll(loaded, outputRoot: outRoot, rootForRelativize: root);
    expect(o2.single.contents, contains('class User'));
    expect(o2.single.contents, isNot(contains('class MUser')));
  });

  test('imports resolve across module subdirectories', () {
    const srcA = '''
module M {
  struct A {
    0 optional N::B b;
  };
};
''';
    const srcB = '''
module N {
  struct B {
    0 optional int x;
  };
};
''';

    final root = p.normalize(p.absolute('test', '_root'));
    final outRoot = p.normalize(p.absolute('test', '_out'));
    final aPath = p.join(root, 'a.tars');
    final bPath = p.join(root, 'b.tars');
    final aFile = parse(filePath: aPath, src: srcA);
    final bFile = parse(filePath: bPath, src: srcB);

    final loaded = LoadedIdl(files: {aPath: aFile, bPath: bFile});
    final g = CodeGenerator(prefixWithModule: true, moduleAsSubdir: true);
    final outputs = g.generateAll(loaded, outputRoot: outRoot, rootForRelativize: root);

    final aOut = outputs.singleWhere((o) => p.basename(o.outputPath) == 'a.dart');
    expect(aOut.contents, contains("import '../N/b.dart';"));
    expect(aOut.contents, contains('final NB? b;'));
  });
}
