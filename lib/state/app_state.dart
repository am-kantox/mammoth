import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/link_sanitizer.dart';
import '../models/account.dart';
import '../models/settings.dart';
import '../models/status.dart';
import '../services/amic_client.dart';
import '../services/e2ee_key_store.dart';
import '../services/lemmy_client.dart';
import '../services/mastodon_client.dart';
import '../services/media_cache_service.dart';
import '../services/storage_service.dart';
import '../services/translation_service.dart';

/// Central application state managing spartan settings, multi-account list,
/// active account switching, and API clients.
class AppState extends ChangeNotifier {
  AppState({
    StorageService? storage,
    TranslationService? translationService,
    E2eeKeyStore? e2eeKeyStore,
  }) : _storage = storage ?? StorageService(),
       translationService = translationService ?? TranslationService(),
       e2eeKeyStore = e2eeKeyStore ?? E2eeKeyStore();

  final StorageService _storage;
  final TranslationService translationService;
  final E2eeKeyStore e2eeKeyStore;

  SpartanSettings _settings = const SpartanSettings();
  List<Account> _accounts = [];
  String? _activeAccountId;
  bool _initialized = false;

  SpartanSettings get settings => _settings;
  List<Account> get accounts => List.unmodifiable(_accounts);
  bool get initialized => _initialized;

  Account? get activeAccount {
    if (_accounts.isEmpty) return null;
    if (_activeAccountId != null) {
      for (final a in _accounts) {
        if (a.id == _activeAccountId) return a;
      }
    }
    return _accounts.first;
  }

  /// Returns an authenticated [AmicClient] if the active account (or any saved
  /// account) is an Amic account; otherwise returns a public [AmicClient]
  /// pointing to `https://amic.oeditus.com` for Fediverse discovery.
  AmicClient createAmicClient() {
    final active = activeAccount;
    if (active != null && active.kind == ServerKind.amic) {
      return AmicClient(
        instanceUrl: active.instanceUrl,
        sessionCookie: active.sessionCookie,
        csrfToken: active.csrfToken,
      );
    }
    for (final a in _accounts) {
      if (a.kind == ServerKind.amic) {
        return AmicClient(
          instanceUrl: a.instanceUrl,
          sessionCookie: a.sessionCookie,
          csrfToken: a.csrfToken,
        );
      }
    }
    return AmicClient(instanceUrl: 'https://amic.oeditus.com');
  }

  /// Creates a [MastodonClient] for a specific [account].
  MastodonClient createMastodonClientFor(Account account) {
    return MastodonClient(
      instanceUrl: account.instanceUrl,
      accessToken: account.accessToken,
    );
  }

  /// Creates an [AmicClient] for a specific [account].
  AmicClient createAmicClientFor(Account account) {
    return AmicClient(
      instanceUrl: account.instanceUrl,
      sessionCookie: account.sessionCookie,
      csrfToken: account.csrfToken,
    );
  }

  /// Creates a [LemmyClient] for a specific [account].
  LemmyClient createLemmyClientFor(Account account) {
    return LemmyClient(
      instanceUrl: account.instanceUrl,
      jwt: account.accessToken,
    );
  }

  /// Creates a [MastodonClient] for the active Mastodon account (or a public
  /// client for [fallbackInstanceUrl]).
  MastodonClient createMastodonClient({
    String fallbackInstanceUrl = 'https://mastodon.social',
  }) {
    final active = activeAccount;
    if (active != null && active.kind == ServerKind.mastodon) {
      return createMastodonClientFor(active);
    }
    return MastodonClient(instanceUrl: fallbackInstanceUrl);
  }

  Future<void> init() async {
    _settings = await _storage.loadSettings();
    _accounts = List<Account>.from(await _storage.loadAccounts());
    _activeAccountId = await _storage.loadActiveAccountId();
    if (_activeAccountId == null && _accounts.isNotEmpty) {
      _activeAccountId = _accounts.first.id;
    }
    await e2eeKeyStore.init();
    MediaCacheService.instance.configure(
      ttlDays: _settings.mediaCacheTtlDays,
      maxMb: _settings.mediaCacheMaxMb,
    );
    _initialized = true;
    notifyListeners();
  }

  /// Applies [mutate] to the settings, notifies listeners, and persists.
  ///
  /// Skips the notify + disk write entirely when [mutate] returns an equal
  /// settings object, so toggling a switch off and on again does not rebuild
  /// the whole widget tree twice or write the settings blob twice.
  Future<void> _updateSettings(
    SpartanSettings Function(SpartanSettings current) mutate,
  ) async {
    final next = mutate(_settings);
    if (identical(next, _settings)) return;
    _settings = next;
    notifyListeners();
    await _storage.saveSettings(_settings);
  }

  Future<void> setSanitizeLinks(bool value) => _updateSettings(
    (s) => s.sanitizeLinks == value ? s : s.copyWith(sanitizeLinks: value),
  );

  Future<void> setStripExif(bool value) => _updateSettings(
    (s) => s.stripExif == value ? s : s.copyWith(stripExif: value),
  );

  Future<void> setThemeMode(AppThemeMode value) => _updateSettings(
    (s) => s.themeMode == value ? s : s.copyWith(themeMode: value),
  );

  Future<void> setAccentColor(int argb) => _updateSettings(
    (s) => s.accentColorValue == argb ? s : s.copyWith(accentColorValue: argb),
  );

  Future<void> setThreadLineStyle(ThreadLineStyle value) => _updateSettings(
    (s) => s.threadLineStyle == value ? s : s.copyWith(threadLineStyle: value),
  );

  Future<void> setTranslationMode(TranslationMode value) => _updateSettings(
    (s) => s.translationMode == value ? s : s.copyWith(translationMode: value),
  );

  Future<void> setTranslationTargetLanguage(String code) => _updateSettings(
    (s) => s.translationTargetLanguage == code
        ? s
        : s.copyWith(translationTargetLanguage: code),
  );

  Future<void> setLocalTranslationEndpoint(String url) {
    final trimmed = url.trim();
    return _updateSettings(
      (s) => s.localTranslationEndpoint == trimmed
          ? s
          : s.copyWith(localTranslationEndpoint: trimmed),
    );
  }

  Future<void> setInterfaceLanguage(String code) {
    final trimmed = code.trim();
    return _updateSettings(
      (s) => s.interfaceLanguage == trimmed
          ? s
          : s.copyWith(interfaceLanguage: trimmed),
    );
  }

  Future<void> setLastPostVisibility(String visibility) {
    final normalized = normalizePostVisibility(visibility);
    return _updateSettings(
      (s) => s.lastPostVisibility == normalized
          ? s
          : s.copyWith(lastPostVisibility: normalized),
    );
  }

  static const MethodChannel _nativeChannel = MethodChannel(
    'com.oeditus.mammoth/updater',
  );

  Future<void> setNotificationPollMinutes(int minutes) async {
    final clamped = minutes < 0 ? 0 : minutes;
    if (_settings.notificationPollMinutes == clamped) return;
    await _updateSettings((s) => s.copyWith(notificationPollMinutes: clamped));
    try {
      await _nativeChannel.invokeMethod<void>('rescheduleNotificationPoll');
    } catch (_) {
      // Non-Android platforms or test bindings do not register this handler.
    }
  }

  Future<void> setShowRepliesInFeed(bool value) => _updateSettings(
    (s) =>
        s.showRepliesInFeed == value ? s : s.copyWith(showRepliesInFeed: value),
  );

  Future<void> setMediaCacheTtlDays(int days) async {
    final clamped = days < 0 ? 0 : days;
    await _updateSettings(
      (s) => s.mediaCacheTtlDays == clamped
          ? s
          : s.copyWith(mediaCacheTtlDays: clamped),
    );
    MediaCacheService.instance.configure(
      ttlDays: _settings.mediaCacheTtlDays,
      maxMb: _settings.mediaCacheMaxMb,
    );
  }

  Future<void> setMediaCacheMaxMb(int maxMb) async {
    final clamped = maxMb < 10 ? 10 : maxMb;
    await _updateSettings(
      (s) => s.mediaCacheMaxMb == clamped
          ? s
          : s.copyWith(mediaCacheMaxMb: clamped),
    );
    MediaCacheService.instance.configure(
      ttlDays: _settings.mediaCacheTtlDays,
      maxMb: _settings.mediaCacheMaxMb,
    );
  }

  Future<void> setLongPostCharThreshold(int chars) {
    final clamped = chars < 0 ? 0 : chars;
    return _updateSettings(
      (s) => s.longPostCharThreshold == clamped
          ? s
          : s.copyWith(longPostCharThreshold: clamped),
    );
  }

  Future<void> setLongPostPreviewParagraphs(int paragraphs) {
    final clamped = paragraphs < 1 ? 1 : paragraphs;
    return _updateSettings(
      (s) => s.longPostPreviewParagraphs == clamped
          ? s
          : s.copyWith(longPostPreviewParagraphs: clamped),
    );
  }

  Future<void> setHandleEmojiMode(HandleEmojiMode value) => _updateSettings(
    (s) => s.handleEmojiMode == value ? s : s.copyWith(handleEmojiMode: value),
  );

  Future<void> setDefaultFeedList(String listKey, String listTitle) {
    final cleanKey = listKey.trim();
    final cleanTitle = cleanKey.isEmpty ? '' : listTitle.trim();
    return _updateSettings(
      (s) =>
          s.defaultFeedListKey == cleanKey &&
              s.defaultFeedListTitle == cleanTitle
          ? s
          : s.copyWith(
              defaultFeedListKey: cleanKey,
              defaultFeedListTitle: cleanTitle,
            ),
    );
  }

  String maybeSanitizeUrl(String url) =>
      _settings.sanitizeLinks ? LinkSanitizer.sanitizeUrl(url) : url;

  String maybeSanitizeText(String text) =>
      _settings.sanitizeLinks ? LinkSanitizer.sanitizeText(text) : text;

  Future<void> addOrUpdateAccount(
    Account account, {
    bool setActive = true,
  }) async {
    final idx = _accounts.indexWhere((a) => a.id == account.id);
    if (idx >= 0) {
      _accounts[idx] = account;
    } else {
      _accounts.add(account);
    }
    if (setActive || _activeAccountId == null) {
      _activeAccountId = account.id;
      await _storage.saveActiveAccountId(_activeAccountId);
    }
    notifyListeners();
    await _storage.saveAccounts(_accounts);
  }

  Future<void> switchAccount(String accountId) async {
    if (_accounts.any((a) => a.id == accountId)) {
      _activeAccountId = accountId;
      notifyListeners();
      await _storage.saveActiveAccountId(_activeAccountId);
    }
  }

  Future<void> setAccountShowInMainFeed(String accountId, bool value) async {
    // When only a single account is configured, it is always shown in main feed.
    final effective = _accounts.length <= 1 ? true : value;
    final idx = _accounts.indexWhere((a) => a.id == accountId);
    if (idx < 0 || _accounts[idx].showInMainFeed == effective) return;
    _accounts[idx] = _accounts[idx].copyWith(showInMainFeed: effective);
    notifyListeners();
    await _storage.saveAccounts(_accounts);
  }

  Future<void> removeAccount(String accountId) async {
    _accounts.removeWhere((a) => a.id == accountId);
    if (_accounts.length == 1 && !_accounts.first.showInMainFeed) {
      _accounts[0] = _accounts[0].copyWith(showInMainFeed: true);
    }
    if (_activeAccountId == accountId) {
      _activeAccountId = _accounts.isNotEmpty ? _accounts.first.id : null;
      await _storage.saveActiveAccountId(_activeAccountId);
    }
    notifyListeners();
    await _storage.saveAccounts(_accounts);
  }

  /// Sample multi-branch thread modeled directly on the reference layout so
  /// users can immediately explore thread rendering & collapse/expand behavior.
  static ({Status focal, StatusContext context}) buildSampleThread() {
    final now = DateTime.now().toUtc();
    const rootAuthor = StatusAccount(
      id: 'u_root',
      username: 'hubbitant',
      acct: 'hubbitant@mastodon.ml',
      displayName: 'ХаБбыватель',
    );
    const rachel = StatusAccount(
      id: 'u_rachel',
      username: 'l3v13v4',
      acct: 'l3v13v4@mastodon.ml',
      displayName: 'Rachel Levieva',
    );
    const aleksei = StatusAccount(
      id: 'u_aleksei',
      username: 'mudasobwa',
      acct: 'mudasobwa@mastodon.ml',
      displayName: 'Aleksei Matiushkin',
    );
    const ashed = StatusAccount(
      id: 'u_ashed',
      username: 'ashed',
      acct: 'ashed@mastodon.social',
      displayName: 'Who Let The Dogs Out 🐾',
    );

    final focal = Status(
      id: 's_root',
      uri: 'https://mastodon.ml/users/hubbitant/statuses/100',
      url: 'https://mastodon.ml/@hubbitant/100',
      account: rootAuthor,
      contentHtml: '<p>Починил Wi-Fi драйвер на старом ноутбуке под Linux за 5 минут, а на Windows пришлось искать инсталлятор вручную.</p>',
      createdAt: now.subtract(const Duration(hours: 8)),
      repliesCount: 5,
      favouritesCount: 14,
      favourited: true,
      visibility: 'unlisted',
    );

    final r1 = Status(
      id: 's_r1',
      uri: 'https://mastodon.ml/users/l3v13v4/statuses/101',
      url: 'https://mastodon.ml/@l3v13v4/101',
      account: rachel,
      inReplyToId: 's_root',
      contentHtml: '<p><a href="https://mastodon.ml/@hubbitant">@hubbitant</a> Круто. Не думала про правку дров. У этого ноута Win10 шла с самого начала, проблем с дровами не было, но как я офигела с необходимости их поиска. Типа wifi что ли в ядре нет? Интересно, у Windows есть ядро вообще 🤔</p>',
      createdAt: now.subtract(const Duration(hours: 7)),
      repliesCount: 2,
    );

    final r1a = Status(
      id: 's_r1a',
      uri: 'https://mastodon.ml/users/mudasobwa/statuses/102',
      url: 'https://mastodon.ml/@mudasobwa/102',
      account: aleksei,
      inReplyToId: 's_r1',
      contentHtml: '<p><a href="https://mastodon.ml/@l3v13v4">@l3v13v4</a></p><p>Ну как ядро... Так, ядрышко...</p><p><a href="https://mastodon.ml/@hubbitant">@hubbitant</a></p>',
      createdAt: now.subtract(const Duration(hours: 7)),
      favourited: true,
      favouritesCount: 3,
    );

    final r1b = Status(
      id: 's_r1b',
      uri: 'https://mastodon.social/users/ashed/statuses/103',
      url: 'https://mastodon.social/@ashed/103',
      account: ashed,
      inReplyToId: 's_r1',
      contentHtml: '<p><a href="https://mastodon.ml/@l3v13v4">@l3v13v4</a><br>Таки оно есть.<br><a href="https://habr.com/ru/articles/428469/?utm_source=mastodon&fbclid=demo123">habr.com/ru/articles/428469/</a><br>Не нужно больше таких размышлений вслух, похоже на неуклюжий троллинг или серьёзные пробелы в знаниях. Склоняюсь к первому.<br><a href="https://mastodon.ml/@hubbitant">@hubbitant</a></p>',
      createdAt: now.subtract(const Duration(hours: 2)),
      repliesCount: 1,
      card: const PreviewCard(
        url:
            'https://habr.com/ru/articles/428469/?utm_source=mastodon&ref=feed',
        title: 'Единое ядро Windows',
        description: 'Windows — одна из наиболее многогранных и гибких ОС, она работает на множестве устройств.',
        providerName: 'Хабр',
      ),
    );

    final r1b1 = Status(
      id: 's_r1b1',
      uri: 'https://mastodon.ml/users/l3v13v4/statuses/104',
      url: 'https://mastodon.ml/@l3v13v4/104',
      account: rachel,
      inReplyToId: 's_r1b',
      contentHtml: '<p><a href="https://mastodon.social/@ashed">@ashed</a><br>Ну какие пробелы ещё? Ты ещё скажи что она с tcp/ip работает.<br><a href="https://mastodon.ml/@hubbitant">@hubbitant</a></p>',
      createdAt: now.subtract(const Duration(hours: 2)),
      repliesCount: 1,
    );

    final r1b1a = Status(
      id: 's_r1b1a',
      uri: 'https://mastodon.social/users/ashed/statuses/105',
      url: 'https://mastodon.social/@ashed/105',
      account: ashed,
      inReplyToId: 's_r1b1',
      contentHtml: '<p><a href="https://mastodon.ml/@l3v13v4">@l3v13v4</a><br>Я вам расскажу одну шутку про UDP...<br>Б-г-г,<br>Тролль в юбке. Оценил, оценил.</p><p>Но тоньше надо, тоньше.<br>Как струя у комара, только ещё тоньше.</p>',
      createdAt: now.subtract(const Duration(minutes: 58)),
      favourited: true,
      favouritesCount: 4,
    );

    return (
      focal: focal,
      context: StatusContext(
        ancestors: const [],
        descendants: [r1, r1a, r1b, r1b1, r1b1a],
      ),
    );
  }
}
