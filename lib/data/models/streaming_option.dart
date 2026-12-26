import '../../core/safe_url.dart';

/// One place a title can be watched, shown under "Where to Watch".
class StreamingOption {
  const StreamingOption({
    required this.serviceName,
    required this.type,
    required this.deepLink,
    this.quality,
    this.logoUrl,
  });

  /// The only values [type] may hold.
  static const Set<String> types = {'subscription', 'rent', 'buy', 'free'};

  final String serviceName;

  /// One of [types].
  final String type;

  /// For example "hd" or "uhd"; null when the source does not say.
  final String? quality;

  /// Always an `https://` address.
  final String deepLink;

  /// An `https://` address, or null.
  final String? logoUrl;

  Map<String, dynamic> toMap() => {
        'serviceName': serviceName,
        'type': type,
        'quality': quality,
        'deepLink': deepLink,
        'logoUrl': logoUrl,
      };

  /// Builds an option from stored or remote data, or returns null when it is
  /// not safe to show: an unknown type, no service name, or a link that is not
  /// plain `https://`. A bad logo address is dropped; the option is kept.
  static StreamingOption? tryFromMap(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['serviceName']?.toString().trim() ?? '';
    final type = raw['type']?.toString() ?? '';
    final link = parseHttpsUrl(raw['deepLink']?.toString());
    if (name.isEmpty || name.length > 80) return null;
    if (!types.contains(type) || link == null) return null;

    final quality = raw['quality']?.toString().trim();
    return StreamingOption(
      serviceName: name,
      type: type,
      deepLink: link.toString(),
      quality: (quality == null || quality.isEmpty || quality.length > 16)
          ? null
          : quality,
      logoUrl: parseHttpsUrl(raw['logoUrl']?.toString())?.toString(),
    );
  }
}
