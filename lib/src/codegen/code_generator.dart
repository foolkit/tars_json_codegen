import 'package:path/path.dart' as p;

import '../idl/ast.dart';
import '../idl/idl_loader.dart';

final class GeneratedFile {
  const GeneratedFile({required this.outputPath, required this.contents});

  final String outputPath;
  final String contents;
}

enum IdlDeclKind { struct, enumType }

final class _QualifiedType {
  const _QualifiedType(this.module, this.name);

  final String module;
  final String name;

  @override
  int get hashCode => Object.hash(module, name);

  @override
  bool operator ==(Object other) =>
      other is _QualifiedType && other.module == module && other.name == name;
}

final class _TypeDef {
  const _TypeDef({
    required this.kind,
    required this.filePath,
    required this.dartName,
  });

  final IdlDeclKind kind;
  final String filePath;
  final String dartName;
}

final class CodeGenerator {
  CodeGenerator({this.prefixWithModule = true, this.moduleAsSubdir = true});

  final bool prefixWithModule;
  final bool moduleAsSubdir;

  List<GeneratedFile> generateAll(
    LoadedIdl loaded, {
    required String outputRoot,
    required String rootForRelativize,
  }) {
    final index = _buildIndex(loaded.files);
    final out = <GeneratedFile>[];
    for (final file in loaded.files.values) {
      final outputPath = _outputPathFor(
        tarsFilePath: file.path,
        module: file.module,
        outputRoot: outputRoot,
        rootForRelativize: rootForRelativize,
      );
      final contents = _generateFile(
        file,
        loaded.files,
        index,
        outputPath,
        outputRoot,
        rootForRelativize,
      );
      out.add(GeneratedFile(outputPath: outputPath, contents: contents));
    }
    out.sort((a, b) => a.outputPath.compareTo(b.outputPath));
    return out;
  }

  Map<_QualifiedType, _TypeDef> _buildIndex(Map<String, IdlFile> files) {
    final index = <_QualifiedType, _TypeDef>{};
    for (final f in files.values) {
      for (final e in f.enums) {
        final key = _QualifiedType(f.module, e.name);
        if (index.containsKey(key)) {
          throw StateError(
            'duplicate type ${f.module}::${e.name} in ${f.path}',
          );
        }
        index[key] = _TypeDef(
          kind: IdlDeclKind.enumType,
          filePath: f.path,
          dartName: _dartTypeName(module: f.module, name: e.name),
        );
      }
      for (final s in f.structs) {
        final key = _QualifiedType(f.module, s.name);
        if (index.containsKey(key)) {
          throw StateError(
            'duplicate type ${f.module}::${s.name} in ${f.path}',
          );
        }
        index[key] = _TypeDef(
          kind: IdlDeclKind.struct,
          filePath: f.path,
          dartName: _dartTypeName(module: f.module, name: s.name),
        );
      }
    }
    return index;
  }

  String _generateFile(
    IdlFile file,
    Map<String, IdlFile> allFiles,
    Map<_QualifiedType, _TypeDef> index,
    String outputPath,
    String outputRoot,
    String rootForRelativize,
  ) {
    final partName = '${p.basenameWithoutExtension(outputPath)}.g.dart';
    final imports = _collectImports(
      file,
      allFiles,
      index,
      outputPath,
      outputRoot,
      rootForRelativize,
    );

    final sb = StringBuffer();
    sb.writeln("import 'package:json_annotation/json_annotation.dart';");
    for (final imp in imports) {
      sb.writeln("import '$imp';");
    }
    sb.writeln("part '$partName';");
    sb.writeln();

    for (final e in file.enums) {
      final def = index[_QualifiedType(file.module, e.name)]!;
      sb.writeln(_renderEnum(def.dartName, e));
      sb.writeln();
    }

    for (final s in file.structs) {
      final def = index[_QualifiedType(file.module, s.name)]!;
      sb.writeln(
        _renderStruct(
          file: file,
          className: def.dartName,
          struct: s,
          index: index,
        ),
      );
      sb.writeln();
    }

    return sb.toString();
  }

  List<String> _collectImports(
    IdlFile file,
    Map<String, IdlFile> allFiles,
    Map<_QualifiedType, _TypeDef> index,
    String outputPath,
    String outputRoot,
    String rootForRelativize,
  ) {
    final neededFiles = <String>{};

    void visitType(IdlTypeRef type) {
      type.when(
        primitive: (_) {},
        named: (t) {
          final module = t.module ?? file.module;
          final def = index[_QualifiedType(module, t.name)];
          if (def == null) return;
          if (def.filePath != file.path) neededFiles.add(def.filePath);
        },
        vector: (t) => visitType(t.elementType),
        map: (t) {
          visitType(t.keyType);
          visitType(t.valueType);
        },
      );
    }

    for (final s in file.structs) {
      for (final f in s.fields) {
        visitType(f.type);
      }
    }

    final imports = <String>[];
    for (final depTarsPath in neededFiles.toList()..sort()) {
      final depFile = allFiles[depTarsPath];
      if (depFile == null) continue;
      final depOutPath = _outputPathFor(
        tarsFilePath: depTarsPath,
        module: depFile.module,
        outputRoot: outputRoot,
        rootForRelativize: rootForRelativize,
      );
      imports.add(_dartImportPath(from: outputPath, to: depOutPath));
    }
    return imports;
  }

  String _renderEnum(String dartName, IdlEnum e) {
    final sb = StringBuffer();
    sb.writeln("@JsonEnum(valueField: 'value')");
    sb.writeln('enum $dartName {');
    for (var i = 0; i < e.values.length; i++) {
      final v = e.values[i];
      final sep = i == e.values.length - 1 ? ';' : ',';
      sb.writeln('  ${_dartSafeIdentifier(v.name)}(${v.value})$sep');
    }
    sb.writeln();
    sb.writeln('  const $dartName(this.value);');
    sb.writeln();
    sb.writeln('  final int value;');
    sb.writeln('}');
    return sb.toString();
  }

  String _renderStruct({
    required IdlFile file,
    required String className,
    required IdlStruct struct,
    required Map<_QualifiedType, _TypeDef> index,
  }) {
    final sb = StringBuffer();
    sb.writeln('@JsonSerializable(explicitToJson: true)');
    sb.writeln('class $className {');

    final fieldInfos = <_FieldInfo>[];
    for (final f in struct.fields) {
      fieldInfos.add(_fieldInfo(file, f, index));
    }

    for (final fi in fieldInfos) {
      for (final ann in fi.annotations) {
        sb.writeln('  $ann');
      }
      sb.writeln('  final ${fi.dartType} ${fi.dartName};');
    }
    sb.writeln();

    sb.write('  const $className({');
    if (fieldInfos.isNotEmpty) sb.writeln();
    for (final fi in fieldInfos) {
      sb.writeln('    ${fi.ctorParam},');
    }
    sb.writeln('  });');
    sb.writeln();

    sb.writeln(
      '  factory $className.fromJson(Map<String, dynamic> json) => _\$$className'
      'FromJson(json);',
    );
    sb.writeln(
      '  Map<String, dynamic> toJson() => _\$$className'
      'ToJson(this);',
    );
    sb.writeln('}');
    return sb.toString();
  }

  _FieldInfo _fieldInfo(
    IdlFile file,
    IdlField field,
    Map<_QualifiedType, _TypeDef> index,
  ) {
    final rawName = field.name;
    final safeName = _dartSafeIdentifier(rawName);
    final annotations = <String>[];

    if (safeName != rawName) {
      annotations.add("@JsonKey(name: '$rawName')");
    }

    final defaultLiteral = _defaultLiteral(file, field, index);
    if (defaultLiteral != null) {
      annotations.add('@JsonKey(defaultValue: $defaultLiteral)');
    }

    final baseType = _dartType(file, field.type, index);
    final isRequired = field.requiredness == IdlRequiredness.required;
    final dartType = isRequired ? baseType : '$baseType?';
    final ctorParam = isRequired ? 'required this.$safeName' : 'this.$safeName';

    return _FieldInfo(
      dartName: safeName,
      dartType: dartType,
      annotations: annotations,
      ctorParam: ctorParam,
    );
  }

  String? _defaultLiteral(
    IdlFile file,
    IdlField field,
    Map<_QualifiedType, _TypeDef> index,
  ) {
    final dv = field.defaultValue;
    if (dv == null) return null;

    return switch (dv) {
      final IdlNumberDefault n => n.literal,
      final IdlBoolDefault b => b.value ? 'true' : 'false',
      final IdlStringDefault s => "'${s.value.replaceAll("'", "\\'")}'",
      final IdlIdentifierDefault id => _defaultIdentifierLiteral(
        file,
        field,
        id,
        index,
      ),
    };
  }

  String? _defaultIdentifierLiteral(
    IdlFile file,
    IdlField field,
    IdlIdentifierDefault identifier,
    Map<_QualifiedType, _TypeDef> index,
  ) {
    final ft = field.type;
    if (ft is! IdlNamedType) return null;
    final enumModule = ft.module ?? file.module;
    final enumDef = index[_QualifiedType(enumModule, ft.name)];
    if (enumDef == null || enumDef.kind != IdlDeclKind.enumType) return null;

    final memberName = _dartSafeIdentifier(identifier.name);
    return '${enumDef.dartName}.$memberName';
  }

  String _dartType(
    IdlFile file,
    IdlTypeRef type,
    Map<_QualifiedType, _TypeDef> index,
  ) {
    return type.when(
      primitive: (t) => switch (t.kind) {
        IdlPrimitiveKind.boolean => 'bool',
        IdlPrimitiveKind.byte => 'int',
        IdlPrimitiveKind.shortInt => 'int',
        IdlPrimitiveKind.int32 => 'int',
        IdlPrimitiveKind.int64 => 'int',
        IdlPrimitiveKind.float32 => 'double',
        IdlPrimitiveKind.float64 => 'double',
        IdlPrimitiveKind.string => 'String',
      },
      named: (t) {
        final module = t.module ?? file.module;
        final def = index[_QualifiedType(module, t.name)];
        if (def == null) return _dartSafeTypeName(t.name);
        return def.dartName;
      },
      vector: (t) => 'List<${_dartType(file, t.elementType, index)}>',
      map: (t) =>
          'Map<${_dartType(file, t.keyType, index)}, ${_dartType(file, t.valueType, index)}>',
    );
  }

  String _dartTypeName({required String module, required String name}) {
    final type = _dartSafeTypeName(name);
    if (!prefixWithModule) return type;
    final modulePart = _pascalCase(module);
    return _dartSafeTypeName('$modulePart$type');
  }

  String _outputPathFor({
    required String tarsFilePath,
    required String module,
    required String outputRoot,
    required String rootForRelativize,
  }) {
    final rel = p.relative(tarsFilePath, from: rootForRelativize);
    final relNorm = rel.startsWith('..') ? p.basename(tarsFilePath) : rel;
    final dartRel = p.setExtension(relNorm, '.dart');
    final dartRelWithModule = moduleAsSubdir ? p.join(module, dartRel) : dartRel;
    return p.normalize(p.absolute(p.join(outputRoot, dartRelWithModule)));
  }

  String _dartImportPath({required String from, required String to}) {
    final rel = p.relative(to, from: p.dirname(from));
    var normalized = p.posix.normalize(rel.replaceAll('\\', '/'));
    if (!normalized.startsWith('.')) normalized = './$normalized';
    return normalized;
  }

  String _pascalCase(String s) {
    final parts = s.split(RegExp(r'[^A-Za-z0-9]+')).where((p) => p.isNotEmpty);
    return parts.map((p) => p[0].toUpperCase() + p.substring(1)).join();
  }

  String _dartSafeIdentifier(String s) {
    final id = s.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '_');
    final start = RegExp(r'^[A-Za-z_]').hasMatch(id) ? id : '_$id';
    if (_dartKeywords.contains(start)) return '${start}_';
    return start;
  }

  String _dartSafeTypeName(String s) {
    final start = _dartSafeIdentifier(s);
    if (start.startsWith('_')) return 'T${start.substring(1)}';
    return start;
  }

  static const _dartKeywords = {
    'abstract',
    'as',
    'assert',
    'async',
    'await',
    'base',
    'break',
    'case',
    'catch',
    'class',
    'const',
    'continue',
    'covariant',
    'default',
    'deferred',
    'do',
    'dynamic',
    'else',
    'enum',
    'export',
    'extends',
    'external',
    'factory',
    'false',
    'final',
    'finally',
    'for',
    'Function',
    'get',
    'hide',
    'if',
    'implements',
    'import',
    'in',
    'interface',
    'is',
    'late',
    'library',
    'mixin',
    'new',
    'null',
    'on',
    'operator',
    'part',
    'required',
    'rethrow',
    'return',
    'sealed',
    'set',
    'show',
    'static',
    'super',
    'switch',
    'sync',
    'this',
    'throw',
    'true',
    'try',
    'type',
    'typedef',
    'var',
    'void',
    'when',
    'while',
    'with',
    'yield',
  };
}

final class _FieldInfo {
  const _FieldInfo({
    required this.dartName,
    required this.dartType,
    required this.annotations,
    required this.ctorParam,
  });

  final String dartName;
  final String dartType;
  final List<String> annotations;
  final String ctorParam;
}
