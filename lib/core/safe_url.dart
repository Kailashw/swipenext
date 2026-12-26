/// Returns [value] as a URI only when it is a plain `https://` web address.
///
/// Everything that comes from outside the app (remote config, API responses,
/// links to open) goes through this before it is fetched, shown or launched.
/// Rejected: other schemes (`http`, `intent`, `javascript`, `file`, ...), a
/// missing host, and addresses that carry a username or password.
Uri? parseHttpsUrl(String? value) {
  if (value == null) return null;
  final trimmed = value.trim();
  if (trimmed.isEmpty || trimmed.length > 2048) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null) return null;
  if (uri.scheme != 'https') return null;
  if (uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
  return uri;
}

/// [value] if it is a safe `https://` address, otherwise an empty string.
String httpsUrlOrEmpty(String? value) =>
    parseHttpsUrl(value)?.toString() ?? '';
