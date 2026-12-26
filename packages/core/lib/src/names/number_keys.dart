/// The number keys of a remote stand for letters as well, as on a telephone. Each is one character among what is typed, so
/// that a digit that somebody meant as such stays one.
const _firstKey = 0xE000;

const _letters = ['', '', 'abc', 'def', 'ghi', 'jkl', 'mno', 'pqrs', 'tuv', 'wxyz'];

/// What the key with this [digit] puts into a text.
String numberKey(String digit) => String.fromCharCode(_firstKey + int.parse(digit));

/// The digit of the key behind [unit], or null when that is anything else.
int? digitOfKey(int unit) => unit >= _firstKey && unit < _firstKey + _letters.length ? unit - _firstKey : null;

/// The letters on the key with this [digit].
String lettersOn(String digit) => _letters[int.parse(digit)];

/// Whether some of what is [typed] came from number keys.
bool hasNumberKeys(String typed) => typed.codeUnits.any((unit) => digitOfKey(unit) != null);

/// What is [typed] with digits where the number keys were.
String withDigits(String typed) =>
    String.fromCharCodes([for (final unit in typed.codeUnits) digitOfKey(unit)?.toString().codeUnitAt(0) ?? unit]);
