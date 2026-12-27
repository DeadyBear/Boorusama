bool _isOn(Uri uri, String domain) =>
    uri.host == domain || uri.host.endsWith('.$domain');

final _md5File = RegExp(r'([a-f0-9]{32})\.[a-z0-9]+$');

/// What stays the same between links to the same file.
///
/// Sankaku signs its links for a limited time, so they differ on every visit.
/// Realbooru's listing doesn't give the link of the file, only its MD5.
String stableMediaLink(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return url;

  if (_isOn(uri, 'sankakucomplex.com')) return url.split('?').first;
  if (_isOn(uri, 'realbooru.com')) {
    final md5 = _md5File.firstMatch(uri.path)?.group(1);
    if (md5 != null) return 'https://realbooru.com/$md5';
  }
  return url;
}

/// Whether the site stopped serving a signed link.
bool isExpiredMediaLink(String url, {DateTime? now}) {
  final uri = Uri.tryParse(url);
  if (uri == null || !_isOn(uri, 'sankakucomplex.com')) return false;

  final query = uri.queryParameters;
  final seconds = int.tryParse(query['e'] ?? query['expires'] ?? '');
  if (seconds == null) return false;

  // Some room for the time it takes to load.
  return DateTime.fromMillisecondsSinceEpoch(
    seconds * 1000,
  ).isBefore((now ?? DateTime.now()).add(const Duration(minutes: 1)));
}
