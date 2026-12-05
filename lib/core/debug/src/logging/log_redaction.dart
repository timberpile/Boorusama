const _credentialFieldPattern =
    'api[_-]?key|key|pass(?:word)?[_-]?hash|password|passwd|access[_-]?token|refresh[_-]?token|auth[_-]?token|token|secret|client[_-]?secret|cf_clearance';

final _url = RegExp(r'https?://[^\s<>"\x27]+', caseSensitive: false);
final _encodedUrl = RegExp(
  r'https?%3A%2F%2F[^\s<>"\x27]+',
  caseSensitive: false,
);
final _header = RegExp(
  r'(authorization|proxy-authorization|cookie|set-cookie)["\x27]?\s*[:=]\s*[^\r\n]+',
  caseSensitive: false,
);
final _credentialField = RegExp(
  r"""(?<![\w-])(["']?(?:""" + _credentialFieldPattern + r""")["']?\s*[:=]\s*)(?:\[REDACTED\]|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|[^\s,;&}\]]+)""",
  caseSensitive: false,
);

/// Redacts URLs and credential-bearing fields in legacy text messages.
/// Structured producers supply safe details at the source.
String redactLogMessage(String message) => message
    .replaceAll(_encodedUrl, '[REDACTED URL]')
    .replaceAllMapped(
      _url,
      (match) => redactLogUri(Uri.tryParse(match[0]!) ?? Uri()),
    )
    .replaceAllMapped(_header, (match) => '${match[1]}: [REDACTED]')
    .replaceAllMapped(_credentialField, (match) => '${match[1]}[REDACTED]');

/// Keep the server origin without user info, path, query or fragment.
String redactLogUri(Uri uri) {
  if ((!uri.isScheme('https') && !uri.isScheme('http')) || uri.host.isEmpty) {
    return '[REDACTED URL]';
  }
  return uri.origin;
}
