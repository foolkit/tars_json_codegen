import 'package:tars_json_codegen/src/idl/ast.dart';
import 'package:tars_json_codegen/src/idl/lexer.dart';
import 'package:tars_json_codegen/src/idl/parser.dart';
import 'package:test/test.dart';

void main() {
  IdlFile parse(String src) {
    final tokens = Lexer(src).lex();
    return IdlParser('memory.tars', tokens).parse();
  }

  IdlStruct structByName(IdlFile file, String name) =>
      file.structs.where((s) => s.name == name).single;

  IdlEnum enumByName(IdlFile file, String name) =>
      file.enums.where((e) => e.name == name).single;

  IdlField fieldByName(IdlStruct s, String name) =>
      s.fields.where((f) => f.name == name).single;

  test('module with interface ends correctly', () {
    const src = '''
module M {
  struct S {
    0 optional int a;
  };
  interface I {
    int Foo();
  };
};
''';

    final file = parse(src);
    expect(file.module, 'M');
    expect(file.decls.whereType<IdlStruct>().single.name, 'S');
  });

  test('hex numbers in enum and defaults', () {
    const src = '''
module M {
  enum E {
    A = 0x01,
    B = 0x10
  };
  struct S {
    0 optional long mask = 0xffffffff;
  };
};
''';

    final file = parse(src);
    final e = enumByName(file, 'E');
    expect(e.values.map((v) => v.value).toList(), [1, 16]);

    final s = structByName(file, 'S');
    final mask = fieldByName(s, 'mask');
    final dv = mask.defaultValue;
    expect(dv, isA<IdlNumberDefault>());
    expect((dv as IdlNumberDefault).literal, '0xffffffff');
  });

  test('parses includes with or without leading #', () {
    const src = '''
#include "a.tars"
include "b.tars";
module M {
  struct S {
    0 optional int a;
  };
};
''';

    final file = parse(src);
    expect(file.includes, ['a.tars', 'b.tars']);
  });

  test('missing module throws', () {
    const src = '''
#include "a.tars";
''';
    expect(
      () => parse(src),
      throwsA(
        isA<IdlParseException>().having(
          (e) => e.message,
          'message',
          contains('missing module'),
        ),
      ),
    );
  });

  test('skips interface block with nested braces', () {
    const src = '''
module M {
  interface I {
    void Foo() { if (true) { } }
  };
  struct S {
    0 optional int a;
  };
};
''';

    final file = parse(src);
    expect(file.structs.single.name, 'S');
  });

  test('skips interface forward declaration', () {
    const src = '''
module M {
  interface I;
  struct S {
    0 optional int a;
  };
};
''';

    final file = parse(src);
    expect(file.structs.single.name, 'S');
  });

  test('skips const declarations', () {
    const src = '''
module M {
  const int X = 1;
  const string Y = "hi";
  struct S {
    0 optional int a;
  };
};
''';

    final file = parse(src);
    expect(file.structs.single.name, 'S');
  });

  test('parses struct field types and defaults', () {
    const src = r'''
module M {
  enum E { A = 1 };
  struct S {
    0 required unsigned int a = 1;
    1 optional string s = "x\n";
    2 optional bool b = true;
    3 optional vector<int> v;
    4 optional map<string, unsigned long> m;
    5 optional M2::T t = M2::V;
    6 optional E e = E::A;
  };
};
''';

    final file = parse(src);
    final s = structByName(file, 'S');

    final a = fieldByName(s, 'a');
    expect(a.requiredness, IdlRequiredness.required);
    expect(a.type, isA<IdlPrimitiveType>());
    final aType = a.type as IdlPrimitiveType;
    expect(aType.kind, IdlPrimitiveKind.int32);
    expect(aType.unsigned, true);
    expect(a.defaultValue, isA<IdlNumberDefault>());
    expect((a.defaultValue as IdlNumberDefault).literal, '1');

    final str = fieldByName(s, 's');
    expect(str.type, isA<IdlPrimitiveType>());
    expect((str.type as IdlPrimitiveType).kind, IdlPrimitiveKind.string);
    expect(str.defaultValue, isA<IdlStringDefault>());
    expect((str.defaultValue as IdlStringDefault).value, r'x\n');

    final b = fieldByName(s, 'b');
    expect(b.type, isA<IdlPrimitiveType>());
    expect((b.type as IdlPrimitiveType).kind, IdlPrimitiveKind.boolean);
    expect(b.defaultValue, const IdlBoolDefault(true));

    final v = fieldByName(s, 'v');
    expect(v.type, isA<IdlVectorType>());
    final vType = v.type as IdlVectorType;
    expect(vType.elementType, isA<IdlPrimitiveType>());
    expect(
      (vType.elementType as IdlPrimitiveType).kind,
      IdlPrimitiveKind.int32,
    );

    final m = fieldByName(s, 'm');
    expect(m.type, isA<IdlMapType>());
    final mType = m.type as IdlMapType;
    expect(mType.keyType, isA<IdlPrimitiveType>());
    expect((mType.keyType as IdlPrimitiveType).kind, IdlPrimitiveKind.string);
    expect(mType.valueType, isA<IdlPrimitiveType>());
    expect((mType.valueType as IdlPrimitiveType).kind, IdlPrimitiveKind.int64);
    expect((mType.valueType as IdlPrimitiveType).unsigned, true);

    final t = fieldByName(s, 't');
    expect(t.type, isA<IdlNamedType>());
    expect((t.type as IdlNamedType).module, 'M2');
    expect((t.type as IdlNamedType).name, 'T');
    expect(t.defaultValue, isA<IdlIdentifierDefault>());
    expect((t.defaultValue as IdlIdentifierDefault).module, 'M2');
    expect((t.defaultValue as IdlIdentifierDefault).name, 'V');

    final e = fieldByName(s, 'e');
    expect(e.type, isA<IdlNamedType>());
    expect((e.type as IdlNamedType).module, null);
    expect((e.type as IdlNamedType).name, 'E');
    expect(e.defaultValue, isA<IdlIdentifierDefault>());
    expect((e.defaultValue as IdlIdentifierDefault).module, 'E');
    expect((e.defaultValue as IdlIdentifierDefault).name, 'A');
  });

  test('parses enum auto values and negative hex', () {
    const src = '''
module M {
  enum E {
    A,
    B = 10,
    C,
    D = -1,
    E2 = -0x2,
  };
};
''';

    final file = parse(src);
    final e = enumByName(file, 'E');
    expect(e.values.map((v) => v.value).toList(), [0, 10, 11, -1, -2]);
  });

  test('nested structs do not break outer field parsing', () {
    const src = '''
module M {
  struct Outer {
    struct Inner {
      0 optional int x;
    };
    0 optional int a;
  };
};
''';

    final file = parse(src);
    final outer = structByName(file, 'Outer');
    expect(outer.fields.map((f) => f.name).toList(), ['a']);
  });
}
