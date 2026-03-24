enum TokenType { identifier, number, string, symbol, eof }

final class Token {
  const Token(this.type, this.lexeme, this.line, this.column);

  final TokenType type;
  final String lexeme;
  final int line;
  final int column;

  @override
  String toString() => 'Token($type, $lexeme @ $line:$column)';
}

final class Lexer {
  Lexer(this.source);

  final String source;
  int _i = 0;
  int _line = 1;
  int _col = 1;

  List<Token> lex() {
    final out = <Token>[];
    while (true) {
      _skipWhitespaceAndComments();
      if (_isAtEnd) {
        out.add(Token(TokenType.eof, '', _line, _col));
        return out;
      }

      final startLine = _line;
      final startCol = _col;
      final c = _peek();

      if (_isAlpha(c) || c == '_') {
        final s = _readWhile((ch) => _isAlphaNumeric(ch) || ch == '_');
        out.add(Token(TokenType.identifier, s, startLine, startCol));
        continue;
      }

      if (_isDigit(c) || (c == '-' && _isDigit(_peekNext()))) {
        final s = _readNumber();
        out.add(Token(TokenType.number, s, startLine, startCol));
        continue;
      }

      if (c == '"' || c == '\'') {
        final s = _readString();
        out.add(Token(TokenType.string, s, startLine, startCol));
        continue;
      }

      if (c == ':' && _peekNext() == ':') {
        _advance();
        _advance();
        out.add(Token(TokenType.symbol, '::', startLine, startCol));
        continue;
      }

      _advance();
      out.add(Token(TokenType.symbol, c, startLine, startCol));
    }
  }

  bool get _isAtEnd => _i >= source.length;

  String _peek() => _isAtEnd ? '\u0000' : source[_i];

  String _peekNext() => (_i + 1) >= source.length ? '\u0000' : source[_i + 1];

  String _advance() {
    final c = source[_i++];
    if (c == '\n') {
      _line++;
      _col = 1;
    } else {
      _col++;
    }
    return c;
  }

  void _skipWhitespaceAndComments() {
    while (!_isAtEnd) {
      final c = _peek();
      if (c == ' ' || c == '\t' || c == '\r' || c == '\n') {
        _advance();
        continue;
      }

      if (c == '/' && _peekNext() == '/') {
        _advance();
        _advance();
        while (!_isAtEnd && _peek() != '\n') {
          _advance();
        }
        continue;
      }

      if (c == '/' && _peekNext() == '*') {
        _advance();
        _advance();
        while (!_isAtEnd) {
          if (_peek() == '*' && _peekNext() == '/') {
            _advance();
            _advance();
            break;
          }
          _advance();
        }
        continue;
      }

      break;
    }
  }

  String _readWhile(bool Function(String) pred) {
    final sb = StringBuffer();
    while (!_isAtEnd && pred(_peek())) {
      sb.write(_advance());
    }
    return sb.toString();
  }

  String _readNumber() {
    final sb = StringBuffer();
    if (_peek() == '-') sb.write(_advance());
    if (_peek() == '0' && (_peekNext() == 'x' || _peekNext() == 'X')) {
      sb.write(_advance());
      sb.write(_advance());
      sb.write(_readWhile(_isHexDigit));
      return sb.toString();
    }
    sb.write(_readWhile(_isDigit));
    if (_peek() == '.') {
      sb.write(_advance());
      sb.write(_readWhile(_isDigit));
    }
    return sb.toString();
  }

  String _readString() {
    final quote = _advance();
    final sb = StringBuffer();
    while (!_isAtEnd) {
      final c = _advance();
      if (c == quote) break;
      if (c == '\\' && !_isAtEnd) {
        final n = _advance();
        sb.write('\\');
        sb.write(n);
        continue;
      }
      sb.write(c);
    }
    return sb.toString();
  }

  bool _isAlpha(String c) {
    final code = c.codeUnitAt(0);
    return (code >= 65 && code <= 90) || (code >= 97 && code <= 122);
  }

  bool _isDigit(String c) {
    final code = c.codeUnitAt(0);
    return code >= 48 && code <= 57;
  }

  bool _isHexDigit(String c) {
    final code = c.codeUnitAt(0);
    return (code >= 48 && code <= 57) ||
        (code >= 65 && code <= 70) ||
        (code >= 97 && code <= 102);
  }

  bool _isAlphaNumeric(String c) => _isAlpha(c) || _isDigit(c);
}
