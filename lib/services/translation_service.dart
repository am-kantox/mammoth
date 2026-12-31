import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import '../models/account.dart';
import '../models/settings.dart';
import '../models/status.dart';
import 'mastodon_client.dart';

class TranslationLanguage {
  const TranslationLanguage({
    required this.code,
    required this.nativeName,
    required this.englishName,
  });

  final String code;
  final String nativeName;
  final String englishName;

  String get displayLabel => nativeName == englishName
      ? '$nativeName ($code)'
      : '$nativeName · $englishName ($code)';
}

/// Curated target languages supported for toot translation.
const List<TranslationLanguage> kTranslationLanguages = [
  TranslationLanguage(
    code: 'en',
    nativeName: 'English',
    englishName: 'English',
  ),
  TranslationLanguage(
    code: 'ru',
    nativeName: 'Русский',
    englishName: 'Russian',
  ),
  TranslationLanguage(code: 'de', nativeName: 'Deutsch', englishName: 'German'),
  TranslationLanguage(
    code: 'es',
    nativeName: 'Castellano',
    englishName: 'Spanish',
  ),
  TranslationLanguage(code: 'ca', nativeName: 'Català', englishName: 'Catalan'),
  TranslationLanguage(
    code: 'fr',
    nativeName: 'Français',
    englishName: 'French',
  ),
  TranslationLanguage(
    code: 'it',
    nativeName: 'Italiano',
    englishName: 'Italian',
  ),
  TranslationLanguage(
    code: 'pt',
    nativeName: 'Português',
    englishName: 'Portuguese',
  ),
  TranslationLanguage(
    code: 'uk',
    nativeName: 'Українська',
    englishName: 'Ukrainian',
  ),
  TranslationLanguage(code: 'pl', nativeName: 'Polski', englishName: 'Polish'),
  TranslationLanguage(
    code: 'nl',
    nativeName: 'Nederlands',
    englishName: 'Dutch',
  ),
  TranslationLanguage(
    code: 'sv',
    nativeName: 'Svenska',
    englishName: 'Swedish',
  ),
  TranslationLanguage(code: 'tr', nativeName: 'Türkçe', englishName: 'Turkish'),
  TranslationLanguage(code: 'ar', nativeName: 'العربية', englishName: 'Arabic'),
  TranslationLanguage(code: 'ja', nativeName: '日本語', englishName: 'Japanese'),
  TranslationLanguage(code: 'ko', nativeName: '한국어', englishName: 'Korean'),
  TranslationLanguage(code: 'zh', nativeName: '中文', englishName: 'Chinese'),
];

TranslationLanguage languageByCode(String code) {
  final normalized = code.trim().toLowerCase().split(RegExp(r'[-_]')).first;
  for (final lang in kTranslationLanguages) {
    if (lang.code == normalized) return lang;
  }
  return TranslationLanguage(
    code: normalized.isEmpty ? 'en' : normalized,
    nativeName: normalized.toUpperCase(),
    englishName: normalized.toUpperCase(),
  );
}

class TranslationResult {
  const TranslationResult({
    required this.translatedText,
    required this.targetLang,
    required this.provider,
    required this.isLocal,
    this.isHtml = false,
    this.detectedSourceLang,
  });

  final String translatedText;
  final String targetLang;
  final String provider;
  final bool isLocal;
  final bool isHtml;
  final String? detectedSourceLang;
}

class StatusTranslationState {
  const StatusTranslationState({
    this.loading = false,
    this.result,
    this.error,
    this.targetLang,
  });

  final bool loading;
  final TranslationResult? result;
  final String? error;
  final String? targetLang;

  bool get hasOutput => loading || result != null || error != null;
}

/// Local-first toot translation service:
/// 1. Serves instant hits from an in-memory cache keyed by `(statusId, lang)`.
/// 2. Tries a local translation endpoint first (LibreTranslate / Argos Translate
///    or Ollama on `127.0.0.1`) so toot text never leaves the device when a
///    local engine is available.
/// 3. In `localFirst` mode, falls back to the Mastodon instance's built-in
///    `POST /api/v1/statuses/:id/translate` endpoint.
/// 4. Always permits translating to any language, even if the post's declared
///    language matches the user's default language.
class TranslationService extends ChangeNotifier {
  TranslationService({
    http.Client Function()? httpClientFactory,
    this.mastodonClientFactory,
  }) : _httpClientFactory = httpClientFactory ?? http.Client.new;

  final http.Client Function() _httpClientFactory;
  final MastodonClient Function(Account account)? mastodonClientFactory;

  /// Maximum number of cached translations. Each entry holds the full
  /// translated body, so an unbounded map grows for the whole session on a
  /// busy timeline. Oldest entries are evicted first (Dart maps preserve
  /// insertion order).
  static const int maxCachedTranslations = 200;

  /// Cache keyed by `$statusId::$targetLang`.
  final Map<String, TranslationResult> _cache = {};

  /// Active UI state per status ID (shown inline under that status).
  final Map<String, StatusTranslationState> _activeByStatusId = {};

  void _cacheResult(String cacheKey, TranslationResult result) {
    _cache.remove(cacheKey);
    _cache[cacheKey] = result;
    while (_cache.length > maxCachedTranslations) {
      _cache.remove(_cache.keys.first);
    }
  }

  StatusTranslationState? stateFor(String statusId) =>
      _activeByStatusId[statusId];

  void clearTranslation(String statusId) {
    if (_activeByStatusId.remove(statusId) != null) {
      notifyListeners();
    }
  }

  /// Strips ActivityPub HTML into clean plain text while preserving paragraph
  /// and line breaks for local translation engines.
  static String extractPlainText(String html) {
    final normalized = html
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</p\s*>', caseSensitive: false), '\n\n');
    final doc = html_parser.parseFragment(normalized);
    final raw = doc.text ?? '';
    return raw.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  Future<TranslationResult?> translateStatus({
    required Status status,
    required String targetLang,
    required SpartanSettings settings,
    Account? account,
    List<Account> fallbackAccounts = const [],
  }) async {
    final lang = targetLang.trim().toLowerCase();
    final cacheKey = '${status.id}::$lang';

    final cached = _cache[cacheKey];
    if (cached != null) {
      _activeByStatusId[status.id] = StatusTranslationState(
        result: cached,
        targetLang: lang,
      );
      notifyListeners();
      return cached;
    }

    _activeByStatusId[status.id] = StatusTranslationState(
      loading: true,
      targetLang: lang,
    );
    notifyListeners();

    final plainText = extractPlainText(status.contentHtml);
    if (plainText.isEmpty) {
      _activeByStatusId[status.id] = StatusTranslationState(
        error: 'Nothing to translate.',
        targetLang: lang,
      );
      notifyListeners();
      return null;
    }

    String? localError;
    if (settings.translationMode != TranslationMode.instance) {
      try {
        final localResult = await _translateLocally(
          text: plainText,
          sourceLang: status.language,
          targetLang: lang,
          endpoint: settings.localTranslationEndpoint,
        );
        _cacheResult(cacheKey, localResult);
        _activeByStatusId[status.id] = StatusTranslationState(
          result: localResult,
          targetLang: lang,
        );
        notifyListeners();
        return localResult;
      } catch (e) {
        localError = e.toString();
        if (settings.translationMode == TranslationMode.localOnly) {
          _activeByStatusId[status.id] = StatusTranslationState(
            error:
                'Local translator unavailable at ${settings.localTranslationEndpoint} ($localError). '
                'Run LibreTranslate/Argos or Ollama locally, or switch mode in Settings.',
            targetLang: lang,
          );
          notifyListeners();
          return null;
        }
      }
    }

    // Fallback (or explicit `instance` mode): Mastodon native translate API.
    // Try the owning authenticated Mastodon account first, then any other
    // signed-in Mastodon accounts (resolving by canonical status URI) in case
    // the primary server is read-only or has translation disabled.
    final candidates = <({Account account, bool resolveByUri})>[];
    if (account != null &&
        account.kind == ServerKind.mastodon &&
        !account.isReadOnly) {
      candidates.add((account: account, resolveByUri: false));
    }
    for (final other in fallbackAccounts) {
      if (other.kind != ServerKind.mastodon || other.isReadOnly) continue;
      if (account != null && other.id == account.id) continue;
      candidates.add((account: other, resolveByUri: true));
    }
    // Also allow trying a read-only primary account as last resort if no
    // authenticated Mastodon account is available.
    if (candidates.isEmpty &&
        account != null &&
        account.kind == ServerKind.mastodon) {
      candidates.add((account: account, resolveByUri: false));
    }

    String? lastInstanceError;
    for (final candidate in candidates) {
      final client = mastodonClientFactory != null
          ? mastodonClientFactory!(candidate.account)
          : MastodonClient(
              instanceUrl: candidate.account.instanceUrl,
              accessToken: candidate.account.accessToken,
            );
      try {
        var targetStatusId = status.id;
        if (candidate.resolveByUri) {
          final uriToResolve = status.uri.isNotEmpty ? status.uri : status.url;
          if (uriToResolve.isEmpty) continue;
          final resolved = await client.resolveStatusUrl(uriToResolve);
          if (resolved == null) continue;
          targetStatusId = resolved.id;
        }
        final resp = await client.translateStatus(
          targetStatusId,
          targetLang: lang,
        );
        final instanceResult = TranslationResult(
          translatedText: resp.contentHtml,
          isHtml: true,
          targetLang: lang,
          detectedSourceLang: resp.detectedSourceLanguage,
          provider: resp.provider,
          isLocal: false,
        );
        _cacheResult(cacheKey, instanceResult);
        _activeByStatusId[status.id] = StatusTranslationState(
          result: instanceResult,
          targetLang: lang,
        );
        notifyListeners();
        return instanceResult;
      } catch (e) {
        lastInstanceError = '${candidate.account.host}: $e';
      } finally {
        client.close();
      }
    }

    if (lastInstanceError != null) {
      final detail = localError != null
          ? 'Local engine unreachable and instance translation failed ($lastInstanceError)'
          : 'Instance translation failed ($lastInstanceError)';
      _activeByStatusId[status.id] = StatusTranslationState(
        error: detail,
        targetLang: lang,
      );
      notifyListeners();
      return null;
    }

    _activeByStatusId[status.id] = StatusTranslationState(
      error: localError != null
          ? 'Local translator unreachable at ${settings.localTranslationEndpoint}. '
                'Start LibreTranslate/Ollama locally or sign in to a Mastodon instance with translation enabled.'
          : 'No translation provider available.',
      targetLang: lang,
    );
    notifyListeners();
    return null;
  }

  Future<TranslationResult> _translateLocally({
    required String text,
    required String? sourceLang,
    required String targetLang,
    required String endpoint,
  }) async {
    final trimmed = endpoint.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) {
      throw StateError('Empty local translation endpoint');
    }

    final client = _httpClientFactory();
    try {
      // Detect Ollama endpoint (`:11434` or `/api/generate`).
      if (trimmed.contains(':11434') || trimmed.endsWith('/api/generate')) {
        final uri = trimmed.endsWith('/api/generate')
            ? Uri.parse(trimmed)
            : Uri.parse('$trimmed/api/generate');
        final targetName = languageByCode(targetLang).englishName;
        final resp = await client
            .post(
              uri,
              headers: const {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
              },
              body: jsonEncode({
                'model': 'translategemma',
                'stream': false,
                'prompt':
                    'Translate the following social media post into $targetName ($targetLang). '
                    'Return only the translation without commentary:\n\n$text',
              }),
            )
            .timeout(const Duration(seconds: 20));
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          throw StateError('HTTP ${resp.statusCode}');
        }
        final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
        final translated = (decoded['response'] as String? ?? '').trim();
        if (translated.isEmpty) {
          throw StateError('Empty response from local Ollama');
        }
        return TranslationResult(
          translatedText: translated,
          targetLang: targetLang,
          detectedSourceLang: sourceLang,
          provider: 'Local Ollama',
          isLocal: true,
        );
      }

      // Default: LibreTranslate / Argos Translate HTTP API (`POST /translate`).
      final uri = trimmed.endsWith('/translate')
          ? Uri.parse(trimmed)
          : Uri.parse('$trimmed/translate');
      // Use `auto` if source is unknown or matches target (so re-translating
      // or mis-tagged posts still work cleanly).
      final normalizedSource = sourceLang?.trim().toLowerCase();
      final effectiveSource =
          (normalizedSource != null &&
              normalizedSource.isNotEmpty &&
              normalizedSource != targetLang)
          ? normalizedSource
          : 'auto';

      final isLoopback =
          uri.host == '127.0.0.1' ||
          uri.host == 'localhost' ||
          uri.host == '::1';
      final resp = await client
          .post(
            uri,
            headers: const {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({
              'q': text,
              'source': effectiveSource,
              'target': targetLang,
              'format': 'text',
            }),
          )
          .timeout(Duration(seconds: isLoopback ? 2 : 6));

      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw StateError('HTTP ${resp.statusCode}');
      }
      final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
      final translated = (decoded['translatedText'] as String? ?? '').trim();
      if (translated.isEmpty) {
        throw StateError('Empty translatedText');
      }
      String? detected = sourceLang;
      final detectedMap = decoded['detectedLanguage'];
      if (detectedMap is Map && detectedMap['language'] is String) {
        detected = detectedMap['language'] as String;
      }
      return TranslationResult(
        translatedText: translated,
        targetLang: targetLang,
        detectedSourceLang: detected,
        provider: 'Local LibreTranslate',
        isLocal: true,
      );
    } finally {
      client.close();
    }
  }
}
