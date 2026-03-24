sealed class IdlDecl {
  const IdlDecl();
}

final class IdlFile {
  const IdlFile({
    required this.path,
    required this.module,
    required this.includes,
    required this.decls,
  });

  final String path;
  final String module;
  final List<String> includes;
  final List<IdlDecl> decls;

  Iterable<IdlStruct> get structs => decls.whereType<IdlStruct>();
  Iterable<IdlEnum> get enums => decls.whereType<IdlEnum>();
}

final class IdlStruct extends IdlDecl {
  const IdlStruct({
    required this.name,
    required this.fields,
  });

  final String name;
  final List<IdlField> fields;
}

final class IdlEnum extends IdlDecl {
  const IdlEnum({
    required this.name,
    required this.values,
  });

  final String name;
  final List<IdlEnumValue> values;
}

final class IdlEnumValue {
  const IdlEnumValue({
    required this.name,
    required this.value,
  });

  final String name;
  final int value;
}

final class IdlField {
  const IdlField({
    required this.tag,
    required this.requiredness,
    required this.type,
    required this.name,
    required this.defaultValue,
  });

  final int tag;
  final IdlRequiredness requiredness;
  final IdlTypeRef type;
  final String name;
  final IdlDefaultValue? defaultValue;
}

enum IdlRequiredness { required, optional }

sealed class IdlTypeRef {
  const IdlTypeRef();

  T when<T>({
    required T Function(IdlPrimitiveType t) primitive,
    required T Function(IdlNamedType t) named,
    required T Function(IdlVectorType t) vector,
    required T Function(IdlMapType t) map,
  }) {
    final self = this;
    return switch (self) {
      final IdlPrimitiveType t => primitive(t),
      final IdlNamedType t => named(t),
      final IdlVectorType t => vector(t),
      final IdlMapType t => map(t),
    };
  }
}

enum IdlPrimitiveKind {
  boolean,
  byte,
  shortInt,
  int32,
  int64,
  float32,
  float64,
  string,
}

final class IdlPrimitiveType extends IdlTypeRef {
  const IdlPrimitiveType(this.kind, {this.unsigned = false});

  final IdlPrimitiveKind kind;
  final bool unsigned;
}

final class IdlNamedType extends IdlTypeRef {
  const IdlNamedType({
    required this.name,
    required this.module,
  });

  final String name;
  final String? module;
}

final class IdlVectorType extends IdlTypeRef {
  const IdlVectorType(this.elementType);

  final IdlTypeRef elementType;
}

final class IdlMapType extends IdlTypeRef {
  const IdlMapType(this.keyType, this.valueType);

  final IdlTypeRef keyType;
  final IdlTypeRef valueType;
}

sealed class IdlDefaultValue {
  const IdlDefaultValue();
}

final class IdlNumberDefault extends IdlDefaultValue {
  const IdlNumberDefault(this.literal);

  final String literal;
}

final class IdlBoolDefault extends IdlDefaultValue {
  const IdlBoolDefault(this.value);

  final bool value;
}

final class IdlStringDefault extends IdlDefaultValue {
  const IdlStringDefault(this.value);

  final String value;
}

final class IdlIdentifierDefault extends IdlDefaultValue {
  const IdlIdentifierDefault({required this.name, required this.module});

  final String name;
  final String? module;
}

