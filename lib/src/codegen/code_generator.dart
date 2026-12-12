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

/// A single `import` line in a generated file.
final class _ImportSpec {
  const _ImportSpec({
    required this.dartPath,
    this.alias,
    this.hide = const <String>[],
  });

  final String dartPath;

  /// Import prefix, e.g. `foo` for `import '...' as foo;`.
  final String? alias;

  /// Names hidden from an unaliased import, e.g. `hide Config`.
  final List<String> hide;
}

final class _Dependency {
  _Dependency({
    required this.path,
    required this.file,
    required this.declared,
    required this.refs,
  });

  final String path;
  final IdlFile file;

  /// All top-level type names declared by [file].
  final Set<String> declared;

  /// Type names declared by [file] that the current file actually uses.
  final Set<String> refs;
}

/// Import plan for one generated file.
///
/// [names] maps qualified types to the identifier that should be used when
/// referring to them inside the generated library: local types stay as-is,
/// while imported types may be prefixed with an import alias.
final class _ImportPlan {
  const _ImportPlan({required this.imports, required this.names});

  final List<_ImportSpec> imports;
  final Map<_QualifiedType, String> names;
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
      // Files that only contain interfaces/consts (and therefore no struct or
      // enum declarations) would generate an empty Dart file with a dangling
      // `part` directive. Skip them entirely; since imports are derived from
      // referenced declarations, no other file imports them either.
      if (file.structs.isEmpty && file.enums.isEmpty) continue;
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
    final plan = _planImports(
      file,
      allFiles,
      index,
      outputPath,
      outputRoot,
      rootForRelativize,
    );

    final sb = StringBuffer();
    sb.writeln("import 'package:json_annotation/json_annotation.dart';");
    for (final imp in plan.imports) {
      final alias = imp.alias == null ? '' : ' as ${imp.alias}';
      final hide = imp.hide.isEmpty ? '' : ' hide ${imp.hide.join(', ')}';
      sb.writeln("import '${imp.dartPath}'$alias$hide;");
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
          names: plan.names,
        ),
      );
      sb.writeln();
    }

    return sb.toString();
  }

  _ImportPlan _planImports(
    IdlFile file,
    Map<String, IdlFile> allFiles,
    Map<_QualifiedType, _TypeDef> index,
    String outputPath,
    String outputRoot,
    String rootForRelativize,
  ) {
    final refsByFile = <String, Set<_QualifiedType>>{};

    void visitType(IdlTypeRef type) {
      type.when(
        primitive: (_) {},
        named: (t) {
          final module = t.module ?? file.module;
          final key = _QualifiedType(module, t.name);
          final def = index[key];
          if (def == null) return;
          if (def.filePath != file.path) {
            refsByFile
                .putIfAbsent(def.filePath, () => <_QualifiedType>{})
                .add(key);
          }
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

    final localNames = _declaredTypeNames(file);

    final deps = <_Dependency>[];
    for (final depTarsPath in refsByFile.keys.toList()..sort()) {
      final depFile = allFiles[depTarsPath];
      if (depFile == null) continue;
      deps.add(
        _Dependency(
          path: depTarsPath,
          file: depFile,
          declared: _declaredTypeNames(depFile),
          refs: {for (final k in refsByFile[depTarsPath]!) index[k]!.dartName},
        ),
      );
    }

    // A dependency must be aliased when a type we use from it clashes with a
    // declaration of the current library: a local name cannot be hidden.
    final aliased = <String>{
      for (final d in deps)
        if (d.refs.any(localNames.contains)) d.path,
    };

    // At most one plain import may expose a given name. When several
    // dependencies are used for the same type name, keep the first one plain
    // and alias the rest.
    final refsByName = <String, List<String>>{};
    for (final d in deps) {
      for (final n in d.refs) {
        refsByName.putIfAbsent(n, () => <String>[]).add(d.path);
      }
    }
    for (final paths in refsByName.values) {
      final plain = paths.where((p) => !aliased.contains(p)).toList()..sort();
      for (var i = 1; i < plain.length; i++) {
        aliased.add(plain[i]);
      }
    }

    final plainDeps = <_Dependency>[
      for (final d in deps)
        if (!aliased.contains(d.path)) d,
    ];

    // Decide which dependency owns each exposed name. A dependency that
    // actually uses the name wins over one that merely declares it; the
    // latter can hide the name instead of forcing an alias on the former.
    final exposerByName = <String, String>{};
    for (final d in plainDeps) {
      for (final n in d.declared) {
        if (localNames.contains(n)) continue;
        exposerByName.putIfAbsent(n, () => d.path);
      }
    }
    for (final d in plainDeps) {
      for (final n in d.refs) {
        exposerByName[n] = d.path;
      }
    }

    final hiddenByDep = <String, Set<String>>{};
    final visibleNames = <String>{...localNames};
    for (final d in plainDeps) {
      final hidden = <String>{
        for (final n in d.declared)
          if (localNames.contains(n) || exposerByName[n] != d.path) n,
      };
      hiddenByDep[d.path] = hidden;
      visibleNames.addAll(d.declared.difference(hidden));
    }

    final aliases = <String, String>{};
    for (final d in deps) {
      if (!aliased.contains(d.path)) continue;
      aliases[d.path] = _uniqueImportAlias(d.file.module, visibleNames);
    }

    final names = <_QualifiedType, String>{};
    final imports = <_ImportSpec>[];
    for (final d in deps) {
      final keys = refsByFile[d.path]!;
      final alias = aliases[d.path];
      if (alias != null) {
        for (final k in keys) {
          names[k] = '$alias.${index[k]!.dartName}';
        }
      } else {
        for (final k in keys) {
          names[k] = index[k]!.dartName;
        }
      }

      final depOutPath = _outputPathFor(
        tarsFilePath: d.path,
        module: d.file.module,
        outputRoot: outputRoot,
        rootForRelativize: rootForRelativize,
      );
      var hide = const <String>[];
      if (alias == null) {
        hide = (hiddenByDep[d.path] ?? const <String>{}).toList()..sort();
      }
      imports.add(
        _ImportSpec(
          dartPath: _dartImportPath(from: outputPath, to: depOutPath),
          alias: alias,
          hide: hide,
        ),
      );
    }
    return _ImportPlan(imports: imports, names: names);
  }

  Set<String> _declaredTypeNames(IdlFile file) {
    return <String>{
      for (final e in file.enums)
        _dartTypeName(module: file.module, name: e.name),
      for (final s in file.structs)
        _dartTypeName(module: file.module, name: s.name),
    };
  }

  String _uniqueImportAlias(String module, Set<String> usedNames) {
    final base = _dartSafeIdentifier(module);
    var candidate = base;
    var index = 2;
    while (usedNames.contains(candidate)) {
      candidate = '$base$index';
      index++;
    }
    usedNames.add(candidate);
    return candidate;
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
    required Map<_QualifiedType, String> names,
  }) {
    final sb = StringBuffer();
    sb.writeln('@JsonSerializable(explicitToJson: true)');
    sb.writeln('class $className {');

    // Identifiers used in field type annotations / enum defaults are visible
    // inside the class body. A field with the same name would shadow (and
    // break) them, so such fields get a `_` suffix.
    final reserved = <String>{className};
    for (final f in struct.fields) {
      _collectTypeIdentifiers(f.type, file, index, names, reserved);
      _collectDefaultIdentifiers(f, file, index, names, reserved);
    }

    final fieldNames = <String>[];
    final usedFieldNames = <String>{};
    for (final f in struct.fields) {
      var name = _dartSafeIdentifier(f.name);
      while (reserved.contains(name) || usedFieldNames.contains(name)) {
        name = '${name}_';
      }
      usedFieldNames.add(name);
      fieldNames.add(name);
    }

    final fieldInfos = <_FieldInfo>[];
    for (var i = 0; i < struct.fields.length; i++) {
      fieldInfos.add(
        _fieldInfo(file, struct.fields[i], index, names, fieldNames[i]),
      );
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
    Map<_QualifiedType, String> names,
    String safeName,
  ) {
    final rawName = field.name;
    final annotations = <String>[];

    final defaultLiteral = _defaultLiteral(file, field, index, names);
    final jsonKeyArgs = <String>[
      if (safeName != rawName) "name: '$rawName'",
      if (defaultLiteral != null) 'defaultValue: $defaultLiteral',
    ];
    if (jsonKeyArgs.isNotEmpty) {
      annotations.add('@JsonKey(${jsonKeyArgs.join(', ')})');
    }

    final baseType = _dartType(file, field.type, index, names);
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
    Map<_QualifiedType, String> names,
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
        names,
      ),
    };
  }

  String? _defaultIdentifierLiteral(
    IdlFile file,
    IdlField field,
    IdlIdentifierDefault identifier,
    Map<_QualifiedType, _TypeDef> index,
    Map<_QualifiedType, String> names,
  ) {
    final ft = field.type;
    if (ft is! IdlNamedType) return null;
    final enumKey = _QualifiedType(ft.module ?? file.module, ft.name);
    final enumDef = index[enumKey];
    if (enumDef == null || enumDef.kind != IdlDeclKind.enumType) return null;

    final memberName = _dartSafeIdentifier(identifier.name);
    return '${_referencedName(enumKey, enumDef, names)}.$memberName';
  }

  String _dartType(
    IdlFile file,
    IdlTypeRef type,
    Map<_QualifiedType, _TypeDef> index,
    Map<_QualifiedType, String> names,
  ) {
    return type.when(
      primitive: (t) => _primitiveDartType(t.kind),
      named: (t) {
        final module = t.module ?? file.module;
        final key = _QualifiedType(module, t.name);
        final def = index[key];
        if (def == null) return _dartSafeTypeName(t.name);
        return _referencedName(key, def, names);
      },
      vector: (t) => 'List<${_dartType(file, t.elementType, index, names)}>',
      map: (t) =>
          'Map<${_dartType(file, t.keyType, index, names)}, ${_dartType(file, t.valueType, index, names)}>',
    );
  }

  String _referencedName(
    _QualifiedType key,
    _TypeDef def,
    Map<_QualifiedType, String> names,
  ) {
    return names[key] ?? def.dartName;
  }

  String _primitiveDartType(IdlPrimitiveKind kind) {
    return switch (kind) {
      IdlPrimitiveKind.boolean => 'bool',
      IdlPrimitiveKind.byte => 'int',
      IdlPrimitiveKind.shortInt => 'int',
      IdlPrimitiveKind.int32 => 'int',
      IdlPrimitiveKind.int64 => 'int',
      IdlPrimitiveKind.float32 => 'double',
      IdlPrimitiveKind.float64 => 'double',
      IdlPrimitiveKind.string => 'String',
    };
  }

  void _collectTypeIdentifiers(
    IdlTypeRef type,
    IdlFile file,
    Map<_QualifiedType, _TypeDef> index,
    Map<_QualifiedType, String> names,
    Set<String> out,
  ) {
    type.when(
      primitive: (t) => out.add(_primitiveDartType(t.kind)),
      named: (t) {
        final key = _QualifiedType(t.module ?? file.module, t.name);
        final def = index[key];
        final reference = def == null
            ? _dartSafeTypeName(t.name)
            : _referencedName(key, def, names);
        out.add(_leadingIdentifier(reference));
      },
      vector: (t) {
        out.add('List');
        _collectTypeIdentifiers(t.elementType, file, index, names, out);
      },
      map: (t) {
        out.add('Map');
        _collectTypeIdentifiers(t.keyType, file, index, names, out);
        _collectTypeIdentifiers(t.valueType, file, index, names, out);
      },
    );
  }

  void _collectDefaultIdentifiers(
    IdlField field,
    IdlFile file,
    Map<_QualifiedType, _TypeDef> index,
    Map<_QualifiedType, String> names,
    Set<String> out,
  ) {
    final dv = field.defaultValue;
    if (dv is! IdlIdentifierDefault) return;
    final ft = field.type;
    if (ft is! IdlNamedType) return;
    final enumKey = _QualifiedType(ft.module ?? file.module, ft.name);
    final enumDef = index[enumKey];
    if (enumDef == null || enumDef.kind != IdlDeclKind.enumType) return;
    out.add(_leadingIdentifier(_referencedName(enumKey, enumDef, names)));
  }

  String _leadingIdentifier(String reference) {
    final dot = reference.indexOf('.');
    return dot == -1 ? reference : reference.substring(0, dot);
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
    final dartRelWithModule = moduleAsSubdir
        ? p.join(module, dartRel)
        : dartRel;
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
