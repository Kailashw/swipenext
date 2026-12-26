/// What a crash report carries in place of the original error: its type and
/// its message with secrets removed.
class RedactedError implements Exception {
  const RedactedError(this.type, this.message);

  final String type;
  final String message;

  @override
  String toString() => '$type: $message';
}

final RegExp _secretParameter = RegExp(
  r'((?:api[_-]?key|key|token|access_token|client_id|client_secret|secret|'
  r'password|auth)=)[^&\s"\x27<>\]\)]+',
  caseSensitive: false,
);

final RegExp _authHeader = RegExp(
  r'((?:authorization|x-api-key|trakt-api-key|x-rapidapi-key|cookie)'
  r'\s*[:=]\s*)(?:(?:bearer|basic)\s+)?[^\s,;"\x27\]\}]+',
  caseSensitive: false,
);

/// Removes API keys and sign-in tokens from [text].
///
/// A failed network request describes itself with the address it called, and
/// that address can contain the key the app used. [known] lists values to
/// remove wherever they appear, whatever surrounds them.
String redactSecrets(String text, {Iterable<String> known = const []}) {
  var out = text;
  for (final secret in known) {
    // Short values would match ordinary text.
    if (secret.length >= 8) out = out.replaceAll(secret, 'REDACTED');
  }
  out = out.replaceAllMapped(_secretParameter, (m) => '${m[1]}REDACTED');
  out = out.replaceAllMapped(_authHeader, (m) => '${m[1]}REDACTED');
  return out;
}

/// [error] as it may be sent in a crash report.
RedactedError redactError(Object error, {Iterable<String> known = const []}) =>
    RedactedError(
      error.runtimeType.toString(),
      redactSecrets(error.toString(), known: known),
    );
