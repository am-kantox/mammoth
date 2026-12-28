/// Strips tracking query parameters from URLs and from URLs embedded in text.
class LinkSanitizer {
  LinkSanitizer._();

  /// Exact query parameter names (case-insensitive) to strip.
  static const Set<String> exactTrackingParams = {
    'fbclid',
    'gclid',
    'gclsrc',
    'dclid',
    'yclid',
    'ysclid',
    'msclkid',
    'twclid',
    'ttclid',
    'li_fat_id',
    'si',
    'igsh',
    'igshid',
    'ref',
    'ref_src',
    'ref_url',
    'referrer',
    'mc_cid',
    'mc_eid',
    'oly_anon_id',
    'oly_enc_id',
    'vero_id',
    'mkt_tok',
    'hsctatracking',
    '__hsfp',
    '__hssc',
    '__hstc',
    '_hsenc',
    '_hsmi',
    'spm',
    'scm',
    'from',
    'feature',
    'pp',
    's',
    't',
    'srsltid',
    'ved',
    'ei',
    'usg',
    'icid',
    'rb_clickid',
    'wickedid',
    'guccounter',
    'guce_referrer',
    'guce_referrer_sig',
  };

  /// Query parameter prefixes (case-insensitive) to strip.
  static const List<String> trackingPrefixes = [
    'utm_',
    'fb_',
    'hsa_',
    'mtm_',
    'pk_',
    'piwik_',
    'matomo_',
    'ga_',
    'vero_',
    'yclid_',
    'icid_',
    'mc_',
  ];

  static final RegExp _urlRegex = RegExp(
    r'https?:\/\/[^\s<>\]\)"\x27]+',
    caseSensitive: false,
  );

  /// Returns `true` if [paramName] is considered a tracking parameter.
  static bool isTrackingParam(String paramName) {
    final lower = paramName.toLowerCase();
    if (exactTrackingParams.contains(lower)) {
      return true;
    }
    for (final prefix in trackingPrefixes) {
      if (lower.startsWith(prefix)) {
        return true;
      }
    }
    return false;
  }

  /// Sanitizes a single [rawUrl]. Returns the original string if it cannot be
  /// parsed as an HTTP(S) URI or has no tracking parameters.
  static String sanitizeUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.queryParametersAll.isEmpty) {
      return rawUrl;
    }

    final cleanedEntries = <String, List<String>>{};
    var removedAny = false;

    uri.queryParametersAll.forEach((key, values) {
      if (isTrackingParam(key)) {
        removedAny = true;
      } else {
        cleanedEntries[key] = values;
      }
    });

    if (!removedAny) {
      return rawUrl;
    }

    if (cleanedEntries.isEmpty) {
      final withoutQuery = Uri(
        scheme: uri.scheme,
        userInfo: uri.userInfo.isEmpty ? null : uri.userInfo,
        host: uri.host,
        port: uri.hasPort ? uri.port : null,
        path: uri.path,
        fragment: uri.hasFragment ? uri.fragment : null,
      );
      return withoutQuery.toString();
    }

    return uri.replace(queryParameters: cleanedEntries).toString();
  }

  /// Sanitizes all HTTP(S) URLs found inside [text], preserving trailing
  /// punctuation such as `.`, `,`, `)`, `!`, `?`, `;`, `:`.
  static String sanitizeText(String text) {
    return text.replaceAllMapped(_urlRegex, (match) {
      var candidate = match.group(0)!;
      var trailing = '';
      while (candidate.isNotEmpty &&
          '.,!?;:)'.contains(candidate[candidate.length - 1])) {
        trailing = candidate[candidate.length - 1] + trailing;
        candidate = candidate.substring(0, candidate.length - 1);
      }
      return sanitizeUrl(candidate) + trailing;
    });
  }
}
