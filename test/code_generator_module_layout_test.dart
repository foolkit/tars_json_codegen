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
    final o1 = g1.generateAll(
      loaded,
      outputRoot: outRoot,
      rootForRelativize: root,
    );
    expect(
      o1.single.outputPath,
      p.normalize(p.absolute(p.join(outRoot, 'M', 'a.dart'))),
    );

    final g2 = CodeGenerator(moduleAsSubdir: false);
    final o2 = g2.generateAll(
      loaded,
      outputRoot: outRoot,
      rootForRelativize: root,
    );
    expect(
      o2.single.outputPath,
      p.normalize(p.absolute(p.join(outRoot, 'a.dart'))),
    );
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
    final o1 = g1.generateAll(
      loaded,
      outputRoot: outRoot,
      rootForRelativize: root,
    );
    expect(o1.single.contents, contains('class MUser'));

    final g2 = CodeGenerator(prefixWithModule: false, moduleAsSubdir: false);
    final o2 = g2.generateAll(
      loaded,
      outputRoot: outRoot,
      rootForRelativize: root,
    );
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
    final outputs = g.generateAll(
      loaded,
      outputRoot: outRoot,
      rootForRelativize: root,
    );

    final aOut = outputs.singleWhere(
      (o) => p.basename(o.outputPath) == 'a.dart',
    );
    expect(aOut.contents, contains("import '../N/b.dart';"));
    expect(aOut.contents, contains('final NB? b;'));
  });

  group('module import alias', () {
    test('aliases a conflicting import when module prefix is disabled', () {
      const srcFoo = '''
module foo {
  struct Foo {
    0 optional string tid;
  };
};
''';
      const srcBar = '''
module bar {
  struct Foo {
    0 optional string tid;
  };
  struct Bar {
    0 optional Foo foo1;
    1 optional foo::Foo foo2;
  };
};
''';

      final root = p.normalize(p.absolute('test', '_root'));
      final outRoot = p.normalize(p.absolute('test', '_out'));
      final fooPath = p.join(root, 'foo.tars');
      final barPath = p.join(root, 'bar.tars');
      final loaded = LoadedIdl(
        files: {
          fooPath: parse(filePath: fooPath, src: srcFoo),
          barPath: parse(filePath: barPath, src: srcBar),
        },
      );

      final g = CodeGenerator(prefixWithModule: false, moduleAsSubdir: true);
      final outputs = g.generateAll(
        loaded,
        outputRoot: outRoot,
        rootForRelativize: root,
      );

      final barOut = outputs.singleWhere(
        (o) => p.basename(o.outputPath) == 'bar.dart',
      );
      expect(barOut.contents, contains('class Foo {'));
      expect(barOut.contents, contains("import '../foo/foo.dart' as foo;"));
      expect(barOut.contents, contains('final Foo? foo1;'));
      expect(barOut.contents, contains('final foo.Foo? foo2;'));
      expect(barOut.contents, isNot(contains('final Foo? foo2;')));
    });

    test('keeps a plain import when names do not clash', () {
      const srcBaz = '''
module baz {
  struct Qux {
    0 optional int id;
  };
};
''';
      const srcBar = '''
module bar {
  struct Bar {
    0 optional baz::Qux qux;
  };
};
''';

      final root = p.normalize(p.absolute('test', '_root'));
      final outRoot = p.normalize(p.absolute('test', '_out'));
      final bazPath = p.join(root, 'baz.tars');
      final barPath = p.join(root, 'bar.tars');
      final loaded = LoadedIdl(
        files: {
          bazPath: parse(filePath: bazPath, src: srcBaz),
          barPath: parse(filePath: barPath, src: srcBar),
        },
      );

      final g = CodeGenerator(prefixWithModule: false, moduleAsSubdir: true);
      final outputs = g.generateAll(
        loaded,
        outputRoot: outRoot,
        rootForRelativize: root,
      );

      final barOut = outputs.singleWhere(
        (o) => p.basename(o.outputPath) == 'bar.dart',
      );
      expect(barOut.contents, contains("import '../baz/baz.dart';"));
      expect(barOut.contents, isNot(contains(' as baz;')));
      expect(barOut.contents, contains('final Qux? qux;'));
    });

    test('module prefix avoids aliases', () {
      const srcFoo = '''
module foo {
  struct Foo {
    0 optional string tid;
  };
};
''';
      const srcBar = '''
module bar {
  struct Bar {
    0 optional foo::Foo foo;
  };
};
''';

      final root = p.normalize(p.absolute('test', '_root'));
      final outRoot = p.normalize(p.absolute('test', '_out'));
      final fooPath = p.join(root, 'foo.tars');
      final barPath = p.join(root, 'bar.tars');
      final loaded = LoadedIdl(
        files: {
          fooPath: parse(filePath: fooPath, src: srcFoo),
          barPath: parse(filePath: barPath, src: srcBar),
        },
      );

      final g = CodeGenerator(prefixWithModule: true, moduleAsSubdir: true);
      final outputs = g.generateAll(
        loaded,
        outputRoot: outRoot,
        rootForRelativize: root,
      );

      final barOut = outputs.singleWhere(
        (o) => p.basename(o.outputPath) == 'bar.dart',
      );
      expect(barOut.contents, contains("import '../foo/foo.dart';"));
      expect(barOut.contents, isNot(contains(' as foo;')));
      expect(barOut.contents, contains('final FooFoo? foo;'));
    });
  });

  group('files without declarations', () {
    const srcInterfaceOnly = '''
module api {
  interface DeviceGeneral {
    int Register(string deviceID);
  };
};
''';

    test('are not generated', () {
      const srcModel = '''
module model {
  struct S {
    0 optional int id;
  };
};
''';

      final root = p.normalize(p.absolute('test', '_root'));
      final outRoot = p.normalize(p.absolute('test', '_out'));
      final apiPath = p.join(root, 'api.tars');
      final modelPath = p.join(root, 'model.tars');
      final loaded = LoadedIdl(
        files: {
          apiPath: parse(filePath: apiPath, src: srcInterfaceOnly),
          modelPath: parse(filePath: modelPath, src: srcModel),
        },
      );

      final g = CodeGenerator(moduleAsSubdir: true);
      final outputs = g.generateAll(
        loaded,
        outputRoot: outRoot,
        rootForRelativize: root,
      );

      expect(outputs, hasLength(1));
      final modelOut = outputs.single;
      expect(
        modelOut.outputPath,
        p.normalize(p.absolute(p.join(outRoot, 'model', 'model.dart'))),
      );
      expect(modelOut.contents, isNot(contains('api')));
    });

    test('produce no output when all inputs are interfaces', () {
      final root = p.normalize(p.absolute('test', '_root'));
      final outRoot = p.normalize(p.absolute('test', '_out'));
      final apiPath = p.join(root, 'api.tars');
      final loaded = LoadedIdl(
        files: {apiPath: parse(filePath: apiPath, src: srcInterfaceOnly)},
      );

      final g = CodeGenerator(moduleAsSubdir: true);
      final outputs = g.generateAll(
        loaded,
        outputRoot: outRoot,
        rootForRelativize: root,
      );

      expect(outputs, isEmpty);
    });
  });
}
