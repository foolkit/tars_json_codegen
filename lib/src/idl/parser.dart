import 'ast.dart';
import 'lexer.dart';

final class IdlParseException implements Exception {
  IdlParseException(this.message);
  final String message;
  @override
  String toString() => 'IdlParseException: $message';
}

final class IdlParser {
  IdlParser(this.filePath, this.tokens);

  final String filePath;
  final List<Token> tokens;
  int _i = 0;

  IdlFile parse() {
    final includes = <String>[];
    String? module;
    final decls = <IdlDecl>[];

    while (!_isAtEnd) {
      if (_tryParseInclude(includes)) continue;

      if (_matchIdentifier('module')) {
        module = _expect(TokenType.identifier, 'expected module name').lexeme;
        _expectLexeme('{', 'expected "{" after module name');
        while (!_checkLexeme('}') && !_isAtEnd) {
          final start = _i;
          final d = _tryParseDecl();
          if (d != null) {
            decls.add(d);
            continue;
          }
          if (_i == start) {
            _advance();
          }
        }
        _expectLexeme('}', 'expected "}" to close module');
        if (_checkLexeme(';')) _advance();
        continue;
      }

      _advance();
    }

    if (module == null || module.trim().isEmpty) {
      throw IdlParseException('missing module declaration in $filePath');
    }

    return IdlFile(
      path: filePath,
      module: module,
      includes: includes,
      decls: decls,
    );
  }

  bool _tryParseInclude(List<String> out) {
    final start = _i;
    if (_checkLexeme('#')) {
      _advance();
    }
    if (_matchIdentifier('include')) {
      final path = _expect(TokenType.string, 'expected include string path').lexeme;
      out.add(path);
      if (_checkLexeme(';')) _advance();
      return true;
    }
    _i = start;
    return false;
  }

  IdlDecl? _tryParseDecl() {
    if (_matchIdentifier('struct')) return _parseStruct();
    if (_matchIdentifier('enum')) return _parseEnum();
    if (_matchIdentifier('interface')) {
      _skipBlock();
      return null;
    }
    if (_matchIdentifier('const')) {
      _skipUntilSemicolon();
      return null;
    }
    return null;
  }

  IdlStruct _parseStruct() {
    final name = _expect(TokenType.identifier, 'expected struct name').lexeme;
    _expectLexeme('{', 'expected "{" after struct name');
    final fields = <IdlField>[];
    while (!_checkLexeme('}') && !_isAtEnd) {
      if (_check(TokenType.identifier) && _peek().lexeme == 'struct') {
        _advance();
        _parseStruct();
        continue;
      }

      if (_check(TokenType.number)) {
        final tag = int.parse(_advance().lexeme);
        final requiredness = _parseRequiredness();
        final type = _parseType();
        final fieldName = _expect(TokenType.identifier, 'expected field name').lexeme;
        IdlDefaultValue? defaultValue;
        if (_checkLexeme('=')) {
          _advance();
          defaultValue = _parseDefaultValue(type);
        }
        _expectLexeme(';', 'expected ";" after field');
        fields.add(
          IdlField(
            tag: tag,
            requiredness: requiredness,
            type: type,
            name: fieldName,
            defaultValue: defaultValue,
          ),
        );
        continue;
      }

      _advance();
    }
    _expectLexeme('}', 'expected "}" to close struct');
    if (_checkLexeme(';')) _advance();
    return IdlStruct(name: name, fields: fields);
  }

  IdlRequiredness _parseRequiredness() {
    if (_matchIdentifier('require') || _matchIdentifier('required')) return IdlRequiredness.required;
    if (_matchIdentifier('optional') || _matchIdentifier('option')) return IdlRequiredness.optional;
    return IdlRequiredness.optional;
  }

  IdlEnum _parseEnum() {
    final name = _expect(TokenType.identifier, 'expected enum name').lexeme;
    _expectLexeme('{', 'expected "{" after enum name');
    final values = <IdlEnumValue>[];
    var nextAuto = 0;
    while (!_checkLexeme('}') && !_isAtEnd) {
      if (_check(TokenType.identifier)) {
        final vName = _advance().lexeme;
        int? v;
        if (_checkLexeme('=')) {
          _advance();
          v = _parseIntLiteral(_expect(TokenType.number, 'expected enum numeric value').lexeme);
        } else {
          v = nextAuto;
        }
        nextAuto = v + 1;
        values.add(IdlEnumValue(name: vName, value: v));
        if (_checkLexeme(',')) _advance();
        continue;
      }
      if (_checkLexeme(',')) {
        _advance();
        continue;
      }
      _advance();
    }
    _expectLexeme('}', 'expected "}" to close enum');
    if (_checkLexeme(';')) _advance();
    return IdlEnum(name: name, values: values);
  }

  int _parseIntLiteral(String s) {
    final neg = s.startsWith('-');
    final body = neg ? s.substring(1) : s;
    if (body.startsWith('0x') || body.startsWith('0X')) {
      final v = int.parse(body.substring(2), radix: 16);
      return neg ? -v : v;
    }
    return int.parse(s);
  }

  IdlTypeRef _parseType() {
    var unsigned = false;
    if (_matchIdentifier('unsigned')) unsigned = true;

    if (_matchIdentifier('vector')) {
      _expectLexeme('<', 'expected "<" after vector');
      final element = _parseType();
      _expectLexeme('>', 'expected ">" to close vector');
      return IdlVectorType(element);
    }

    if (_matchIdentifier('map')) {
      _expectLexeme('<', 'expected "<" after map');
      final key = _parseType();
      _expectLexeme(',', 'expected "," in map type');
      final value = _parseType();
      _expectLexeme('>', 'expected ">" to close map');
      return IdlMapType(key, value);
    }

    if (_check(TokenType.identifier)) {
      final id = _advance().lexeme;
      final primitive = _primitiveFrom(id, unsigned: unsigned);
      if (primitive != null) return primitive;

      if (_checkLexeme('::')) {
        _advance();
        final name = _expect(TokenType.identifier, 'expected type name after "::"').lexeme;
        return IdlNamedType(name: name, module: id);
      }
      return IdlNamedType(name: id, module: null);
    }

    throw IdlParseException('unexpected token in type: ${_peek()} ($filePath)');
  }

  IdlPrimitiveType? _primitiveFrom(String id, {required bool unsigned}) {
    return switch (id) {
      'bool' => const IdlPrimitiveType(IdlPrimitiveKind.boolean),
      'byte' => IdlPrimitiveType(IdlPrimitiveKind.byte, unsigned: unsigned),
      'short' => IdlPrimitiveType(IdlPrimitiveKind.shortInt, unsigned: unsigned),
      'int' => IdlPrimitiveType(IdlPrimitiveKind.int32, unsigned: unsigned),
      'long' => IdlPrimitiveType(IdlPrimitiveKind.int64, unsigned: unsigned),
      'float' => const IdlPrimitiveType(IdlPrimitiveKind.float32),
      'double' => const IdlPrimitiveType(IdlPrimitiveKind.float64),
      'string' => const IdlPrimitiveType(IdlPrimitiveKind.string),
      _ => null,
    };
  }

  IdlDefaultValue _parseDefaultValue(IdlTypeRef fieldType) {
    if (_check(TokenType.number)) return IdlNumberDefault(_advance().lexeme);
    if (_check(TokenType.string)) return IdlStringDefault(_advance().lexeme);
    if (_check(TokenType.identifier)) {
      final id = _advance().lexeme;
      if (id == 'true') return const IdlBoolDefault(true);
      if (id == 'false') return const IdlBoolDefault(false);
      if (_checkLexeme('::')) {
        _advance();
        final name = _expect(TokenType.identifier, 'expected identifier after "::"').lexeme;
        return IdlIdentifierDefault(name: name, module: id);
      }
      return IdlIdentifierDefault(name: id, module: null);
    }
    throw IdlParseException('unsupported default value near ${_peek()} ($filePath)');
  }

  void _skipBlock() {
    _expect(TokenType.identifier, 'expected interface name');
    if (_checkLexeme('{')) {
      var depth = 0;
      while (!_isAtEnd) {
        if (_checkLexeme('{')) {
          depth++;
        } else if (_checkLexeme('}')) {
          depth--;
          if (depth == 0) {
            _advance();
            break;
          }
        }
        _advance();
      }
      if (_checkLexeme(';')) _advance();
      return;
    }
    _skipUntilSemicolon();
  }

  void _skipUntilSemicolon() {
    while (!_isAtEnd && !_checkLexeme(';')) {
      _advance();
    }
    if (_checkLexeme(';')) _advance();
  }

  bool _matchIdentifier(String s) {
    if (_check(TokenType.identifier) && _peek().lexeme == s) {
      _advance();
      return true;
    }
    return false;
  }

  Token _expect(TokenType type, String message) {
    if (_check(type)) return _advance();
    throw IdlParseException('$message near ${_peek()} ($filePath)');
  }

  void _expectLexeme(String lexeme, String message) {
    if (_checkLexeme(lexeme)) {
      _advance();
      return;
    }
    throw IdlParseException('$message near ${_peek()} ($filePath)');
  }

  bool _checkLexeme(String lexeme) => !_isAtEnd && _peek().lexeme == lexeme;

  bool _check(TokenType type) => !_isAtEnd && _peek().type == type;

  Token _peek() => tokens[_i];

  Token _advance() => tokens[_i++];

  bool get _isAtEnd => _peek().type == TokenType.eof;
}
