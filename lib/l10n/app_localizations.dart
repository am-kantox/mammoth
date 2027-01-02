import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

class InterfaceLanguageOption {
  const InterfaceLanguageOption({
    required this.code,
    required this.nativeLabel,
  });

  /// Empty string means follow system locale.
  final String code;
  final String nativeLabel;
}

/// Supported UI locales: English, Russian, German, Castellano (Spanish), Catalan.
const List<Locale> kSupportedLocales = [
  Locale('en'),
  Locale('ru'),
  Locale('de'),
  Locale('es'),
  Locale('ca'),
];

const List<InterfaceLanguageOption> kInterfaceLanguageOptions = [
  InterfaceLanguageOption(code: '', nativeLabel: 'System'),
  InterfaceLanguageOption(code: 'en', nativeLabel: 'English'),
  InterfaceLanguageOption(code: 'ru', nativeLabel: 'Русский'),
  InterfaceLanguageOption(code: 'de', nativeLabel: 'Deutsch'),
  InterfaceLanguageOption(code: 'es', nativeLabel: 'Castellano'),
  InterfaceLanguageOption(code: 'ca', nativeLabel: 'Català'),
];

/// Lightweight, zero-dependency localization table for Mammoth supporting
/// English (`en`), Russian (`ru`), German (`de`), Castellano (`es`), and
/// Catalan (`ca`).
class AppLocalizations {
  const AppLocalizations(this.locale);

  final Locale locale;

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  static const AppLocalizations fallback = AppLocalizations(Locale('en'));

  static AppLocalizations of(BuildContext context) {
    final scoped = context
        .dependOnInheritedWidgetOfExactType<AppLocalizationsScope>();
    if (scoped != null) return scoped.localizations;
    return Localizations.of<AppLocalizations>(context, AppLocalizations) ??
        fallback;
  }

  /// Resolves the best supported [Locale] for [preferredLanguageCode] (or the
  /// platform locale when empty), falling back to English (`en`).
  static Locale resolveLocale(String preferredLanguageCode, Locale? system) {
    final trimmed = preferredLanguageCode.trim().toLowerCase();
    if (trimmed.isNotEmpty && _strings.containsKey(trimmed)) {
      return Locale(trimmed);
    }
    final sysCode = system?.languageCode.toLowerCase() ?? 'en';
    if (_strings.containsKey(sysCode)) {
      return Locale(sysCode);
    }
    return const Locale('en');
  }

  String get langCode {
    final code = locale.languageCode.toLowerCase();
    return _strings.containsKey(code) ? code : 'en';
  }

  /// The raw translation keys for [langCode]. Exposed so tests can assert that
  /// every locale carries the same key set as English — a missing key would
  /// otherwise only be noticed at render time, where [_t] silently falls back.
  @visibleForTesting
  static Set<String> keysFor(String langCode) =>
      (_strings[langCode] ?? const <String, String>{}).keys.toSet();

  String _t(String key) {
    final map = _strings[langCode] ?? _strings['en']!;
    return map[key] ?? _strings['en']![key] ?? key;
  }

  String _fmt(String key, Map<String, String> params) {
    var value = _t(key);
    for (final entry in params.entries) {
      value = value.replaceAll('{${entry.key}}', entry.value);
    }
    return value;
  }

  // Navigation & shell
  String get tabTimeline => _t('tabTimeline');
  String get tabNotifications => _t('tabNotifications');
  String get tabTools => _t('tabTools');
  String get tabAmic => _t('tabAmic');
  String get openThreadByUrl => _t('openThreadByUrl');
  String get openActivityPubThread => _t('openActivityPubThread');
  String get settings => _t('settings');
  String get newPost => _t('newPost');
  String get newAmicNote => _t('newAmicNote');
  String get view => _t('view');
  String get cancel => _t('cancel');
  String get open => _t('open');
  String get close => _t('close');
  String get copy => _t('copy');
  String get retry => _t('retry');
  String get go => _t('go');
  String get browse => _t('browse');
  String get browseOnly => _t('browseOnly');
  String newNotificationsCount(int count) =>
      _fmt('newNotificationsCount', {'count': '$count'});
  String get couldNotResolveUrl => _t('couldNotResolveUrl');

  // Timeline
  String get timelineHome => _t('timelineHome');
  String get timelineLocal => _t('timelineLocal');
  String get timelineFederated => _t('timelineFederated');
  String get noPostsYet => _t('noPostsYet');
  String get loadOlderPosts => _t('loadOlderPosts');
  String newPostsPill(int count) =>
      count == 1 ? _t('oneNewPost') : _fmt('manyNewPosts', {'count': '$count'});
  String get followActivityPubActor => _t('followActivityPubActor');
  String get follow => _t('follow');
  String get following => _t('following');
  String get requested => _t('requested');
  String get followsYou => _t('followsYou');

  // Feed & Thread
  String get expandedThread => _t('expandedThread');
  String get collapse => _t('collapse');
  String get inReplyTo => _t('inReplyTo');
  String boostedBy(String name) => _fmt('boostedBy', {'name': name});
  String showEarlierMessages(int count) => count == 1
      ? _t('showOneEarlierMessage')
      : _fmt('showManyEarlierMessages', {'count': '$count'});
  String showHiddenMessages(int count) => count == 1
      ? _t('showOneHiddenMessage')
      : _fmt('showManyHiddenMessages', {'count': '$count'});
  String showMoreReplies(int count) => count == 1
      ? _t('showOneMoreReply')
      : _fmt('showManyMoreReplies', {'count': '$count'});
  String hiddenRepliesBanner(int count) => count == 1
      ? _t('oneHiddenReplyBanner')
      : _fmt('manyHiddenRepliesBanner', {'count': '$count'});
  String postBy(String author) => _fmt('postBy', {'author': author});
  String replyToAuthor(String author) =>
      _fmt('replyToAuthor', {'author': author});
  String get collapseAllBranches => _t('collapseAllBranches');
  String get expandAllBranches => _t('expandAllBranches');
  String get collapseReplies => _t('collapseReplies');
  String get expandReplies => _t('expandReplies');
  String get collapseBranch => _t('collapseBranch');
  String get expandBranch => _t('expandBranch');
  String get copyCleanLink => _t('copyCleanLink');

  // Media, ALT, Translation
  String get imageLoading => _t('imageLoading');
  String get imageUnavailable => _t('imageUnavailable');
  String get playVideo => _t('playVideo');
  String get playAudio => _t('playAudio');
  String get openInExternalPlayer => _t('openInExternalPlayer');
  String get videoUnavailable => _t('videoUnavailable');
  String get audioUnavailable => _t('audioUnavailable');
  String get play => _t('play');
  String get pause => _t('pause');
  String get replay => _t('replay');
  String get mute => _t('mute');
  String get unmute => _t('unmute');
  String get showSpoiler => _t('showSpoiler');
  String get hideSpoiler => _t('hideSpoiler');
  String get readMore => _t('readMore');
  String get imageDescriptionAlt => _t('imageDescriptionAlt');
  String get showAltText => _t('showAltText');
  String get altTextCopied => _t('altTextCopied');
  String get showAlt => _t('showAlt');
  String get hideAlt => _t('hideAlt');
  String get addAltText => _t('addAltText');
  String get editAltText => _t('editAltText');
  String get altTextHint => _t('altTextHint');
  String get previousImage => _t('previousImage');
  String get nextImage => _t('nextImage');
  String get translateTooltip => _t('translateTooltip');
  String get translateToTitle => _t('translateToTitle');
  String translatingTo(String lang) => _fmt('translatingTo', {'lang': lang});
  String translatedTo(String lang) => _fmt('translatedTo', {'lang': lang});
  String get original => _t('original');
  String get localLabel => _t('localLabel');

  // Notifications
  String get all => _t('all');
  String get unread => _t('unread');
  String get markAllRead => _t('markAllRead');
  String get noUnreadNotifications => _t('noUnreadNotifications');
  String get noNotificationsYet => _t('noNotificationsYet');
  String get signInForNotifications => _t('signInForNotifications');
  String get notificationsOnlySignedIn => _t('notificationsOnlySignedIn');

  // Tools (Bookmarks, Search & Server tools)
  String get bookmarks => _t('bookmarks');
  String get search => _t('search');
  String get serverTools => _t('serverTools');
  String get toolDirectMessages => _t('toolDirectMessages');
  String get toolDirectMessagesSubtitle => _t('toolDirectMessagesSubtitle');
  String get toolFilters => _t('toolFilters');
  String get toolFiltersSubtitle => _t('toolFiltersSubtitle');
  String get toolLists => _t('toolLists');
  String get toolListsSubtitle => _t('toolListsSubtitle');
  String get toolFollowedTags => _t('toolFollowedTags');
  String get toolFollowedTagsSubtitle => _t('toolFollowedTagsSubtitle');
  String get toolModeration => _t('toolModeration');
  String get toolModerationSubtitle => _t('toolModerationSubtitle');
  String get toolFavourites => _t('toolFavourites');
  String get toolFavouritesSubtitle => _t('toolFavouritesSubtitle');
  String get toolFollowRequests => _t('toolFollowRequests');
  String get toolFollowRequestsSubtitle => _t('toolFollowRequestsSubtitle');
  String get toolScheduledPosts => _t('toolScheduledPosts');
  String get toolScheduledPostsSubtitle => _t('toolScheduledPostsSubtitle');
  String get toolAnnouncements => _t('toolAnnouncements');
  String get toolAnnouncementsSubtitle => _t('toolAnnouncementsSubtitle');
  String get toolTrending => _t('toolTrending');
  String get toolTrendingSubtitle => _t('toolTrendingSubtitle');
  String get addFilter => _t('addFilter');
  String get editFilter => _t('editFilter');
  String get noFiltersYet => _t('noFiltersYet');
  String get createList => _t('createList');
  String get noListsYet => _t('noListsYet');
  String get delete => _t('delete');
  String get signInMastodonTool => _t('signInMastodonTool');
  String get signInForBookmarks => _t('signInForBookmarks');
  String get noBookmarksYet => _t('noBookmarksYet');
  String get noFavouritesYet => _t('noFavouritesYet');
  String get noAnnouncementsYet => _t('noAnnouncementsYet');
  String get noScheduledPostsYet => _t('noScheduledPostsYet');
  String get noConversationsYet => _t('noConversationsYet');
  String get noTrendingTagsYet => _t('noTrendingTagsYet');
  String get noTrendingPostsYet => _t('noTrendingPostsYet');
  String get noTrendingLinksYet => _t('noTrendingLinksYet');
  String get noMutedAccountsYet => _t('noMutedAccountsYet');
  String get noBlockedAccountsYet => _t('noBlockedAccountsYet');
  String get noBlockedDomainsYet => _t('noBlockedDomainsYet');
  String get noFollowRequestsYet => _t('noFollowRequestsYet');
  String get loadingAmicProfile => _t('loadingAmicProfile');
  String get couldNotLoadAmicProfile => _t('couldNotLoadAmicProfile');
  String get removeBookmark => _t('removeBookmark');
  String get searchHint => _t('searchHint');
  String get posts => _t('posts');
  String get users => _t('users');
  String get tags => _t('tags');
  String get hashtags => _t('hashtags');
  String get accounts => _t('accounts');
  String get searchEmptyPrompt => _t('searchEmptyPrompt');
  String get noResultsFound => _t('noResultsFound');
  String get searchScopeAll => _t('searchScopeAll');
  String get searchResetFilters => _t('searchResetFilters');
  String get searchAuthorAny => _t('searchAuthorAny');
  String get searchAuthorMe => _t('searchAuthorMe');
  String get searchAuthorSpecific => _t('searchAuthorSpecific');
  String get searchAuthorInputHint => _t('searchAuthorInputHint');
  String get searchFilterPoll => _t('searchFilterPoll');
  String get searchFilterEmbed => _t('searchFilterEmbed');
  String get searchFilterSensitive => _t('searchFilterSensitive');
  String get searchFilterLibrary => _t('searchFilterLibrary');
  String get searchFilterExact => _t('searchFilterExact');
  String get searchDateAny => _t('searchDateAny');
  String get searchDateToday => _t('searchDateToday');
  String get searchDatePastWeek => _t('searchDatePastWeek');
  String get searchDatePastMonth => _t('searchDatePastMonth');
  String get searchDateCustom => _t('searchDateCustom');
  String get searchDateAfter => _t('searchDateAfter');
  String get searchDateBefore => _t('searchDateBefore');
  String get searchDateExact => _t('searchDateExact');
  String get searchLanguageAny => _t('searchLanguageAny');
  String searchPostsBy(String handle) =>
      _fmt('searchPostsBy', {'handle': handle});
  String get searchTip => _t('searchTip');
  String get undo => _t('undo');
  String get copyText => _t('copyText');
  String get copyLink => _t('copyLink');
  String get copiedToClipboard => _t('copiedToClipboard');
  String get viewThread => _t('viewThread');
  String get chooseAccount => _t('chooseAccount');
  String get quickCompose => _t('quickCompose');
  String get attachMedia => _t('attachMedia');
  String get createPoll => _t('createPoll');
  String get directMessage => _t('directMessage');
  String get markRead => _t('markRead');
  String get accept => _t('accept');
  String get reject => _t('reject');
  String get removed => _t('removed');
  String get unfollow => _t('unfollow');
  String get unblock => _t('unblock');
  String switchedToAccount(String account) =>
      _fmt('switchedToAccount', {'account': account});
  String get reply => _t('reply');
  String get bookmark => _t('bookmark');
  String get boost => _t('boost');
  String get favourite => _t('favourite');
  String get share => _t('share');

  // Interactive Help
  String get toolHelp => _t('toolHelp');
  String get toolHelpSubtitle => _t('toolHelpSubtitle');
  String get helpIntro => _t('helpIntro');
  String get helpToggleTooltip => _t('helpToggleTooltip');
  String get helpDemoTooltip => _t('helpDemoTooltip');
  String get helpStateOn => _t('helpStateOn');
  String get helpStateOff => _t('helpStateOff');
  String get helpGesturesTitle => _t('helpGesturesTitle');
  String get helpGesturesDesc => _t('helpGesturesDesc');
  String get helpGesturesSandboxHint => _t('helpGesturesSandboxHint');
  String get helpRepliesTitle => _t('helpRepliesTitle');
  String get helpRepliesDesc => _t('helpRepliesDesc');
  String get helpThreadLinesTitle => _t('helpThreadLinesTitle');
  String get helpThreadLinesDesc => _t('helpThreadLinesDesc');
  String get helpLongPostsTitle => _t('helpLongPostsTitle');
  String get helpLongPostsDesc => _t('helpLongPostsDesc');
  String get helpLongPostsDemoHint => _t('helpLongPostsDemoHint');
  String get helpSearchTitle => _t('helpSearchTitle');
  String get helpSearchDesc => _t('helpSearchDesc');
  String get helpSanitizeTitle => _t('helpSanitizeTitle');
  String get helpSanitizeDesc => _t('helpSanitizeDesc');
  String get helpExifTitle => _t('helpExifTitle');
  String get helpExifDesc => _t('helpExifDesc');
  String get helpTranslateTitle => _t('helpTranslateTitle');
  String get helpTranslateDesc => _t('helpTranslateDesc');
  String get helpThemeTitle => _t('helpThemeTitle');
  String get helpThemeDesc => _t('helpThemeDesc');
  String get helpComposeTitle => _t('helpComposeTitle');
  String get helpComposeDesc => _t('helpComposeDesc');
  String get helpDmTitle => _t('helpDmTitle');
  String get helpDmDesc => _t('helpDmDesc');
  String get helpDemoThreadTip => _t('helpDemoThreadTip');
  String get helpDemoSearchTip => _t('helpDemoSearchTip');
  String get helpDemoComposeTip => _t('helpDemoComposeTip');
  String get helpDemoSettingsTip => _t('helpDemoSettingsTip');
  String get helpDemoDmTip => _t('helpDemoDmTip');
  String get helpBefore => _t('helpBefore');
  String get helpAfter => _t('helpAfter');
  String get helpOpenSettings => _t('helpOpenSettings');

  // Media cache
  String get mediaCache => _t('mediaCache');
  String get mediaCacheSubtitle => _t('mediaCacheSubtitle');
  String get mediaCacheTtl => _t('mediaCacheTtl');
  String get mediaCacheMaxSize => _t('mediaCacheMaxSize');
  String mediaCacheUsed(String size) => _fmt('mediaCacheUsed', {'size': size});
  String get mediaCacheCleared => _t('mediaCacheCleared');
  String get mediaCacheOff => _t('mediaCacheOff');

  // Long posts
  String get longPosts => _t('longPosts');
  String get longPostsSubtitle => _t('longPostsSubtitle');
  String get longPostCharLimit => _t('longPostCharLimit');
  String get longPostPreviewParagraphs => _t('longPostPreviewParagraphs');
  String get longPostOff => _t('longPostOff');

  // Emoji in handles
  String get handleEmojis => _t('handleEmojis');
  String get handleEmojisSubtitle => _t('handleEmojisSubtitle');
  String get handleEmojiCommonOnly => _t('handleEmojiCommonOnly');
  String get handleEmojiAll => _t('handleEmojiAll');
  String get handleEmojiSpartan => _t('handleEmojiSpartan');
  String get handleEmojiPreview => _t('handleEmojiPreview');
  String get helpHandleEmojisTitle => _t('helpHandleEmojisTitle');
  String get helpHandleEmojisDesc => _t('helpHandleEmojisDesc');

  // Profile
  String get openInBrowser => _t('openInBrowser');
  String get replies => _t('replies');
  String get media => _t('media');
  String get followers => _t('followers');
  String get noPostsToShow => _t('noPostsToShow');
  String get userNotes => _t('userNotes');
  String get addNote => _t('addNote');
  String get editNote => _t('editNote');
  String noteForUser(String handle) => _fmt('noteForUser', {'handle': handle});
  String get noteHint => _t('noteHint');
  String get save => _t('save');
  String get clear => _t('clear');
  String get server => _t('server');
  String get noteSaved => _t('noteSaved');

  // Compose visibility
  String get visibilityPublic => _t('visibilityPublic');
  String get visibilityPublicDesc => _t('visibilityPublicDesc');
  String get visibilityUnlisted => _t('visibilityUnlisted');
  String get visibilityUnlistedDesc => _t('visibilityUnlistedDesc');
  String get visibilityFollowers => _t('visibilityFollowers');
  String get visibilityFollowersDesc => _t('visibilityFollowersDesc');
  String get visibilityDirect => _t('visibilityDirect');
  String get visibilityDirectDesc => _t('visibilityDirectDesc');

  // Accounts sheet
  String get addAccount => _t('addAccount');
  String get removeAccount => _t('removeAccount');
  String get showInMainFeed => _t('showInMainFeed');
  String get showInMainFeedAlwaysOn => _t('showInMainFeedAlwaysOn');
  String get noAccountsConnected => _t('noAccountsConnected');

  // Settings
  String get sanitizeLinks => _t('sanitizeLinks');
  String get sanitizeLinksSubtitle => _t('sanitizeLinksSubtitle');
  String get stripExif => _t('stripExif');
  String get stripExifSubtitle => _t('stripExifSubtitle');
  String get interfaceLanguage => _t('interfaceLanguage');
  String get systemDefault => _t('systemDefault');
  String get theme => _t('theme');
  String get themeDark => _t('themeDark');
  String get themeLight => _t('themeLight');
  String get themeSystem => _t('themeSystem');
  String get mainColor => _t('mainColor');
  String get threadLines => _t('threadLines');
  String get threadLinesMonochrome => _t('threadLinesMonochrome');
  String get threadLinesColored => _t('threadLinesColored');
  String get threadLinesNone => _t('threadLinesNone');
  String get translation => _t('translation');
  String get translationLocalFirst => _t('translationLocalFirst');
  String get translationLocalOnly => _t('translationLocalOnly');
  String get translationInstance => _t('translationInstance');
  String get defaultTargetLanguage => _t('defaultTargetLanguage');
  String get localEndpointLabel => _t('localEndpointLabel');
  String get checkForUpdates => _t('checkForUpdates');
  String checkForUpdatesSubtitle(String version) =>
      _fmt('checkForUpdatesSubtitle', {'version': version});
  String get quitMammoth => _t('quitMammoth');
  String get quitMammothSubtitle => _t('quitMammothSubtitle');
  String get editPost => _t('editPost');
  String get quotePost => _t('quotePost');
  String get editedLabel => _t('editedLabel');
  String upToDateMessage(String version) =>
      _fmt('upToDateMessage', {'version': version});

  // Update dialog
  String updateAvailable(String tag) => _fmt('updateAvailable', {'tag': tag});
  String currentVersionArrow(String current, String tag) =>
      _fmt('currentVersionArrow', {'current': current, 'tag': tag});
  String get downloadingUpdate => _t('downloadingUpdate');
  String downloadingPercent(int pct) =>
      _fmt('downloadingPercent', {'pct': '$pct'});
  String get skip => _t('skip');
  String get later => _t('later');
  String get updateNow => _t('updateNow');
  String get download => _t('download');
}

/// Inherited scope providing [AppLocalizations] for the active UI language
/// without requiring external Material/Cupertino localization bundles.
class AppLocalizationsScope extends InheritedWidget {
  const AppLocalizationsScope({
    super.key,
    required this.localizations,
    required super.child,
  });

  final AppLocalizations localizations;

  @override
  bool updateShouldNotify(covariant AppLocalizationsScope oldWidget) =>
      oldWidget.localizations.langCode != localizations.langCode;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      _strings.containsKey(locale.languageCode.toLowerCase());

  @override
  Future<AppLocalizations> load(Locale locale) =>
      SynchronousFuture<AppLocalizations>(AppLocalizations(locale));

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

const Map<String, Map<String, String>> _strings = {
  'en': {
    'tabTimeline': 'Timeline',
    'tabNotifications': 'Notifications',
    'tabTools': 'Tools',
    'tabAmic': 'Amic',
    'openThreadByUrl': 'Open thread by URL',
    'openActivityPubThread': 'Open ActivityPub thread',
    'settings': 'Settings',
    'newPost': 'New Post',
    'newAmicNote': 'New Amic Note',
    'view': 'View',
    'cancel': 'Cancel',
    'open': 'Open',
    'close': 'Close',
    'copy': 'Copy',
    'retry': 'Retry',
    'go': 'Go',
    'browse': 'browse',
    'browseOnly': 'browse only',
    'newNotificationsCount': '{count} new notifications',
    'couldNotResolveUrl': 'Could not resolve status URL.',
    'timelineHome': 'Home',
    'timelineLocal': 'Local',
    'timelineFederated': 'Federated',
    'noPostsYet': 'No posts yet. Pull to refresh.',
    'loadOlderPosts': 'Load older posts',
    'oneNewPost': '1 new post',
    'manyNewPosts': '{count} new posts',
    'followActivityPubActor': 'Follow ActivityPub actor',
    'follow': 'Follow',
    'following': 'Following',
    'requested': 'Requested',
    'followsYou': 'Follows you',
    'expandedThread': 'Expanded thread',
    'collapse': 'Collapse',
    'inReplyTo': 'In reply to',
    'boostedBy': '{name} boosted',
    'showOneEarlierMessage': 'Show 1 earlier message in thread',
    'showManyEarlierMessages': 'Show {count} earlier messages in thread',
    'showOneHiddenMessage': 'Show 1 hidden message',
    'showManyHiddenMessages': 'Show {count} hidden messages',
    'showOneMoreReply': 'Show 1 more reply',
    'showManyMoreReplies': 'Show {count} more replies',
    'oneHiddenReplyBanner': '1 hidden reply — tap to expand',
    'manyHiddenRepliesBanner': '{count} hidden replies — tap to expand',
    'postBy': 'Post by {author}',
    'replyToAuthor': 'Reply to {author}',
    'collapseAllBranches': 'Collapse all branches',
    'expandAllBranches': 'Expand all branches',
    'collapseReplies': 'Collapse replies',
    'expandReplies': 'Expand replies',
    'collapseBranch': 'Collapse branch',
    'expandBranch': 'Expand branch',
    'copyCleanLink': 'Copy clean link',
    'imageLoading': '⌛ Loading…',
    'imageUnavailable': 'Image unavailable',
    'playVideo': 'Play video',
    'playAudio': 'Play audio',
    'openInExternalPlayer': 'Open in external player',
    'videoUnavailable': 'Inline video playback is unavailable on this device.',
    'audioUnavailable': 'Inline audio playback is unavailable on this device.',
    'play': 'Play',
    'pause': 'Pause',
    'replay': 'Replay',
    'mute': 'Mute',
    'unmute': 'Unmute',
    'showSpoiler': 'Show',
    'hideSpoiler': 'Hide',
    'readMore': 'read more',
    'imageDescriptionAlt': 'Image description (ALT)',
    'showAltText': 'Show ALT text',
    'altTextCopied': 'ALT text copied to clipboard',
    'showAlt': 'Show ALT',
    'hideAlt': 'Hide ALT',
    'addAltText': 'Add ALT',
    'editAltText': 'Edit ALT',
    'altTextHint': 'Describe this image for people using screen readers…',
    'previousImage': 'Previous image',
    'nextImage': 'Next image',
    'translateTooltip': 'Translate (hold to choose language)',
    'translateToTitle': 'Translate to…',
    'translatingTo': 'Translating to {lang}…',
    'translatedTo': 'Translated to {lang}',
    'original': 'Original',
    'localLabel': 'Local',
    'all': 'All',
    'unread': 'Unread',
    'markAllRead': 'Mark all read',
    'noUnreadNotifications': 'No unread notifications.',
    'noNotificationsYet': 'No notifications yet.',
    'signInForNotifications':
        'Sign in to a Mastodon account to view notifications.',
    'notificationsOnlySignedIn':
        'Notifications are available for signed-in Mastodon accounts.',
    'bookmarks': 'Bookmarks',
    'search': 'Search',
    'serverTools': 'Server',
    'toolDirectMessages': 'Direct messages (E2EE)',
    'toolDirectMessagesSubtitle': 'Encrypted DM inbox & E2EE key management',
    'toolFilters': 'Filters',
    'toolFiltersSubtitle': 'Stop-words, keyword rules & server-side hiding',
    'toolLists': 'Lists',
    'toolListsSubtitle': 'Custom lists, members & list timelines',
    'toolFollowedTags': 'Followed hashtags',
    'toolFollowedTagsSubtitle':
        'Manage followed #tags and browse tag timelines',
    'toolModeration': 'Moderation',
    'toolModerationSubtitle':
        'Muted accounts, blocked accounts & domain blocks',
    'toolFavourites': 'Favourites',
    'toolFavouritesSubtitle': 'Liked posts across your connected servers',
    'toolFollowRequests': 'Follow requests',
    'toolFollowRequestsSubtitle': 'Accept or reject pending follow requests',
    'toolScheduledPosts': 'Scheduled posts',
    'toolScheduledPostsSubtitle': 'View, reschedule, or cancel queued posts',
    'toolAnnouncements': 'Announcements',
    'toolAnnouncementsSubtitle': 'Read and dismiss server announcements',
    'toolTrending': 'Trending',
    'toolTrendingSubtitle': 'Trending hashtags, posts, and links',
    'addFilter': 'Add filter',
    'editFilter': 'Edit filter',
    'noFiltersYet': 'No server-side filters yet.',
    'createList': 'Create list',
    'noListsYet': 'No lists yet.',
    'delete': 'Delete',
    'signInMastodonTool': 'Sign in to a Mastodon account to use this tool.',
    'signInForBookmarks':
        'Sign in to a Mastodon account to view your bookmarks.',
    'noBookmarksYet': 'No bookmarked posts yet.',
    'noFavouritesYet': 'No favourites yet.',
    'noAnnouncementsYet': 'No active server announcements.',
    'noScheduledPostsYet': 'No scheduled posts.',
    'noConversationsYet': 'No direct conversations yet.',
    'noTrendingTagsYet': 'No trending hashtags.',
    'noTrendingPostsYet': 'No trending posts.',
    'noTrendingLinksYet': 'No trending links.',
    'noMutedAccountsYet': 'No muted accounts.',
    'noBlockedAccountsYet': 'No blocked accounts.',
    'noBlockedDomainsYet': 'No blocked domains.',
    'noFollowRequestsYet': 'No pending follow requests.',
    'loadingAmicProfile': 'Loading your Amic profile…',
    'couldNotLoadAmicProfile': 'Could not load your Amic profile.',
    'removeBookmark': 'Remove bookmark',
    'searchHint': 'Search posts, @users, #tags, or URL',
    'posts': 'Posts',
    'users': 'Users',
    'tags': 'Tags',
    'hashtags': 'Hashtags',
    'accounts': 'Accounts',
    'searchEmptyPrompt': 'Search across your Fediverse instance for posts, people, hashtags, or paste an ActivityPub URL.',
    'noResultsFound': 'No results found.',
    'searchScopeAll': 'Everything',
    'searchResetFilters': 'Reset filters',
    'searchAuthorAny': 'Anyone',
    'searchAuthorMe': 'Only me',
    'searchAuthorSpecific': 'Specific person',
    'searchAuthorInputHint': 'Name or @username (2+ chars)',
    'searchFilterPoll': 'Poll',
    'searchFilterEmbed': 'Link / Embed',
    'searchFilterSensitive': 'Content warning',
    'searchFilterLibrary': 'My library',
    'searchFilterExact': 'Exact phrase',
    'searchDateAny': 'Any time',
    'searchDateToday': 'Today',
    'searchDatePastWeek': 'Past 7 days',
    'searchDatePastMonth': 'Past 30 days',
    'searchDateCustom': 'Pick dates',
    'searchDateAfter': 'After date',
    'searchDateBefore': 'Before date',
    'searchDateExact': 'Exact day',
    'searchLanguageAny': 'Any language',
    'searchPostsBy': 'Search posts by {handle}',
    'searchTip': 'Keyword search finds opted-in posts; #hashtags find any public post your server knows about.',
    'undo': 'Undo',
    'copyText': 'Copy text',
    'copyLink': 'Copy link',
    'copiedToClipboard': 'Copied to clipboard',
    'viewThread': 'View thread',
    'chooseAccount': 'Choose account',
    'quickCompose': 'Quick compose',
    'attachMedia': 'Attach media',
    'createPoll': 'Create poll',
    'directMessage': 'Direct message',
    'markRead': 'Mark read',
    'accept': 'Accept',
    'reject': 'Reject',
    'removed': 'Removed',
    'unfollow': 'Unfollow',
    'unblock': 'Unblock',
    'switchedToAccount': 'Switched to {account}',
    'reply': 'Reply',
    'bookmark': 'Bookmark',
    'boost': 'Boost',
    'favourite': 'Favourite',
    'share': 'Share',
    'toolHelp': 'Interactive Help',
    'toolHelpSubtitle':
        'Plain-language guide with live toggles (♻) & demos (❓)',
    'helpIntro': 'Tap ♻ on any card to toggle or cycle that setting live. Tap ❓ to open the screen with a quick demonstration.',
    'helpToggleTooltip': 'Toggle or cycle this setting',
    'helpDemoTooltip': 'Open screen & quick demo',
    'helpStateOn': 'ON',
    'helpStateOff': 'OFF',
    'helpGesturesTitle': 'Mobile Gestures & Shortcuts',
    'helpGesturesDesc': 'Swipe posts right to reply or left to bookmark, double-tap to favourite, long-press for actions or branch collapse, and swipe down in the media viewer to close.',
    'helpGesturesSandboxHint': 'Try swiping right/left, double-tapping, or long-pressing this sample post!',
    'helpRepliesTitle': 'Threaded Feed & Replies',
    'helpRepliesDesc': 'Conversations are grouped into collapsible trees so you can follow discussions without losing your place. Show or hide inline replies in the main feed anytime.',
    'helpThreadLinesTitle': 'Thread Nesting Lines',
    'helpThreadLinesDesc': 'Switch vertical reply rails between clean monochrome, depth-colored rails, or pure indentation.',
    'helpLongPostsTitle': 'Long Posts (“▸ read more”)',
    'helpLongPostsDesc': 'Posts longer than N symbols collapse to their first M paragraphs with an inline “▸ read more” toggle. Tap ♻ to cycle presets or configure N and M in Settings.',
    'helpLongPostsDemoHint':
        'Tap “▸ read more” below to expand the long post in place.',
    'helpSearchTitle': 'Visual Icon Search',
    'helpSearchDesc': 'Filter Mastodon posts, people, and hashtags by author, media, polls, links, dates, and language using compact icon toggles instead of memorizing search operators.',
    'helpSanitizeTitle': 'Link Sanitization',
    'helpSanitizeDesc': 'Automatically strips tracking parameters (utm_*, fbclid, gclid, si, ref…) from links you open, share, or post.',
    'helpExifTitle': 'EXIF Photo Stripping',
    'helpExifDesc': 'Losslessly removes hidden GPS coordinates, camera model, and EXIF/XMP metadata from photos before uploading.',
    'helpTranslateTitle': 'Inline Translation',
    'helpTranslateDesc': 'Translate posts right inside your feed using a local LibreTranslate/Ollama server first or your Mastodon instance. Long-press 🌐 to pick another language.',
    'helpThemeTitle': 'Theme & Appearance',
    'helpThemeDesc': 'Switch smoothly between Dark, Light, and System themes, and customize your main accent color and interface language.',
    'helpComposeTitle': 'Multi-Account Compose & Visibility',
    'helpComposeDesc': 'Switch posting accounts on the fly, use @mention autocomplete after 2 letters, watch the live server character limit, and set your default post visibility.',
    'helpDmTitle': 'E2EE Direct Messages & Tools',
    'helpDmDesc': 'Send end-to-end encrypted direct messages (FEP-e2ee-dm) and manage lists, filters, hashtags, scheduled posts, and moderation with swipe actions.',
    'helpDemoThreadTip': 'Demo: tap the left rails or long-press a reply with children to collapse its branch; double-tap to favourite.',
    'helpDemoSearchTip': 'Demo: tap scope icons below the search bar and toggle filter icons to watch the live query build.',
    'helpDemoComposeTip': 'Demo: tap "Posting as" to switch accounts, or type @ followed by 2+ letters for autocomplete.',
    'helpDemoSettingsTip': 'Demo: adjust privacy, appearance, translation, and polling preferences here.',
    'helpDemoDmTip': 'Demo: swipe left on any conversation to delete it, or tap the lock icon to manage E2EE keys.',
    'helpBefore': 'Before',
    'helpAfter': 'After',
    'helpOpenSettings': 'Open Settings',
    'mediaCache': 'Media cache',
    'mediaCacheSubtitle': 'Cache images, avatars, and video/GIFV posters on disk (E2EE media is never cached)',
    'mediaCacheTtl': 'Keep cached files',
    'mediaCacheMaxSize': 'Maximum size',
    'mediaCacheUsed': 'Used: {size}',
    'mediaCacheCleared': 'Media cache cleared',
    'mediaCacheOff': 'Off',
    'longPosts': 'Long posts',
    'longPostsSubtitle': 'Collapse long posts to their first paragraphs with “▸ read more” (0 = off)',
    'longPostCharLimit': 'Collapse after (symbols, 0 = off)',
    'longPostPreviewParagraphs': 'Preview paragraphs',
    'longPostOff': 'Off (0)',
    'handleEmojis': 'Emoji in handles',
    'handleEmojisSubtitle': 'Choose how Unicode and instance custom :shortcodes: render in author names',
    'handleEmojiCommonOnly': 'Common only',
    'handleEmojiAll': 'All (download)',
    'handleEmojiSpartan': '🏴\u200D☠️ 💀 👽',
    'handleEmojiPreview': 'Preview',
    'helpHandleEmojisTitle': 'Emoji in handles',
    'helpHandleEmojisDesc': 'Control how emojis appear in display names: download & render instance :shortcodes: (default), show common emojis with raw :shortcodes:, or replace flags with 🏴\u200D☠️, common emojis with 💀, and instance emojis with 👽.',
    'openInBrowser': 'Open in browser',
    'replies': 'Replies',
    'media': 'Media',
    'followers': 'Followers',
    'noPostsToShow': 'No posts to show.',
    'userNotes': 'Notes',
    'addNote': 'Add note',
    'editNote': 'Edit note',
    'noteForUser': 'Note for {handle}',
    'noteHint': 'Personal note about this user…',
    'save': 'Save',
    'clear': 'Clear',
    'server': 'Server',
    'noteSaved': 'Note saved',
    'visibilityPublic': 'Public',
    'visibilityPublicDesc': 'Visible to everyone & public timelines',
    'visibilityUnlisted': 'Unlisted',
    'visibilityUnlistedDesc': 'Public, hidden from discovery feeds',
    'visibilityFollowers': 'Followers',
    'visibilityFollowersDesc': 'Visible to your followers only',
    'visibilityDirect': 'Direct',
    'visibilityDirectDesc': 'Mentioned people only',
    'addAccount': 'Add account',
    'removeAccount': 'Remove account',
    'showInMainFeed': 'Show in main feed',
    'showInMainFeedAlwaysOn': 'Show in main feed (always on)',
    'noAccountsConnected': 'No accounts connected yet. Connect Mastodon.social, Mastodon.ml, Infosec.exchange, or Amic.',
    'sanitizeLinks': 'Sanitize links',
    'sanitizeLinksSubtitle': 'Strip tracking parameters (utm_*, fbclid, gclid, yclid, si, igsh, ref, …) when opening, sharing, or posting links.',
    'stripExif': 'Strip EXIF from uploaded photos',
    'stripExifSubtitle': 'Losslessly remove EXIF, GPS, XMP, and IPTC metadata from JPEG, PNG, and WebP images before upload.',
    'interfaceLanguage': 'Interface language',
    'systemDefault': 'System',
    'theme': 'Theme',
    'themeDark': 'Dark',
    'themeLight': 'Light',
    'themeSystem': 'System',
    'mainColor': 'Main color',
    'threadLines': 'Thread lines',
    'threadLinesMonochrome': 'B&W',
    'threadLinesColored': 'Colored',
    'threadLinesNone': 'None',
    'translation': 'Translation',
    'translationLocalFirst': 'Local first',
    'translationLocalOnly': 'Local only',
    'translationInstance': 'Instance',
    'defaultTargetLanguage': 'Default target language',
    'localEndpointLabel': 'Local endpoint (LibreTranslate / Ollama)',
    'checkForUpdates': 'Check for updates',
    'checkForUpdatesSubtitle':
        'Mammoth v{version} · checks GitHub Releases daily',
    'quitMammoth': 'Quit Mammoth',
    'quitMammothSubtitle':
        'Close the app completely instead of hiding it in the system tray',
    'editPost': 'Edit post',
    'quotePost': 'Quote post',
    'editedLabel': 'edited',
    'upToDateMessage': 'Mammoth v{version} is up to date.',
    'updateAvailable': 'Update available: {tag}',
    'currentVersionArrow': 'Current version: v{current} → {tag}',
    'downloadingUpdate': 'Downloading update…',
    'downloadingPercent': 'Downloading… {pct}%',
    'skip': 'Skip',
    'later': 'Later',
    'updateNow': 'Update now',
    'download': 'Download',
  },
  'ru': {
    'tabTimeline': 'Лента',
    'tabNotifications': 'Уведомления',
    'tabTools': 'Инструменты',
    'tabAmic': 'Amic',
    'openThreadByUrl': 'Открыть ветку по URL',
    'openActivityPubThread': 'Открыть ветку ActivityPub',
    'settings': 'Настройки',
    'newPost': 'Новый пост',
    'newAmicNote': 'Новая заметка Amic',
    'view': 'Открыть',
    'cancel': 'Отмена',
    'open': 'Открыть',
    'close': 'Закрыть',
    'copy': 'Копировать',
    'retry': 'Повторить',
    'go': 'Найти',
    'browse': 'просмотр',
    'browseOnly': 'только просмотр',
    'newNotificationsCount': 'Новых уведомлений: {count}',
    'couldNotResolveUrl': 'Не удалось открыть пост по URL.',
    'timelineHome': 'Домашняя',
    'timelineLocal': 'Локальная',
    'timelineFederated': 'Федеративная',
    'noPostsYet': 'Постов пока нет. Потяните вниз для обновления.',
    'loadOlderPosts': 'Загрузить более старые',
    'oneNewPost': '1 новый пост',
    'manyNewPosts': 'Новых постов: {count}',
    'followActivityPubActor': 'Подписаться на аккаунт ActivityPub',
    'follow': 'Подписаться',
    'following': 'Вы подписаны',
    'requested': 'Запрос отправлен',
    'followsYou': 'Подписан(а) на вас',
    'expandedThread': 'Развёрнутая ветка',
    'collapse': 'Свернуть',
    'inReplyTo': 'В ответ',
    'boostedBy': '{name} репостнул(а)',
    'showOneEarlierMessage': 'Показать 1 предыдущее сообщение в ветке',
    'showManyEarlierMessages': 'Показать предыдущих сообщений: {count}',
    'showOneHiddenMessage': 'Показать 1 скрытое сообщение',
    'showManyHiddenMessages': 'Показать скрытых сообщений: {count}',
    'showOneMoreReply': 'Показать ещё 1 ответ',
    'showManyMoreReplies': 'Показать ещё ответов: {count}',
    'oneHiddenReplyBanner': '1 скрытый ответ — нажмите, чтобы развернуть',
    'manyHiddenRepliesBanner':
        'Скрытых ответов: {count} — нажмите, чтобы развернуть',
    'postBy': 'Пост от {author}',
    'replyToAuthor': 'Ответить {author}',
    'collapseAllBranches': 'Свернуть все ветки',
    'expandAllBranches': 'Развернуть все ветки',
    'collapseReplies': 'Свернуть ответы',
    'expandReplies': 'Развернуть ответы',
    'collapseBranch': 'Свернуть ветку',
    'expandBranch': 'Развернуть ветку',
    'copyCleanLink': 'Копировать чистую ссылку',
    'imageLoading': '⌛ Загрузка…',
    'imageUnavailable': 'Изображение недоступно',
    'playVideo': 'Воспроизвести видео',
    'playAudio': 'Воспроизвести аудио',
    'openInExternalPlayer': 'Открыть во внешнем плеере',
    'videoUnavailable':
        'Встроенное воспроизведение видео недоступно на этом устройстве.',
    'audioUnavailable':
        'Встроенное воспроизведение аудио недоступно на этом устройстве.',
    'play': 'Воспроизвести',
    'pause': 'Пауза',
    'replay': 'Повторить',
    'mute': 'Выключить звук',
    'unmute': 'Включить звук',
    'showSpoiler': 'Показать',
    'hideSpoiler': 'Скрыть',
    'readMore': 'читать далее',
    'imageDescriptionAlt': 'Описание изображения (ALT)',
    'showAltText': 'Показать ALT-текст',
    'altTextCopied': 'ALT-текст скопирован в буфер обмена',
    'showAlt': 'Показать ALT',
    'hideAlt': 'Скрыть ALT',
    'addAltText': 'Добавить ALT',
    'editAltText': 'Изменить ALT',
    'altTextHint': 'Опишите изображение для людей с экранными дикторами…',
    'previousImage': 'Предыдущее изображение',
    'nextImage': 'Следующее изображение',
    'translateTooltip': 'Перевести (удерживайте для выбора языка)',
    'translateToTitle': 'Перевести на…',
    'translatingTo': 'Перевод на {lang}…',
    'translatedTo': 'Переведено на {lang}',
    'original': 'Оригинал',
    'localLabel': 'Локально',
    'all': 'Все',
    'unread': 'Непрочитанные',
    'markAllRead': 'Отметить все прочитанными',
    'noUnreadNotifications': 'Нет непрочитанных уведомлений.',
    'noNotificationsYet': 'Уведомлений пока нет.',
    'signInForNotifications':
        'Войдите в аккаунт Mastodon, чтобы видеть уведомления.',
    'notificationsOnlySignedIn':
        'Уведомления доступны для авторизованных аккаунтов Mastodon.',
    'bookmarks': 'Закладки',
    'search': 'Поиск',
    'serverTools': 'Сервер',
    'toolDirectMessages': 'Личные сообщения (E2EE)',
    'toolDirectMessagesSubtitle': 'Зашифрованные ЛС и управление ключами E2EE',
    'toolFilters': 'Фильтры',
    'toolFiltersSubtitle': 'Стоп-слова, правила и скрытие на сервере',
    'toolLists': 'Списки',
    'toolListsSubtitle': 'Списки пользователей, участники и ленты',
    'toolFollowedTags': 'Отслеживаемые теги',
    'toolFollowedTagsSubtitle': 'Управление подписками на #теги и их ленты',
    'toolModeration': 'Модерация',
    'toolModerationSubtitle': 'Скрытые, заблокированные аккаунты и домены',
    'toolFavourites': 'Избранное',
    'toolFavouritesSubtitle': 'Лайкнутые посты со всех подключённых серверов',
    'toolFollowRequests': 'Запросы на подписку',
    'toolFollowRequestsSubtitle': 'Принять или отклонить запросы на подписку',
    'toolScheduledPosts': 'Отложенные посты',
    'toolScheduledPostsSubtitle':
        'Просмотр, перенос и отмена запланированных постов',
    'toolAnnouncements': 'Объявления сервера',
    'toolAnnouncementsSubtitle': 'Чтение и скрытие объявлений инстанса',
    'toolTrending': 'В тренде',
    'toolTrendingSubtitle': 'Популярные теги, посты и ссылки',
    'addFilter': 'Добавить фильтр',
    'editFilter': 'Изменить фильтр',
    'noFiltersYet': 'Серверных фильтров пока нет.',
    'createList': 'Создать список',
    'noListsYet': 'Списков пока нет.',
    'delete': 'Удалить',
    'signInMastodonTool':
        'Войдите в аккаунт Mastodon, чтобы использовать этот инструмент.',
    'signInForBookmarks': 'Войдите в аккаунт Mastodon, чтобы видеть закладки.',
    'noBookmarksYet': 'Закладок пока нет.',
    'noFavouritesYet': 'Избранного пока нет.',
    'noAnnouncementsYet': 'Активных объявлений сервера нет.',
    'noScheduledPostsYet': 'Отложенных постов нет.',
    'noConversationsYet': 'Личных переписок пока нет.',
    'noTrendingTagsYet': 'Популярных тегов нет.',
    'noTrendingPostsYet': 'Популярных постов нет.',
    'noTrendingLinksYet': 'Популярных ссылок нет.',
    'noMutedAccountsYet': 'Скрытых аккаунтов нет.',
    'noBlockedAccountsYet': 'Заблокированных аккаунтов нет.',
    'noBlockedDomainsYet': 'Заблокированных доменов нет.',
    'noFollowRequestsYet': 'Ожидающих запросов на подписку нет.',
    'loadingAmicProfile': 'Загрузка профиля Amic…',
    'couldNotLoadAmicProfile': 'Не удалось загрузить профиль Amic.',
    'removeBookmark': 'Удалить из закладок',
    'searchHint': 'Поиск постов, @пользователей, #тегов или URL',
    'posts': 'Посты',
    'users': 'Люди',
    'tags': 'Теги',
    'hashtags': 'Хэштеги',
    'accounts': 'Аккаунты',
    'searchEmptyPrompt': 'Ищите посты, людей, хэштеги на вашем сервере Федиверса или вставьте URL ActivityPub.',
    'noResultsFound': 'Ничего не найдено.',
    'searchScopeAll': 'Всё',
    'searchResetFilters': 'Сбросить фильтры',
    'searchAuthorAny': 'Кто угодно',
    'searchAuthorMe': 'Только я',
    'searchAuthorSpecific': 'Конкретный пользователь',
    'searchAuthorInputHint': 'Имя или @ник (от 2 букв)',
    'searchFilterPoll': 'Опрос',
    'searchFilterEmbed': 'Ссылка / вложение',
    'searchFilterSensitive': 'Предупреждение о контенте',
    'searchFilterLibrary': 'Моя библиотека',
    'searchFilterExact': 'Точная фраза',
    'searchDateAny': 'За всё время',
    'searchDateToday': 'Сегодня',
    'searchDatePastWeek': 'Последние 7 дней',
    'searchDatePastMonth': 'Последние 30 дней',
    'searchDateCustom': 'Выбрать даты',
    'searchDateAfter': 'После даты',
    'searchDateBefore': 'До даты',
    'searchDateExact': 'Конкретный день',
    'searchLanguageAny': 'Любой язык',
    'searchPostsBy': 'Искать посты {handle}',
    'searchTip': 'Поиск по словам находит посты тех, кто разрешил поиск; #хэштеги — любые публичные посты, известные вашему серверу.',
    'undo': 'Отменить',
    'copyText': 'Копировать текст',
    'copyLink': 'Копировать ссылку',
    'copiedToClipboard': 'Скопировано в буфер обмена',
    'viewThread': 'Открыть ветку',
    'chooseAccount': 'Выберите аккаунт',
    'quickCompose': 'Быстрый пост',
    'attachMedia': 'Прикрепить медиа',
    'createPoll': 'Создать опрос',
    'directMessage': 'Личное сообщение',
    'markRead': 'Прочитано',
    'accept': 'Принять',
    'reject': 'Отклонить',
    'removed': 'Удалено',
    'unfollow': 'Отписаться',
    'unblock': 'Разблокировать',
    'switchedToAccount': 'Переключено на {account}',
    'reply': 'Ответить',
    'bookmark': 'В закладки',
    'boost': 'Репост',
    'favourite': 'Нравится',
    'share': 'Поделиться',
    'toolHelp': 'Интерактивная справка',
    'toolHelpSubtitle': 'Понятный гид с переключателями (♻) и демо (❓)',
    'helpIntro': 'Нажмите ♻ на карточке, чтобы сразу переключить настройку. Нажмите ❓, чтобы открыть экран с быстрой демонстрацией.',
    'helpToggleTooltip': 'Переключить настройку',
    'helpDemoTooltip': 'Открыть экран и демо',
    'helpStateOn': 'ВКЛ',
    'helpStateOff': 'ВЫКЛ',
    'helpGesturesTitle': 'Мобильные жесты и быстрые действия',
    'helpGesturesDesc': 'Свайп вправо по посту — ответ, влево — закладка, двойной тап — лайк, долгое нажатие — меню действий или сворачивание ветки, свайп вниз в просмотре медиа — закрыть.',
    'helpGesturesSandboxHint': 'Попробуйте свайп вправо/влево, двойной тап или долгое нажатие на этом тестовом посте!',
    'helpRepliesTitle': 'Ветки обсуждений и ответы',
    'helpRepliesDesc': 'Обсуждения группируются в сворачиваемые деревья, чтобы вы не теряли нить разговора. Показ ответов в основной ленте можно переключать в любой момент.',
    'helpThreadLinesTitle': 'Линии вложенности веток',
    'helpThreadLinesDesc': 'Переключайте вертикальные линии ответов: монохромные, цветные по глубине или без линий.',
    'helpLongPostsTitle': 'Длинные посты («▸ читать далее»)',
    'helpLongPostsDesc': 'Посты длиннее N символов сворачиваются до первых M абзацев с кнопкой «▸ читать далее» на месте. Нажмите ♻ для смены пресета или настройте N и M в Настройках.',
    'helpLongPostsDemoHint': 'Нажмите «▸ читать далее» ниже, чтобы развернуть длинный пост на месте.',
    'helpSearchTitle': 'Визуальный поиск с иконками',
    'helpSearchDesc': 'Ищите посты, людей и хэштеги с фильтрами по автору, медиа, опросам, ссылкам, датам и языку с помощью компактных иконок вместо сложных операторов.',
    'helpSanitizeTitle': 'Очистка ссылок от трекеров',
    'helpSanitizeDesc': 'Автоматически удаляет следящие параметры (utm_*, fbclid, gclid, si, ref…) из ссылок при открытии, копировании и публикации.',
    'helpExifTitle': 'Удаление EXIF из фото',
    'helpExifDesc': 'Без потери качества очищает скрытые GPS-координаты, модель камеры и EXIF/XMP-метаданные перед загрузкой фото.',
    'helpTranslateTitle': 'Встроенный перевод',
    'helpTranslateDesc': 'Переводите посты прямо в ленте через локальный LibreTranslate/Ollama или сервер Mastodon. Удерживайте 🌐 для выбора языка.',
    'helpThemeTitle': 'Тема и оформление',
    'helpThemeDesc': 'Переключайтесь между тёмной, светлой и системной темой, а также настраивайте акцентный цвет и язык интерфейса.',
    'helpComposeTitle': 'Мультиаккаунт и видимость постов',
    'helpComposeDesc': 'Меняйте аккаунт прямо при написании, используйте автодополнение @ников после 2 букв, следите за лимитом символов сервера и задавайте видимость по умолчанию.',
    'helpDmTitle': 'E2EE-сообщения и инструменты',
    'helpDmDesc': 'Отправляйте зашифрованные личные сообщения (FEP-e2ee-dm) и управляйте списками, фильтрами, хэштегами и модерацией с помощью свайпов.',
    'helpDemoThreadTip': 'Демо: нажмите на левые линии или удерживайте ответ с комментариями, чтобы свернуть ветку; двойной тап — лайк.',
    'helpDemoSearchTip': 'Демо: нажимайте на иконки области поиска и фильтров, чтобы увидеть готовый запрос в реальном времени.',
    'helpDemoComposeTip': 'Демо: нажмите на поле аккаунта для переключения или введите @ и 2+ буквы для автодополнения.',
    'helpDemoSettingsTip': 'Демо: здесь настраиваются приватность, тема, перевод и интервал проверки уведомлений.',
    'helpDemoDmTip': 'Демо: свайпните влево по диалогу для удаления или нажмите на замок для управления E2EE-ключами.',
    'helpBefore': 'До',
    'helpAfter': 'После',
    'helpOpenSettings': 'Открыть настройки',
    'mediaCache': 'Кэш медиа',
    'mediaCacheSubtitle': 'Кэшировать изображения, аватары и превью видео/GIFV на диске (E2EE не кэшируется)',
    'mediaCacheTtl': 'Срок хранения',
    'mediaCacheMaxSize': 'Макс. размер',
    'mediaCacheUsed': 'Занято: {size}',
    'mediaCacheCleared': 'Кэш медиа очищен',
    'mediaCacheOff': 'Выкл',
    'longPosts': 'Длинные посты',
    'longPostsSubtitle': 'Сворачивать длинные посты до первых абзацев с «▸ читать далее» (0 = выкл.)',
    'longPostCharLimit': 'Сворачивать после (символов, 0 = выкл.)',
    'longPostPreviewParagraphs': 'Абзацев в предпросмотре',
    'longPostOff': 'Выкл. (0)',
    'handleEmojis': 'Эмодзи в именах',
    'handleEmojisSubtitle':
        'Как отображать обычные и серверные :эмодзи: в именах авторов',
    'handleEmojiCommonOnly': 'Только обычные',
    'handleEmojiAll': 'Все (загружать)',
    'handleEmojiSpartan': '🏴\u200D☠️ 💀 👽',
    'handleEmojiPreview': 'Предпросмотр',
    'helpHandleEmojisTitle': 'Эмодзи в именах',
    'helpHandleEmojisDesc': 'Управляет эмодзи в именах авторов: загружать серверные :эмодзи: (по умолчанию), оставлять :коды: как текст или заменять флаги на 🏴\u200D☠️, обычные эмодзи на 💀, а серверные на 👽.',
    'openInBrowser': 'Открыть в браузере',
    'replies': 'Ответы',
    'media': 'Медиа',
    'followers': 'Подписчики',
    'noPostsToShow': 'Нет постов для отображения.',
    'userNotes': 'Заметки',
    'addNote': 'Добавить заметку',
    'editNote': 'Изменить заметку',
    'noteForUser': 'Заметка о {handle}',
    'noteHint': 'Личная заметка об этом пользователе…',
    'save': 'Сохранить',
    'clear': 'Очистить',
    'server': 'Сервер',
    'noteSaved': 'Заметка сохранена',
    'visibilityPublic': 'Публичный',
    'visibilityPublicDesc': 'Виден всем и в публичных лентах',
    'visibilityUnlisted': 'Скрытый из лент',
    'visibilityUnlistedDesc': 'Публичный, но не попадает в общие ленты',
    'visibilityFollowers': 'Подписчикам',
    'visibilityFollowersDesc': 'Виден только вашим подписчикам',
    'visibilityDirect': 'Личный',
    'visibilityDirectDesc': 'Только упомянутым пользователям',
    'addAccount': 'Добавить аккаунт',
    'removeAccount': 'Удалить аккаунт',
    'showInMainFeed': 'Показывать в общей ленте',
    'showInMainFeedAlwaysOn': 'Показывать в общей ленте (всегда вкл.)',
    'noAccountsConnected': 'Аккаунты ещё не подключены. Подключите Mastodon.social, Mastodon.ml, Infosec.exchange или Amic.',
    'sanitizeLinks': 'Очищать ссылки',
    'sanitizeLinksSubtitle': 'Удалять параметры отслеживания (utm_*, fbclid, gclid, yclid, si, igsh, ref, …) при открытии, копировании и публикации ссылок.',
    'stripExif': 'Удалять EXIF из загружаемых фото',
    'stripExifSubtitle': 'Без потерь удалять метаданные EXIF, GPS, XMP и IPTC из JPEG, PNG и WebP перед загрузкой.',
    'interfaceLanguage': 'Язык интерфейса',
    'systemDefault': 'Системный',
    'theme': 'Тема',
    'themeDark': 'Тёмная',
    'themeLight': 'Светлая',
    'themeSystem': 'Системная',
    'mainColor': 'Основной цвет',
    'threadLines': 'Линии веток',
    'threadLinesMonochrome': 'Ч/Б',
    'threadLinesColored': 'Цветные',
    'threadLinesNone': 'Нет',
    'translation': 'Перевод',
    'translationLocalFirst': 'Сначала локально',
    'translationLocalOnly': 'Только локально',
    'translationInstance': 'Сервер',
    'defaultTargetLanguage': 'Язык перевода по умолчанию',
    'localEndpointLabel': 'Локальный адрес (LibreTranslate / Ollama)',
    'checkForUpdates': 'Проверить обновления',
    'checkForUpdatesSubtitle':
        'Mammoth v{version} · проверяет GitHub Releases ежедневно',
    'quitMammoth': 'Выйти из Mammoth',
    'quitMammothSubtitle':
        'Полностью закрыть приложение вместо сворачивания в системный трей',
    'editPost': 'Редактировать',
    'quotePost': 'Цитировать',
    'editedLabel': 'изменено',
    'upToDateMessage': 'Установлена актуальная версия Mammoth v{version}.',
    'updateAvailable': 'Доступно обновление: {tag}',
    'currentVersionArrow': 'Текущая версия: v{current} → {tag}',
    'downloadingUpdate': 'Загрузка обновления…',
    'downloadingPercent': 'Загрузка… {pct}%',
    'skip': 'Пропустить',
    'later': 'Позже',
    'updateNow': 'Обновить',
    'download': 'Скачать',
  },
  'de': {
    'tabTimeline': 'Timeline',
    'tabNotifications': 'Mitteilungen',
    'tabTools': 'Werkzeuge',
    'tabAmic': 'Amic',
    'openThreadByUrl': 'Thread per URL öffnen',
    'openActivityPubThread': 'ActivityPub-Thread öffnen',
    'settings': 'Einstellungen',
    'newPost': 'Neuer Beitrag',
    'newAmicNote': 'Neue Amic-Notiz',
    'view': 'Ansehen',
    'cancel': 'Abbrechen',
    'open': 'Öffnen',
    'close': 'Schließen',
    'copy': 'Kopieren',
    'retry': 'Erneut versuchen',
    'go': 'Los',
    'browse': 'nur lesen',
    'browseOnly': 'nur lesen',
    'newNotificationsCount': '{count} neue Mitteilungen',
    'couldNotResolveUrl': 'Beitrags-URL konnte nicht aufgelöst werden.',
    'timelineHome': 'Start',
    'timelineLocal': 'Lokal',
    'timelineFederated': 'Föderiert',
    'noPostsYet': 'Noch keine Beiträge. Zum Aktualisieren ziehen.',
    'loadOlderPosts': 'Ältere Beiträge laden',
    'oneNewPost': '1 neuer Beitrag',
    'manyNewPosts': '{count} neue Beiträge',
    'followActivityPubActor': 'ActivityPub-Konto folgen',
    'follow': 'Folgen',
    'following': 'Folge ich',
    'requested': 'Angefragt',
    'followsYou': 'Folgt dir',
    'expandedThread': 'Aufgeklappter Thread',
    'collapse': 'Einklappen',
    'inReplyTo': 'Antwort auf',
    'boostedBy': '{name} hat geboostet',
    'showOneEarlierMessage': '1 früheren Beitrag im Thread anzeigen',
    'showManyEarlierMessages': '{count} frühere Beiträge im Thread anzeigen',
    'showOneHiddenMessage': '1 ausgeblendeten Beitrag anzeigen',
    'showManyHiddenMessages': '{count} ausgeblendete Beiträge anzeigen',
    'showOneMoreReply': '1 weitere Antwort anzeigen',
    'showManyMoreReplies': '{count} weitere Antworten anzeigen',
    'oneHiddenReplyBanner': '1 ausgeblendete Antwort — tippen zum Öffnen',
    'manyHiddenRepliesBanner':
        '{count} ausgeblendete Antworten — tippen zum Öffnen',
    'postBy': 'Beitrag von {author}',
    'replyToAuthor': 'Antwort an {author}',
    'collapseAllBranches': 'Alle Zweige einklappen',
    'expandAllBranches': 'Alle Zweige ausklappen',
    'collapseReplies': 'Antworten einklappen',
    'expandReplies': 'Antworten ausklappen',
    'collapseBranch': 'Zweig einklappen',
    'expandBranch': 'Zweig ausklappen',
    'copyCleanLink': 'Bereinigten Link kopieren',
    'imageLoading': '⌛ Laden…',
    'imageUnavailable': 'Bild nicht verfügbar',
    'playVideo': 'Video abspielen',
    'playAudio': 'Audio abspielen',
    'openInExternalPlayer': 'Im externen Player öffnen',
    'videoUnavailable':
        'Eingebettete Videowiedergabe ist auf diesem Gerät nicht verfügbar.',
    'audioUnavailable':
        'Eingebettete Audiowiedergabe ist auf diesem Gerät nicht verfügbar.',
    'play': 'Abspielen',
    'pause': 'Pause',
    'replay': 'Erneut abspielen',
    'mute': 'Stumm',
    'unmute': 'Ton an',
    'showSpoiler': 'Anzeigen',
    'hideSpoiler': 'Ausblenden',
    'readMore': 'weiterlesen',
    'imageDescriptionAlt': 'Bildbeschreibung (ALT)',
    'showAltText': 'ALT-Text anzeigen',
    'altTextCopied': 'ALT-Text in die Zwischenablage kopiert',
    'showAlt': 'ALT zeigen',
    'hideAlt': 'ALT ausblenden',
    'addAltText': 'ALT hinzufügen',
    'editAltText': 'ALT bearbeiten',
    'altTextHint': 'Beschreibe dieses Bild für Menschen mit Screenreadern…',
    'previousImage': 'Vorheriges Bild',
    'nextImage': 'Nächstes Bild',
    'translateTooltip': 'Übersetzen (gedrückt halten für Sprache)',
    'translateToTitle': 'Übersetzen nach…',
    'translatingTo': 'Übersetze nach {lang}…',
    'translatedTo': 'Übersetzt nach {lang}',
    'original': 'Original',
    'localLabel': 'Lokal',
    'all': 'Alle',
    'unread': 'Ungelesen',
    'markAllRead': 'Alle als gelesen markieren',
    'noUnreadNotifications': 'Keine ungelesenen Mitteilungen.',
    'noNotificationsYet': 'Noch keine Mitteilungen.',
    'signInForNotifications':
        'Melde dich bei einem Mastodon-Konto an, um Mitteilungen zu sehen.',
    'notificationsOnlySignedIn':
        'Mitteilungen sind für angemeldete Mastodon-Konten verfügbar.',
    'bookmarks': 'Lesezeichen',
    'search': 'Suche',
    'serverTools': 'Server',
    'toolDirectMessages': 'Direktnachrichten (E2EE)',
    'toolDirectMessagesSubtitle':
        'Verschlüsselte DMs & E2EE-Schlüsselverwaltung',
    'toolFilters': 'Filter',
    'toolFiltersSubtitle':
        'Stoppwörter, Stichwortregeln & serverseitiges Ausblenden',
    'toolLists': 'Listen',
    'toolListsSubtitle': 'Eigene Listen, Mitglieder & Listen-Timelines',
    'toolFollowedTags': 'Gefolgte Hashtags',
    'toolFollowedTagsSubtitle': 'Gefolgte #Tags verwalten und Timelines öffnen',
    'toolModeration': 'Moderation',
    'toolModerationSubtitle':
        'Stummgeschaltete & blockierte Konten sowie Domains',
    'toolFavourites': 'Favoriten',
    'toolFavouritesSubtitle': 'Favorisierte Beiträge deiner verbundenen Server',
    'toolFollowRequests': 'Folgeanfragen',
    'toolFollowRequestsSubtitle':
        'Ausstehende Folgeanfragen annehmen oder ablehnen',
    'toolScheduledPosts': 'Geplante Beiträge',
    'toolScheduledPostsSubtitle':
        'Geplante Beiträge ansehen, verschieben oder abbrechen',
    'toolAnnouncements': 'Ankündigungen',
    'toolAnnouncementsSubtitle': 'Server-Ankündigungen lesen und schließen',
    'toolTrending': 'Trends',
    'toolTrendingSubtitle': 'Angesagte Hashtags, Beiträge und Links',
    'addFilter': 'Filter hinzufügen',
    'editFilter': 'Filter bearbeiten',
    'noFiltersYet': 'Noch keine serverseitigen Filter.',
    'createList': 'Liste erstellen',
    'noListsYet': 'Noch keine Listen.',
    'delete': 'Löschen',
    'signInMastodonTool':
        'Melde dich bei einem Mastodon-Konto an, um dieses Werkzeug zu nutzen.',
    'signInForBookmarks':
        'Melde dich bei einem Mastodon-Konto an, um Lesezeichen zu sehen.',
    'noBookmarksYet': 'Noch keine Lesezeichen.',
    'noFavouritesYet': 'Noch keine Favoriten.',
    'noAnnouncementsYet': 'Keine aktiven Server-Ankündigungen.',
    'noScheduledPostsYet': 'Keine geplanten Beiträge.',
    'noConversationsYet': 'Noch keine Direktnachrichten.',
    'noTrendingTagsYet': 'Keine angesagten Hashtags.',
    'noTrendingPostsYet': 'Keine angesagten Beiträge.',
    'noTrendingLinksYet': 'Keine angesagten Links.',
    'noMutedAccountsYet': 'Keine stummgeschalteten Konten.',
    'noBlockedAccountsYet': 'Keine blockierten Konten.',
    'noBlockedDomainsYet': 'Keine blockierten Domains.',
    'noFollowRequestsYet': 'Keine ausstehenden Folgeanfragen.',
    'loadingAmicProfile': 'Amic-Profil wird geladen…',
    'couldNotLoadAmicProfile': 'Amic-Profil konnte nicht geladen werden.',
    'removeBookmark': 'Lesezeichen entfernen',
    'searchHint': 'Beiträge, @Nutzer, #Tags oder URL suchen',
    'posts': 'Beiträge',
    'users': 'Nutzer',
    'tags': 'Tags',
    'hashtags': 'Hashtags',
    'accounts': 'Konten',
    'searchEmptyPrompt': 'Durchsuche deine Fediverse-Instanz nach Beiträgen, Personen, Hashtags oder füge eine ActivityPub-URL ein.',
    'noResultsFound': 'Keine Ergebnisse gefunden.',
    'searchScopeAll': 'Alles',
    'searchResetFilters': 'Filter zurücksetzen',
    'searchAuthorAny': 'Alle',
    'searchAuthorMe': 'Nur ich',
    'searchAuthorSpecific': 'Bestimmte Person',
    'searchAuthorInputHint': 'Name oder @Benutzer (ab 2 Zeichen)',
    'searchFilterPoll': 'Umfrage',
    'searchFilterEmbed': 'Link / Einbettung',
    'searchFilterSensitive': 'Inhaltswarnung',
    'searchFilterLibrary': 'Meine Bibliothek',
    'searchFilterExact': 'Exakte Wortgruppe',
    'searchDateAny': 'Jederzeit',
    'searchDateToday': 'Heute',
    'searchDatePastWeek': 'Letzte 7 Tage',
    'searchDatePastMonth': 'Letzte 30 Tage',
    'searchDateCustom': 'Datum wählen',
    'searchDateAfter': 'Nach Datum',
    'searchDateBefore': 'Vor Datum',
    'searchDateExact': 'Genauer Tag',
    'searchLanguageAny': 'Beliebige Sprache',
    'searchPostsBy': 'Beiträge von {handle} suchen',
    'searchTip': 'Die Stichwortsuche findet freigegebene Beiträge; #Hashtags finden alle öffentlichen Beiträge, die dein Server kennt.',
    'undo': 'Rückgängig',
    'copyText': 'Text kopieren',
    'copyLink': 'Link kopieren',
    'copiedToClipboard': 'In die Zwischenablage kopiert',
    'viewThread': 'Thread anzeigen',
    'chooseAccount': 'Konto wählen',
    'quickCompose': 'Schnell verfassen',
    'attachMedia': 'Medien anhängen',
    'createPoll': 'Umfrage erstellen',
    'directMessage': 'Direktnachricht',
    'markRead': 'Als gelesen markieren',
    'accept': 'Annehmen',
    'reject': 'Ablehnen',
    'removed': 'Entfernt',
    'unfollow': 'Entfolgen',
    'unblock': 'Entsperren',
    'switchedToAccount': 'Gewechselt zu {account}',
    'reply': 'Antworten',
    'bookmark': 'Lesezeichen',
    'boost': 'Boosten',
    'favourite': 'Favorit',
    'share': 'Teilen',
    'toolHelp': 'Interaktive Hilfe',
    'toolHelpSubtitle':
        'Verständliche Anleitung mit Live-Schaltern (♻) & Demos (❓)',
    'helpIntro': 'Tippe auf ♻, um eine Einstellung direkt umzuschalten. Tippe auf ❓, um den Bereich mit einer kurzen Demo zu öffnen.',
    'helpToggleTooltip': 'Einstellung umschalten',
    'helpDemoTooltip': 'Bereich & Demo öffnen',
    'helpStateOn': 'AN',
    'helpStateOff': 'AUS',
    'helpGesturesTitle': 'Mobile Gesten & Kurzbefehle',
    'helpGesturesDesc': 'Wische Beiträge nach rechts zum Antworten oder links für Lesezeichen, doppeltippe für Favoriten, halte gedrückt für Aktionen oder Zweige und wische im Medienviewer nach unten.',
    'helpGesturesSandboxHint': 'Probiere Wischen (rechts/links), Doppeltippen oder Gedrückthalten an diesem Beispielbeitrag aus!',
    'helpRepliesTitle': 'Thread-Feed & Antworten',
    'helpRepliesDesc': 'Gespräche werden als einklappbare Bäume gruppiert. Blende Antworten im Haupt-Feed jederzeit ein oder aus.',
    'helpThreadLinesTitle': 'Thread-Linien',
    'helpThreadLinesDesc': 'Wechsle vertikale Antwortlinien zwischen Monochrom, Farbig nach Tiefe oder ohne Linien.',
    'helpLongPostsTitle': 'Lange Beiträge („▸ weiterlesen“)',
    'helpLongPostsDesc': 'Beiträge mit mehr als N Zeichen werden auf die ersten M Absätze mit „▸ weiterlesen“ gekürzt. Tippe auf ♻ für Voreinstellungen oder passe N und M in den Einstellungen an.',
    'helpLongPostsDemoHint': 'Tippe unten auf „▸ weiterlesen“, um den langen Beitrag direkt auszuklappen.',
    'helpSearchTitle': 'Visuelle Icon-Suche',
    'helpSearchDesc': 'Filtere Beiträge, Nutzer und Hashtags nach Autor, Medien, Umfragen, Links, Datum und Sprache über kompakte Symbole.',
    'helpSanitizeTitle': 'Link-Bereinigung',
    'helpSanitizeDesc': 'Entfernt automatisch Tracking-Parameter (utm_*, fbclid, gclid, si, ref…) beim Öffnen, Teilen und Veröffentlichen.',
    'helpExifTitle': 'EXIF-Metadaten entfernen',
    'helpExifDesc': 'Entfernt verlustfrei versteckte GPS-Daten, Kameramodelle und EXIF/XMP-Metadaten vor dem Hochladen von Fotos.',
    'helpTranslateTitle': 'Inline-Übersetzung',
    'helpTranslateDesc': 'Übersetze Beiträge direkt im Feed per lokalem LibreTranslate/Ollama oder über deine Instanz. Halte 🌐 gedrückt für die Sprachwahl.',
    'helpThemeTitle': 'Design & Erscheinungsbild',
    'helpThemeDesc': 'Wechsle zwischen Dunkel, Hell und System und passe Akzentfarbe sowie Oberflächensprache an.',
    'helpComposeTitle': 'Multi-Konto & Sichtbarkeit',
    'helpComposeDesc': 'Wechsle beim Schreiben das Konto, nutze @Erwähnung-Autovervollständigung ab 2 Zeichen, sieh das Server-Zeichenlimit und wähle die Standard-Sichtbarkeit.',
    'helpDmTitle': 'E2EE-Direktnachrichten & Werkzeuge',
    'helpDmDesc': 'Sende Ende-zu-Ende-verschlüsselte Direktnachrichten (FEP-e2ee-dm) und verwalte Listen, Filter, Hashtags und Moderation per Wischgeste.',
    'helpDemoThreadTip': 'Demo: Tippe auf die linken Linien oder halte eine Antwort gedrückt, um den Zweig einzuklappen; Doppeltipp favorisiert.',
    'helpDemoSearchTip': 'Demo: Tippe auf Bereichs- und Filtersymbole, um die Suchabfrage live aufzubauen.',
    'helpDemoComposeTip': 'Demo: Tippe auf das Konto-Feld zum Wechseln oder gib @ plus 2+ Buchstaben ein.',
    'helpDemoSettingsTip': 'Demo: Passe hier Datenschutz, Design, Übersetzung und Abrufintervall an.',
    'helpDemoDmTip': 'Demo: Wische eine Unterhaltung nach links zum Löschen oder tippe auf das Schloss für E2EE-Schlüssel.',
    'helpBefore': 'Vorher',
    'helpAfter': 'Nachher',
    'helpOpenSettings': 'Einstellungen öffnen',
    'mediaCache': 'Medien-Cache',
    'mediaCacheSubtitle': 'Bilder, Avatare und Video-/GIFV-Vorschaubilder lokal speichern (E2EE wird nie zwischengespeichert)',
    'mediaCacheTtl': 'Aufbewahrung',
    'mediaCacheMaxSize': 'Max. Größe',
    'mediaCacheUsed': 'Belegt: {size}',
    'mediaCacheCleared': 'Medien-Cache geleert',
    'mediaCacheOff': 'Aus',
    'longPosts': 'Lange Beiträge',
    'longPostsSubtitle': 'Lange Beiträge auf die ersten Absätze mit „▸ weiterlesen“ kürzen (0 = aus)',
    'longPostCharLimit': 'Kürzen ab (Zeichen, 0 = aus)',
    'longPostPreviewParagraphs': 'Absätze in der Vorschau',
    'longPostOff': 'Aus (0)',
    'handleEmojis': 'Emojis in Namen',
    'handleEmojisSubtitle': 'Wie Unicode- und Instanz-Emojis (:shortcode:) in Autorennamen angezeigt werden',
    'handleEmojiCommonOnly': 'Nur Standard',
    'handleEmojiAll': 'Alle (laden)',
    'handleEmojiSpartan': '🏴\u200D☠️ 💀 👽',
    'handleEmojiPreview': 'Vorschau',
    'helpHandleEmojisTitle': 'Emojis in Namen',
    'helpHandleEmojisDesc': 'Steuert Emojis in Anzeigenamen: Instanz-:shortcodes: laden (Standard), als Text belassen oder Flaggen durch 🏴\u200D☠️, Standard-Emojis durch 💀 und Instanz-Emojis durch 👽 ersetzen.',
    'openInBrowser': 'Im Browser öffnen',
    'replies': 'Antworten',
    'media': 'Medien',
    'followers': 'Follower',
    'noPostsToShow': 'Keine Beiträge vorhanden.',
    'userNotes': 'Notizen',
    'addNote': 'Notiz hinzufügen',
    'editNote': 'Notiz bearbeiten',
    'noteForUser': 'Notiz für {handle}',
    'noteHint': 'Persönliche Notiz zu diesem Nutzer…',
    'save': 'Speichern',
    'clear': 'Leeren',
    'server': 'Server',
    'noteSaved': 'Notiz gespeichert',
    'visibilityPublic': 'Öffentlich',
    'visibilityPublicDesc': 'Für alle und in öffentlichen Timelines sichtbar',
    'visibilityUnlisted': 'Nicht gelistet',
    'visibilityUnlistedDesc': 'Öffentlich, aber nicht in Entdecken-Feeds',
    'visibilityFollowers': 'Follower',
    'visibilityFollowersDesc': 'Nur für deine Follower sichtbar',
    'visibilityDirect': 'Direkt',
    'visibilityDirectDesc': 'Nur für erwähnte Personen',
    'addAccount': 'Konto hinzufügen',
    'removeAccount': 'Konto entfernen',
    'showInMainFeed': 'Im Hauptfeed anzeigen',
    'showInMainFeedAlwaysOn': 'Im Hauptfeed anzeigen (immer an)',
    'noAccountsConnected': 'Noch keine Konten verbunden. Verbinde Mastodon.social, Mastodon.ml, Infosec.exchange oder Amic.',
    'sanitizeLinks': 'Links bereinigen',
    'sanitizeLinksSubtitle': 'Tracking-Parameter (utm_*, fbclid, gclid, yclid, si, igsh, ref, …) beim Öffnen, Teilen und Posten entfernen.',
    'stripExif': 'EXIF aus hochgeladenen Fotos entfernen',
    'stripExifSubtitle': 'EXIF-, GPS-, XMP- und IPTC-Metadaten verlustfrei aus JPEG, PNG und WebP vor dem Hochladen entfernen.',
    'interfaceLanguage': 'Oberflächensprache',
    'systemDefault': 'System',
    'theme': 'Design',
    'themeDark': 'Dunkel',
    'themeLight': 'Hell',
    'themeSystem': 'System',
    'mainColor': 'Akzentfarbe',
    'threadLines': 'Thread-Linien',
    'threadLinesMonochrome': 'S/W',
    'threadLinesColored': 'Farbig',
    'threadLinesNone': 'Keine',
    'translation': 'Übersetzung',
    'translationLocalFirst': 'Lokal zuerst',
    'translationLocalOnly': 'Nur lokal',
    'translationInstance': 'Instanz',
    'defaultTargetLanguage': 'Standard-Zielsprache',
    'localEndpointLabel': 'Lokaler Endpunkt (LibreTranslate / Ollama)',
    'checkForUpdates': 'Nach Updates suchen',
    'checkForUpdatesSubtitle':
        'Mammoth v{version} · prüft täglich GitHub Releases',
    'quitMammoth': 'Mammoth beenden',
    'quitMammothSubtitle':
        'App vollständig beenden statt im System-Tray auszublenden',
    'editPost': 'Beitrag bearbeiten',
    'quotePost': 'Beitrag zitieren',
    'editedLabel': 'bearbeitet',
    'upToDateMessage': 'Mammoth v{version} ist auf dem neuesten Stand.',
    'updateAvailable': 'Update verfügbar: {tag}',
    'currentVersionArrow': 'Aktuelle Version: v{current} → {tag}',
    'downloadingUpdate': 'Update wird heruntergeladen…',
    'downloadingPercent': 'Herunterladen… {pct}%',
    'skip': 'Überspringen',
    'later': 'Später',
    'updateNow': 'Jetzt aktualisieren',
    'download': 'Herunterladen',
  },
  'es': {
    'tabTimeline': 'Inicio',
    'tabNotifications': 'Notificaciones',
    'tabTools': 'Herramientas',
    'tabAmic': 'Amic',
    'openThreadByUrl': 'Abrir hilo por URL',
    'openActivityPubThread': 'Abrir hilo de ActivityPub',
    'settings': 'Ajustes',
    'newPost': 'Nueva publicación',
    'newAmicNote': 'Nueva nota de Amic',
    'view': 'Ver',
    'cancel': 'Cancelar',
    'open': 'Abrir',
    'close': 'Cerrar',
    'copy': 'Copiar',
    'retry': 'Reintentar',
    'go': 'Ir',
    'browse': 'solo lectura',
    'browseOnly': 'solo lectura',
    'newNotificationsCount': '{count} notificaciones nuevas',
    'couldNotResolveUrl': 'No se pudo resolver la URL de la publicación.',
    'timelineHome': 'Inicio',
    'timelineLocal': 'Local',
    'timelineFederated': 'Federada',
    'noPostsYet': 'Aún no hay publicaciones. Desliza para actualizar.',
    'loadOlderPosts': 'Cargar publicaciones anteriores',
    'oneNewPost': '1 publicación nueva',
    'manyNewPosts': '{count} publicaciones nuevas',
    'followActivityPubActor': 'Seguir cuenta de ActivityPub',
    'follow': 'Seguir',
    'following': 'Siguiendo',
    'requested': 'Solicitado',
    'followsYou': 'Te sigue',
    'expandedThread': 'Hilo desplegado',
    'collapse': 'Contraer',
    'inReplyTo': 'En respuesta a',
    'boostedBy': '{name} impulsó',
    'showOneEarlierMessage': 'Mostrar 1 mensaje anterior en el hilo',
    'showManyEarlierMessages': 'Mostrar {count} mensajes anteriores en el hilo',
    'showOneHiddenMessage': 'Mostrar 1 mensaje oculto',
    'showManyHiddenMessages': 'Mostrar {count} mensajes ocultos',
    'showOneMoreReply': 'Mostrar 1 respuesta más',
    'showManyMoreReplies': 'Mostrar {count} respuestas más',
    'oneHiddenReplyBanner': '1 respuesta oculta — pulsa para desplegar',
    'manyHiddenRepliesBanner':
        '{count} respuestas ocultas — pulsa para desplegar',
    'postBy': 'Publicación de {author}',
    'replyToAuthor': 'Responder a {author}',
    'collapseAllBranches': 'Contraer todas las ramas',
    'expandAllBranches': 'Desplegar todas las ramas',
    'collapseReplies': 'Contraer respuestas',
    'expandReplies': 'Desplegar respuestas',
    'collapseBranch': 'Contraer rama',
    'expandBranch': 'Desplegar rama',
    'copyCleanLink': 'Copiar enlace limpio',
    'imageLoading': '⌛ Cargando…',
    'imageUnavailable': 'Imagen no disponible',
    'playVideo': 'Reproducir vídeo',
    'playAudio': 'Reproducir audio',
    'openInExternalPlayer': 'Abrir en reproductor externo',
    'videoUnavailable': 'La reproducción integrada de vídeo no está disponible en este dispositivo.',
    'audioUnavailable': 'La reproducción integrada de audio no está disponible en este dispositivo.',
    'play': 'Reproducir',
    'pause': 'Pausar',
    'replay': 'Repetir',
    'mute': 'Silenciar',
    'unmute': 'Activar sonido',
    'showSpoiler': 'Mostrar',
    'hideSpoiler': 'Ocultar',
    'readMore': 'leer más',
    'imageDescriptionAlt': 'Descripción de la imagen (ALT)',
    'showAltText': 'Mostrar texto ALT',
    'altTextCopied': 'Texto ALT copiado al portapapeles',
    'showAlt': 'Mostrar ALT',
    'hideAlt': 'Ocultar ALT',
    'addAltText': 'Añadir ALT',
    'editAltText': 'Editar ALT',
    'altTextHint':
        'Describe esta imagen para personas que usan lectores de pantalla…',
    'previousImage': 'Imagen anterior',
    'nextImage': 'Imagen siguiente',
    'translateTooltip': 'Traducir (mantén pulsado para elegir idioma)',
    'translateToTitle': 'Traducir a…',
    'translatingTo': 'Traduciendo a {lang}…',
    'translatedTo': 'Traducido a {lang}',
    'original': 'Original',
    'localLabel': 'Local',
    'all': 'Todas',
    'unread': 'No leídas',
    'markAllRead': 'Marcar todo como leído',
    'noUnreadNotifications': 'No hay notificaciones sin leer.',
    'noNotificationsYet': 'Aún no hay notificaciones.',
    'signInForNotifications':
        'Inicia sesión en una cuenta de Mastodon para ver las notificaciones.',
    'notificationsOnlySignedIn': 'Las notificaciones están disponibles para cuentas de Mastodon conectadas.',
    'bookmarks': 'Marcadores',
    'search': 'Buscar',
    'serverTools': 'Servidor',
    'toolDirectMessages': 'Mensajes directos (E2EE)',
    'toolDirectMessagesSubtitle':
        'Bandeja de MD cifrados y gestión de claves E2EE',
    'toolFilters': 'Filtros',
    'toolFiltersSubtitle': 'Palabras clave y ocultación en el servidor',
    'toolLists': 'Listas',
    'toolListsSubtitle': 'Listas personalizadas, miembros y cronologías',
    'toolFollowedTags': 'Etiquetas seguidas',
    'toolFollowedTagsSubtitle': 'Gestionar #etiquetas seguidas y ver sus hilos',
    'toolModeration': 'Moderación',
    'toolModerationSubtitle':
        'Cuentas silenciadas, bloqueadas y dominios bloqueados',
    'toolFavourites': 'Favoritos',
    'toolFavouritesSubtitle':
        'Publicaciones favoritas en tus servidores conectados',
    'toolFollowRequests': 'Solicitudes de seguimiento',
    'toolFollowRequestsSubtitle': 'Aceptar o rechazar solicitudes pendientes',
    'toolScheduledPosts': 'Publicaciones programadas',
    'toolScheduledPostsSubtitle': 'Ver, reprogramar o cancelar publicaciones',
    'toolAnnouncements': 'Anuncios',
    'toolAnnouncementsSubtitle': 'Leer y descartar anuncios del servidor',
    'toolTrending': 'Tendencias',
    'toolTrendingSubtitle': 'Etiquetas, publicaciones y enlaces populares',
    'addFilter': 'Añadir filtro',
    'editFilter': 'Editar filtro',
    'noFiltersYet': 'Aún no hay filtros en el servidor.',
    'createList': 'Crear lista',
    'noListsYet': 'Aún no hay listas.',
    'delete': 'Eliminar',
    'signInMastodonTool':
        'Inicia sesión en una cuenta de Mastodon para usar esta herramienta.',
    'signInForBookmarks':
        'Inicia sesión en una cuenta de Mastodon para ver tus marcadores.',
    'noBookmarksYet': 'Aún no hay marcadores.',
    'noFavouritesYet': 'Aún no hay favoritos.',
    'noAnnouncementsYet': 'No hay anuncios activos del servidor.',
    'noScheduledPostsYet': 'No hay publicaciones programadas.',
    'noConversationsYet': 'Aún no hay conversaciones directas.',
    'noTrendingTagsYet': 'No hay etiquetas en tendencia.',
    'noTrendingPostsYet': 'No hay publicaciones en tendencia.',
    'noTrendingLinksYet': 'No hay enlaces en tendencia.',
    'noMutedAccountsYet': 'No hay cuentas silenciadas.',
    'noBlockedAccountsYet': 'No hay cuentas bloqueadas.',
    'noBlockedDomainsYet': 'No hay dominios bloqueados.',
    'noFollowRequestsYet': 'No hay solicitudes de seguimiento pendientes.',
    'loadingAmicProfile': 'Cargando tu perfil de Amic…',
    'couldNotLoadAmicProfile': 'No se pudo cargar tu perfil de Amic.',
    'removeBookmark': 'Quitar marcador',
    'searchHint': 'Buscar publicaciones, @usuarios, #etiquetas o URL',
    'posts': 'Publicaciones',
    'users': 'Usuarios',
    'tags': 'Etiquetas',
    'hashtags': 'Etiquetas',
    'accounts': 'Cuentas',
    'searchEmptyPrompt': 'Busca en tu instancia del Fediverso publicaciones, personas, etiquetas o pega una URL de ActivityPub.',
    'noResultsFound': 'No se encontraron resultados.',
    'searchScopeAll': 'Todo',
    'searchResetFilters': 'Restablecer filtros',
    'searchAuthorAny': 'Cualquiera',
    'searchAuthorMe': 'Solo yo',
    'searchAuthorSpecific': 'Persona específica',
    'searchAuthorInputHint': 'Nombre o @usuario (2+ letras)',
    'searchFilterPoll': 'Encuesta',
    'searchFilterEmbed': 'Enlace / incrustado',
    'searchFilterSensitive': 'Aviso de contenido',
    'searchFilterLibrary': 'Mi biblioteca',
    'searchFilterExact': 'Frase exacta',
    'searchDateAny': 'Cualquier fecha',
    'searchDateToday': 'Hoy',
    'searchDatePastWeek': 'Últimos 7 días',
    'searchDatePastMonth': 'Últimos 30 días',
    'searchDateCustom': 'Elegir fechas',
    'searchDateAfter': 'Después de',
    'searchDateBefore': 'Antes de',
    'searchDateExact': 'Día exacto',
    'searchLanguageAny': 'Cualquier idioma',
    'searchPostsBy': 'Buscar publicaciones de {handle}',
    'searchTip': 'La búsqueda por palabras encuentra publicaciones autorizadas; las #etiquetas encuentran cualquier publicación pública que conozca tu servidor.',
    'undo': 'Deshacer',
    'copyText': 'Copiar texto',
    'copyLink': 'Copiar enlace',
    'copiedToClipboard': 'Copiado al portapapeles',
    'viewThread': 'Ver hilo',
    'chooseAccount': 'Elegir cuenta',
    'quickCompose': 'Redacción rápida',
    'attachMedia': 'Adjuntar multimedia',
    'createPoll': 'Crear encuesta',
    'directMessage': 'Mensaje directo',
    'markRead': 'Marcar leído',
    'accept': 'Aceptar',
    'reject': 'Rechazar',
    'removed': 'Eliminado',
    'unfollow': 'Dejar de seguir',
    'unblock': 'Desbloquear',
    'switchedToAccount': 'Cambiado a {account}',
    'reply': 'Responder',
    'bookmark': 'Marcador',
    'boost': 'Impulsar',
    'favourite': 'Favorito',
    'share': 'Compartir',
    'toolHelp': 'Ayuda interactiva',
    'toolHelpSubtitle': 'Guía sencilla con ajustes en vivo (♻) y demos (❓)',
    'helpIntro': 'Toca ♻ en cualquier tarjeta para cambiar ese ajuste al instante. Toca ❓ para abrir la pantalla con una demostración rápida.',
    'helpToggleTooltip': 'Cambiar este ajuste',
    'helpDemoTooltip': 'Abrir pantalla y demo',
    'helpStateOn': 'SÍ',
    'helpStateOff': 'NO',
    'helpGesturesTitle': 'Gestos móviles y atajos',
    'helpGesturesDesc': 'Desliza publicaciones a la derecha para responder o a la izquierda para marcador, doble toque para favorito, pulsación larga para acciones o plegar ramas y desliza abajo en fotos para cerrar.',
    'helpGesturesSandboxHint': '¡Prueba a deslizar (derecha/izquierda), hacer doble toque o mantener pulsada esta publicación de ejemplo!',
    'helpRepliesTitle': 'Hilos y respuestas en el feed',
    'helpRepliesDesc': 'Las conversaciones se agrupan en árboles plegables. Muestra u oculta las respuestas en el feed principal cuando quieras.',
    'helpThreadLinesTitle': 'Líneas de hilo',
    'helpThreadLinesDesc': 'Alterna las líneas verticales de respuesta entre monocromo, colores por nivel o sin líneas.',
    'helpLongPostsTitle': 'Publicaciones largas («▸ leer más»)',
    'helpLongPostsDesc': 'Las publicaciones con más de N símbolos se contraen a los primeros M párrafos con «▸ leer más» en el sitio. Pulsa ♻ para alternar ajustes o configura N y M en Ajustes.',
    'helpLongPostsDemoHint': 'Pulsa «▸ leer más» abajo para expandir la publicación larga en el sitio.',
    'helpSearchTitle': 'Búsqueda visual con iconos',
    'helpSearchDesc': 'Filtra publicaciones, personas y etiquetas por autor, multimedia, encuestas, enlaces, fechas e idioma con botones de iconos compactos.',
    'helpSanitizeTitle': 'Limpieza de enlaces',
    'helpSanitizeDesc': 'Elimina automáticamente parámetros de rastreo (utm_*, fbclid, gclid, si, ref…) al abrir, compartir o publicar enlaces.',
    'helpExifTitle': 'Eliminación de EXIF en fotos',
    'helpExifDesc': 'Elimina sin pérdida de calidad coordenadas GPS, modelo de cámara y metadatos EXIF/XMP antes de subir fotos.',
    'helpTranslateTitle': 'Traducción integrada',
    'helpTranslateDesc': 'Traduce publicaciones en el feed usando LibreTranslate/Ollama local o tu instancia. Mantén pulsado 🌐 para elegir idioma.',
    'helpThemeTitle': 'Tema y apariencia',
    'helpThemeDesc': 'Cambia entre tema oscuro, claro y del sistema, y personaliza el color de acento y el idioma de la interfaz.',
    'helpComposeTitle': 'Redacción multicuenta y visibilidad',
    'helpComposeDesc': 'Cambia de cuenta al escribir, usa autocompletado de @menciones tras 2 letras, consulta el límite real de caracteres del servidor y elige tu visibilidad predeterminada.',
    'helpDmTitle': 'Mensajes directos E2EE y herramientas',
    'helpDmDesc': 'Envía mensajes directos cifrados de extremo a extremo (FEP-e2ee-dm) y gestiona listas, filtros, etiquetas y moderación con gestos.',
    'helpDemoThreadTip': 'Demo: toca las líneas izquierdas o mantén pulsada una respuesta para plegar su rama; doble toque para favorito.',
    'helpDemoSearchTip': 'Demo: toca los iconos de alcance y filtros para ver cómo se construye la consulta al instante.',
    'helpDemoComposeTip': 'Demo: toca el selector de cuenta para cambiarla o escribe @ seguido de 2+ letras.',
    'helpDemoSettingsTip': 'Demo: ajusta aquí privacidad, apariencia, traducción e intervalo de notificaciones.',
    'helpDemoDmTip': 'Demo: desliza a la izquierda una conversación para borrarla o toca el candado para claves E2EE.',
    'helpBefore': 'Antes',
    'helpAfter': 'Después',
    'helpOpenSettings': 'Abrir ajustes',
    'mediaCache': 'Caché de medios',
    'mediaCacheSubtitle': 'Guardar imágenes, avatares y portadas de vídeo/GIFV en disco (E2EE nunca se guarda)',
    'mediaCacheTtl': 'Retención',
    'mediaCacheMaxSize': 'Tamaño máximo',
    'mediaCacheUsed': 'Usado: {size}',
    'mediaCacheCleared': 'Caché de medios borrada',
    'mediaCacheOff': 'No',
    'longPosts': 'Publicaciones largas',
    'longPostsSubtitle': 'Contraer publicaciones largas a sus primeros párrafos con «▸ leer más» (0 = desactivado)',
    'longPostCharLimit': 'Contraer a partir de (símbolos, 0 = desactivado)',
    'longPostPreviewParagraphs': 'Párrafos de vista previa',
    'longPostOff': 'No (0)',
    'handleEmojis': 'Emojis en nombres',
    'handleEmojisSubtitle': 'Cómo mostrar emojis Unicode y :códigos: de instancia en los nombres de autor',
    'handleEmojiCommonOnly': 'Solo comunes',
    'handleEmojiAll': 'Todos (descargar)',
    'handleEmojiSpartan': '🏴\u200D☠️ 💀 👽',
    'handleEmojiPreview': 'Vista previa',
    'helpHandleEmojisTitle': 'Emojis en nombres',
    'helpHandleEmojisDesc': 'Controla los emojis en los nombres: descargar :códigos: de instancia (predeterminado), dejarlos como texto o reemplazar banderas por 🏴\u200D☠️, comunes por 💀 y de instancia por 👽.',
    'openInBrowser': 'Abrir en el navegador',
    'replies': 'Respuestas',
    'media': 'Multimedia',
    'followers': 'Seguidores',
    'noPostsToShow': 'No hay publicaciones para mostrar.',
    'userNotes': 'Notas',
    'addNote': 'Añadir nota',
    'editNote': 'Editar nota',
    'noteForUser': 'Nota para {handle}',
    'noteHint': 'Nota personal sobre este usuario…',
    'save': 'Guardar',
    'clear': 'Borrar',
    'server': 'Servidor',
    'noteSaved': 'Nota guardada',
    'visibilityPublic': 'Público',
    'visibilityPublicDesc': 'Visible para todos y en líneas públicas',
    'visibilityUnlisted': 'Sin listar',
    'visibilityUnlistedDesc': 'Público, oculto en exploración',
    'visibilityFollowers': 'Seguidores',
    'visibilityFollowersDesc': 'Solo visible para tus seguidores',
    'visibilityDirect': 'Directo',
    'visibilityDirectDesc': 'Solo personas mencionadas',
    'addAccount': 'Añadir cuenta',
    'removeAccount': 'Eliminar cuenta',
    'showInMainFeed': 'Mostrar en la cronología principal',
    'showInMainFeedAlwaysOn': 'Mostrar en la cronología principal (siempre)',
    'noAccountsConnected': 'Aún no hay cuentas conectadas. Conecta Mastodon.social, Mastodon.ml, Infosec.exchange o Amic.',
    'sanitizeLinks': 'Limpiar enlaces',
    'sanitizeLinksSubtitle': 'Eliminar parámetros de rastreo (utm_*, fbclid, gclid, yclid, si, igsh, ref, …) al abrir, compartir o publicar enlaces.',
    'stripExif': 'Eliminar EXIF de las fotos subidas',
    'stripExifSubtitle': 'Eliminar sin pérdida los metadatos EXIF, GPS, XMP e IPTC de imágenes JPEG, PNG y WebP antes de subirlas.',
    'interfaceLanguage': 'Idioma de la interfaz',
    'systemDefault': 'Sistema',
    'theme': 'Tema',
    'themeDark': 'Oscuro',
    'themeLight': 'Claro',
    'themeSystem': 'Sistema',
    'mainColor': 'Color principal',
    'threadLines': 'Líneas de hilo',
    'threadLinesMonochrome': 'B/N',
    'threadLinesColored': 'Color',
    'threadLinesNone': 'Ninguna',
    'translation': 'Traducción',
    'translationLocalFirst': 'Local primero',
    'translationLocalOnly': 'Solo local',
    'translationInstance': 'Instancia',
    'defaultTargetLanguage': 'Idioma de destino predeterminado',
    'localEndpointLabel': 'Punto final local (LibreTranslate / Ollama)',
    'checkForUpdates': 'Buscar actualizaciones',
    'checkForUpdatesSubtitle':
        'Mammoth v{version} · comprueba GitHub Releases a diario',
    'quitMammoth': 'Salir de Mammoth',
    'quitMammothSubtitle': 'Cerrar la aplicación por completo en lugar de ocultarla en la bandeja del sistema',
    'editPost': 'Editar publicación',
    'quotePost': 'Citar publicación',
    'editedLabel': 'editado',
    'upToDateMessage': 'Mammoth v{version} está actualizado.',
    'updateAvailable': 'Actualización disponible: {tag}',
    'currentVersionArrow': 'Versión actual: v{current} → {tag}',
    'downloadingUpdate': 'Descargando actualización…',
    'downloadingPercent': 'Descargando… {pct}%',
    'skip': 'Omitir',
    'later': 'Más tarde',
    'updateNow': 'Actualizar ahora',
    'download': 'Descargar',
  },
  'ca': {
    'tabTimeline': 'Inici',
    'tabNotifications': 'Notificacions',
    'tabTools': 'Eines',
    'tabAmic': 'Amic',
    'openThreadByUrl': 'Obrir fil per URL',
    'openActivityPubThread': 'Obrir fil d’ActivityPub',
    'settings': 'Configuració',
    'newPost': 'Nova publicació',
    'newAmicNote': 'Nova nota d’Amic',
    'view': 'Veure',
    'cancel': 'Cancel·la',
    'open': 'Obre',
    'close': 'Tanca',
    'copy': 'Copia',
    'retry': 'Torna-ho a provar',
    'go': 'Vés',
    'browse': 'només lectura',
    'browseOnly': 'només lectura',
    'newNotificationsCount': '{count} notificacions noves',
    'couldNotResolveUrl': 'No s’ha pogut resoldre l’URL de la publicació.',
    'timelineHome': 'Inici',
    'timelineLocal': 'Local',
    'timelineFederated': 'Federada',
    'noPostsYet': 'Encara no hi ha publicacions. Llisca per actualitzar.',
    'loadOlderPosts': 'Carrega publicacions anteriors',
    'oneNewPost': '1 publicació nova',
    'manyNewPosts': '{count} publicacions noves',
    'followActivityPubActor': 'Seguir compte d’ActivityPub',
    'follow': 'Segueix',
    'following': 'Seguint',
    'requested': 'Sol·licitat',
    'followsYou': 'Et segueix',
    'expandedThread': 'Fil desplegat',
    'collapse': 'Replega',
    'inReplyTo': 'En resposta a',
    'boostedBy': '{name} ha impulsat',
    'showOneEarlierMessage': 'Mostra 1 missatge anterior al fil',
    'showManyEarlierMessages': 'Mostra {count} missatges anteriors al fil',
    'showOneHiddenMessage': 'Mostra 1 missatge amagat',
    'showManyHiddenMessages': 'Mostra {count} missatges amagats',
    'showOneMoreReply': 'Mostra 1 resposta més',
    'showManyMoreReplies': 'Mostra {count} respostes més',
    'oneHiddenReplyBanner': '1 resposta amagada — toca per desplegar',
    'manyHiddenRepliesBanner':
        '{count} respostes amagades — toca per desplegar',
    'postBy': 'Publicació de {author}',
    'replyToAuthor': 'Respon a {author}',
    'collapseAllBranches': 'Replega totes les branques',
    'expandAllBranches': 'Desplega totes les branques',
    'collapseReplies': 'Replega les respostes',
    'expandReplies': 'Desplega les respostes',
    'collapseBranch': 'Replega la branca',
    'expandBranch': 'Desplega la branca',
    'copyCleanLink': 'Copia l’enllaç net',
    'imageLoading': '⌛ Carregant…',
    'imageUnavailable': 'Imatge no disponible',
    'playVideo': 'Reprodueix el vídeo',
    'playAudio': 'Reprodueix l’àudio',
    'openInExternalPlayer': 'Obre en un reproductor extern',
    'videoUnavailable': 'La reproducció integrada de vídeo no està disponible en aquest dispositiu.',
    'audioUnavailable': 'La reproducció integrada d’àudio no està disponible en aquest dispositiu.',
    'play': 'Reprodueix',
    'pause': 'Pausa',
    'replay': 'Torna a reproduir',
    'mute': 'Silencia',
    'unmute': 'Activa el so',
    'showSpoiler': 'Mostra',
    'hideSpoiler': 'Amaga',
    'readMore': 'llegir més',
    'imageDescriptionAlt': 'Descripció de la imatge (ALT)',
    'showAltText': 'Mostra el text ALT',
    'altTextCopied': 'Text ALT copiat al porta-retalls',
    'showAlt': 'Mostra ALT',
    'hideAlt': 'Amaga ALT',
    'addAltText': 'Afegeix ALT',
    'editAltText': 'Edita ALT',
    'altTextHint':
        'Descriu aquesta imatge per a persones amb lectors de pantalla…',
    'previousImage': 'Imatge anterior',
    'nextImage': 'Imatge següent',
    'translateTooltip': 'Tradueix (mantén premut per triar idioma)',
    'translateToTitle': 'Tradueix a…',
    'translatingTo': 'Traduint a {lang}…',
    'translatedTo': 'Traduït a {lang}',
    'original': 'Original',
    'localLabel': 'Local',
    'all': 'Totes',
    'unread': 'No llegides',
    'markAllRead': 'Marca-ho tot com a llegit',
    'noUnreadNotifications': 'No hi ha notificacions pendents.',
    'noNotificationsYet': 'Encara no hi ha notificacions.',
    'signInForNotifications':
        'Inicia sessió en un compte de Mastodon per veure les notificacions.',
    'notificationsOnlySignedIn': 'Les notificacions estan disponibles per a comptes de Mastodon connectats.',
    'bookmarks': 'Marcadors',
    'search': 'Cerca',
    'serverTools': 'Servidor',
    'toolDirectMessages': 'Missatges directes (E2EE)',
    'toolDirectMessagesSubtitle': 'Safata de MD xifrats i gestió de claus E2EE',
    'toolFilters': 'Filtres',
    'toolFiltersSubtitle': 'Paraules clau i ocultació al servidor',
    'toolLists': 'Llistes',
    'toolListsSubtitle': 'Llistes personalitzades, membres i cronologies',
    'toolFollowedTags': 'Etiquetes seguides',
    'toolFollowedTagsSubtitle':
        'Gestiona #etiquetes seguides i consulta les seves línies',
    'toolModeration': 'Moderació',
    'toolModerationSubtitle':
        'Comptes silenciats, bloquejats i dominis bloquejats',
    'toolFavourites': 'Favorits',
    'toolFavouritesSubtitle':
        'Publicacions favorites dels servidors connectats',
    'toolFollowRequests': 'Sol·licituds de seguiment',
    'toolFollowRequestsSubtitle': 'Accepta o rebutja sol·licituds pendents',
    'toolScheduledPosts': 'Publicacions programades',
    'toolScheduledPostsSubtitle':
        'Consulta, reprograma o cancel·la publicacions',
    'toolAnnouncements': 'Anuncis',
    'toolAnnouncementsSubtitle': 'Llegeix i descarta anuncis del servidor',
    'toolTrending': 'Tendències',
    'toolTrendingSubtitle': 'Etiquetes, publicacions i enllaços populars',
    'addFilter': 'Afegeix un filtre',
    'editFilter': 'Edita el filtre',
    'noFiltersYet': 'Encara no hi ha filtres al servidor.',
    'createList': 'Crea una llista',
    'noListsYet': 'Encara no hi ha llistes.',
    'delete': 'Elimina',
    'signInMastodonTool':
        'Inicia sessió en un compte de Mastodon per utilitzar aquesta eina.',
    'signInForBookmarks':
        'Inicia sessió en un compte de Mastodon per veure els marcadors.',
    'noBookmarksYet': 'Encara no hi ha marcadors.',
    'noFavouritesYet': 'Encara no hi ha favorits.',
    'noAnnouncementsYet': 'No hi ha anuncis actius del servidor.',
    'noScheduledPostsYet': 'No hi ha publicacions programades.',
    'noConversationsYet': 'Encara no hi ha converses directes.',
    'noTrendingTagsYet': 'No hi ha etiquetes en tendència.',
    'noTrendingPostsYet': 'No hi ha publicacions en tendència.',
    'noTrendingLinksYet': 'No hi ha enllaços en tendència.',
    'noMutedAccountsYet': 'No hi ha comptes silenciats.',
    'noBlockedAccountsYet': 'No hi ha comptes bloquejats.',
    'noBlockedDomainsYet': 'No hi ha dominis bloquejats.',
    'noFollowRequestsYet': 'No hi ha sol·licituds de seguiment pendents.',
    'loadingAmicProfile': 'Carregant el teu perfil d’Amic…',
    'couldNotLoadAmicProfile': 'No s’ha pogut carregar el teu perfil d’Amic.',
    'removeBookmark': 'Elimina el marcador',
    'searchHint': 'Cerca publicacions, @usuaris, #etiquetes o URL',
    'posts': 'Publicacions',
    'users': 'Usuaris',
    'tags': 'Etiquetes',
    'hashtags': 'Etiquetes',
    'accounts': 'Comptes',
    'searchEmptyPrompt': 'Cerca a la teva instància del Fedivers publicacions, persones, etiquetes o enganxa un URL d’ActivityPub.',
    'noResultsFound': 'No s’han trobat resultats.',
    'searchScopeAll': 'Tot',
    'searchResetFilters': 'Restableix els filtres',
    'searchAuthorAny': 'Qualsevol',
    'searchAuthorMe': 'Només jo',
    'searchAuthorSpecific': 'Persona específica',
    'searchAuthorInputHint': 'Nom o @usuari (2+ lletres)',
    'searchFilterPoll': 'Enquesta',
    'searchFilterEmbed': 'Enllaç / incrustat',
    'searchFilterSensitive': 'Avís de contingut',
    'searchFilterLibrary': 'La meva biblioteca',
    'searchFilterExact': 'Frase exacta',
    'searchDateAny': 'Qualsevol data',
    'searchDateToday': 'Avui',
    'searchDatePastWeek': 'Últims 7 dies',
    'searchDatePastMonth': 'Últims 30 dies',
    'searchDateCustom': 'Tria dates',
    'searchDateAfter': 'Després de',
    'searchDateBefore': 'Abans de',
    'searchDateExact': 'Dia exacte',
    'searchLanguageAny': 'Qualsevol idioma',
    'searchPostsBy': 'Cerca publicacions de {handle}',
    'searchTip': 'La cerca per paraules troba publicacions autoritzades; les #etiquetes troben qualsevol publicació pública que conegui el teu servidor.',
    'undo': 'Desfés',
    'copyText': 'Copia el text',
    'copyLink': 'Copia l’enllaç',
    'copiedToClipboard': 'Copiat al porta-retalls',
    'viewThread': 'Mostra el fil',
    'chooseAccount': 'Tria un compte',
    'quickCompose': 'Redacció ràpida',
    'attachMedia': 'Adjunta mèdia',
    'createPoll': 'Crea una enquesta',
    'directMessage': 'Missatge directe',
    'markRead': 'Marca com a llegit',
    'accept': 'Accepta',
    'reject': 'Rebutja',
    'removed': 'Eliminat',
    'unfollow': 'Deixa de seguir',
    'unblock': 'Desbloqueja',
    'switchedToAccount': 'Canviat a {account}',
    'reply': 'Respon',
    'bookmark': 'Marcador',
    'boost': 'Impulsa',
    'favourite': 'Favorit',
    'share': 'Comparteix',
    'toolHelp': 'Ajuda interactiva',
    'toolHelpSubtitle': 'Guia senzilla amb ajustos en directe (♻) i demos (❓)',
    'helpIntro': 'Toca ♻ a qualsevol targeta per canviar l’ajust al moment. Toca ❓ per obrir la pantalla amb una demostració ràpida.',
    'helpToggleTooltip': 'Canvia aquest ajust',
    'helpDemoTooltip': 'Obre pantalla i demo',
    'helpStateOn': 'SÍ',
    'helpStateOff': 'NO',
    'helpGesturesTitle': 'Gestos mòbils i dreceres',
    'helpGesturesDesc': 'Llisca publicacions a la dreta per respondre o a l’esquerra per marcador, doble toc per favorit, pulsació llarga per accions o plegar branques i llisca avall a les fotos per tancar.',
    'helpGesturesSandboxHint': 'Prova de lliscar (dreta/esquerra), fer doble toc o mantenir premuda aquesta publicació de mostra!',
    'helpRepliesTitle': 'Fils i respostes al feed',
    'helpRepliesDesc': 'Les converses s’agrupen en arbres plegables. Mostra o amaga les respostes al feed principal quan vulguis.',
    'helpThreadLinesTitle': 'Línies de fil',
    'helpThreadLinesDesc': 'Alterna les línies verticals de resposta entre monocrom, colors per nivell o sense línies.',
    'helpLongPostsTitle': 'Publicacions llargues («▸ llegir més»)',
    'helpLongPostsDesc': 'Les publicacions de més de N símbols es contrauen als primers M paràgrafs amb «▸ llegir més» al lloc. Toca ♻ per alternar preajusts o configura N i M a Configuració.',
    'helpLongPostsDemoHint':
        'Toca «▸ llegir més» a sota per expandir la publicació llarga al lloc.',
    'helpSearchTitle': 'Cerca visual amb icones',
    'helpSearchDesc': 'Filtra publicacions, persones i etiquetes per autor, mèdia, enquestes, enllaços, dates i idioma amb botons d’icones compactes.',
    'helpSanitizeTitle': 'Neteja d’enllaços',
    'helpSanitizeDesc': 'Elimina automàticament paràmetres de seguiment (utm_*, fbclid, gclid, si, ref…) en obrir, compartir o publicar enllaços.',
    'helpExifTitle': 'Eliminació d’EXIF a les fotos',
    'helpExifDesc': 'Elimina sense pèrdua de qualitat coordenades GPS, model de càmera i metadades EXIF/XMP abans de pujar fotos.',
    'helpTranslateTitle': 'Traducció integrada',
    'helpTranslateDesc': 'Tradueix publicacions al feed amb LibreTranslate/Ollama local o la teva instància. Mantén premut 🌐 per triar idioma.',
    'helpThemeTitle': 'Tema i aparença',
    'helpThemeDesc': 'Canvia entre tema fosc, clar i del sistema, i personalitza el color d’accent i l’idioma de la interfície.',
    'helpComposeTitle': 'Redacció multicompte i visibilitat',
    'helpComposeDesc': 'Canvia de compte en escriure, fes servir autocompletat de @mencions després de 2 lletres, mira el límit real de caràcters i defineix la visibilitat per defecte.',
    'helpDmTitle': 'Missatges directes E2EE i eines',
    'helpDmDesc': 'Envia missatges directes xifrats d’extrem a extrem (FEP-e2ee-dm) i gestiona llistes, filtres, etiquetes i moderació amb gestos.',
    'helpDemoThreadTip': 'Demo: toca les línies esquerres o mantén premuda una resposta per plegar la branca; doble toc per favorit.',
    'helpDemoSearchTip': 'Demo: toca les icones d’abast i filtres per veure com es construeix la consulta en directe.',
    'helpDemoComposeTip': 'Demo: toca el selector de compte per canviar-lo o escriu @ seguit de 2+ lletres.',
    'helpDemoSettingsTip': 'Demo: ajusta aquí privacitat, aparença, traducció i interval de notificacions.',
    'helpDemoDmTip': 'Demo: llisca a l’esquerra una conversa per eliminar-la o toca el cadenat per a claus E2EE.',
    'helpBefore': 'Abans',
    'helpAfter': 'Després',
    'helpOpenSettings': 'Obre la configuració',
    'mediaCache': 'Memòria cau de mèdia',
    'mediaCacheSubtitle': 'Desa imatges, avatars i miniatures de vídeo/GIFV al disc (E2EE mai no es desa)',
    'mediaCacheTtl': 'Retenció',
    'mediaCacheMaxSize': 'Mida màxima',
    'mediaCacheUsed': 'Ocupat: {size}',
    'mediaCacheCleared': 'Memòria cau buidada',
    'mediaCacheOff': 'No',
    'longPosts': 'Publicacions llargues',
    'longPostsSubtitle': 'Contreure publicacions llargues als primers paràgrafs amb «▸ llegir més» (0 = desactivat)',
    'longPostCharLimit': 'Contreure a partir de (símbols, 0 = desactivat)',
    'longPostPreviewParagraphs': 'Paràgrafs de previsualització',
    'longPostOff': 'No (0)',
    'handleEmojis': 'Emojis als noms',
    'handleEmojisSubtitle':
        'Com mostrar emojis Unicode i :codis: d’instància als noms d’autor',
    'handleEmojiCommonOnly': 'Només comuns',
    'handleEmojiAll': 'Tots (descarregar)',
    'handleEmojiSpartan': '🏴\u200D☠️ 💀 👽',
    'handleEmojiPreview': 'Previsualització',
    'helpHandleEmojisTitle': 'Emojis als noms',
    'helpHandleEmojisDesc': 'Controla els emojis als noms: descarregar :codis: d’instància (per defecte), deixar-los com a text o substituir banderes per 🏴\u200D☠️, comuns per 💀 i d’instància per 👽.',
    'openInBrowser': 'Obre al navegador',
    'replies': 'Respostes',
    'media': 'Mèdia',
    'followers': 'Seguidors',
    'noPostsToShow': 'No hi ha publicacions per mostrar.',
    'userNotes': 'Notes',
    'addNote': 'Afegeix una nota',
    'editNote': 'Edita la nota',
    'noteForUser': 'Nota per a {handle}',
    'noteHint': 'Nota personal sobre aquest usuari…',
    'save': 'Desa',
    'clear': 'Esborra',
    'server': 'Servidor',
    'noteSaved': 'Nota desada',
    'visibilityPublic': 'Públic',
    'visibilityPublicDesc': 'Visible per a tothom i a les línies públiques',
    'visibilityUnlisted': 'No llistat',
    'visibilityUnlistedDesc': 'Públic, amagat de les línies d’exploració',
    'visibilityFollowers': 'Seguidors',
    'visibilityFollowersDesc': 'Només visible per als teus seguidors',
    'visibilityDirect': 'Directe',
    'visibilityDirectDesc': 'Només persones mencionades',
    'addAccount': 'Afegeix un compte',
    'removeAccount': 'Elimina el compte',
    'showInMainFeed': 'Mostra a la línia principal',
    'showInMainFeedAlwaysOn': 'Mostra a la línia principal (sempre)',
    'noAccountsConnected': 'Encara no hi ha comptes connectats. Connecta Mastodon.social, Mastodon.ml, Infosec.exchange o Amic.',
    'sanitizeLinks': 'Neteja els enllaços',
    'sanitizeLinksSubtitle': 'Elimina paràmetres de seguiment (utm_*, fbclid, gclid, yclid, si, igsh, ref, …) en obrir, compartir o publicar enllaços.',
    'stripExif': 'Elimina EXIF de les fotos pujades',
    'stripExifSubtitle': 'Elimina sense pèrdua les metadades EXIF, GPS, XMP i IPTC d’imatges JPEG, PNG i WebP abans de pujar-les.',
    'interfaceLanguage': 'Idioma de la interfície',
    'systemDefault': 'Sistema',
    'theme': 'Tema',
    'themeDark': 'Fosc',
    'themeLight': 'Clar',
    'themeSystem': 'Sistema',
    'mainColor': 'Color principal',
    'threadLines': 'Línies de fil',
    'threadLinesMonochrome': 'B/N',
    'threadLinesColored': 'Color',
    'threadLinesNone': 'Cap',
    'translation': 'Traducció',
    'translationLocalFirst': 'Local primer',
    'translationLocalOnly': 'Només local',
    'translationInstance': 'Instància',
    'defaultTargetLanguage': 'Idioma de destinació per defecte',
    'localEndpointLabel': 'Punt final local (LibreTranslate / Ollama)',
    'checkForUpdates': 'Cerca actualitzacions',
    'checkForUpdatesSubtitle':
        'Mammoth v{version} · comprova GitHub Releases diàriament',
    'quitMammoth': 'Surt de Mammoth',
    'quitMammothSubtitle': 'Tanca l’aplicació completament en lloc d’amagar-la a la safata del sistema',
    'editPost': 'Edita la publicació',
    'quotePost': 'Cita la publicació',
    'editedLabel': 'editat',
    'upToDateMessage': 'Mammoth v{version} està actualitzat.',
    'updateAvailable': 'Actualització disponible: {tag}',
    'currentVersionArrow': 'Versió actual: v{current} → {tag}',
    'downloadingUpdate': 'Descarregant actualització…',
    'downloadingPercent': 'Descarregant… {pct}%',
    'skip': 'Omet',
    'later': 'Més tard',
    'updateNow': 'Actualitza ara',
    'download': 'Descarrega',
  },
};
