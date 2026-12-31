import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/e2ee_service.dart';
import '../core/html_text_parser.dart';
import '../models/status.dart';

/// A peer's Trust-On-First-Use (TOFU) pinned E2EE public key.
class PinnedPeerKey {
  const PinnedPeerKey({
    required this.handle,
    required this.encodedKey,
    this.verified = false,
    required this.pinnedAt,
  });

  /// Canonical lowercase `user@host` handle without leading `@`.
  final String handle;
  final String encodedKey;
  final bool verified;
  final DateTime pinnedAt;

  PinnedPeerKey copyWith({
    String? encodedKey,
    bool? verified,
    DateTime? pinnedAt,
  }) {
    return PinnedPeerKey(
      handle: handle,
      encodedKey: encodedKey ?? this.encodedKey,
      verified: verified ?? this.verified,
      pinnedAt: pinnedAt ?? this.pinnedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'handle': handle,
    'encodedKey': encodedKey,
    'verified': verified,
    'pinnedAt': pinnedAt.toUtc().toIso8601String(),
  };

  factory PinnedPeerKey.fromJson(Map<String, dynamic> json) {
    return PinnedPeerKey(
      handle: json['handle'] as String? ?? '',
      encodedKey: json['encodedKey'] as String? ?? '',
      verified: json['verified'] as bool? ?? false,
      pinnedAt:
          DateTime.tryParse(json['pinnedAt'] as String? ?? '') ??
          DateTime.now().toUtc(),
    );
  }
}

/// Manages local E2EE identity keypairs per account and TOFU-pinned peer keys.
class E2eeKeyStore extends ChangeNotifier {
  static const _identitiesKey = 'mammoth_e2ee_identities_v1';
  static const _peersKey = 'mammoth_e2ee_peers_v1';

  final Map<String, E2eeIdentity> _identities = {};
  final Map<String, PinnedPeerKey> _pinnedPeers = {};
  bool _loaded = false;
  bool _loadFailed = false;

  bool get isLoaded => _loaded;

  /// True when persisted E2EE state existed but could not be parsed. The
  /// identities are then gone, so the UI must warn the user instead of
  /// silently presenting a fresh key as if it were their existing one.
  bool get loadFailed => _loadFailed;

  List<E2eeIdentity> get allIdentities => List.unmodifiable(_identities.values);

  static String normalizeHandle(String raw) =>
      raw.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase();

  Future<void> init() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();

    final rawIds = prefs.getString(_identitiesKey);
    if (rawIds != null && rawIds.isNotEmpty) {
      try {
        final map = jsonDecode(rawIds) as Map<String, dynamic>;
        for (final entry in map.entries) {
          if (entry.value is Map<String, dynamic>) {
            _identities[entry.key] = E2eeIdentity.fromJson(
              entry.value as Map<String, dynamic>,
            );
          }
        }
      } catch (_) {
        // Corrupt persisted identities: the user's key is unrecoverable, so
        // record the failure for the UI rather than pretending it never
        // happened.
        _loadFailed = true;
      }
    }

    final rawPeers = prefs.getString(_peersKey);
    if (rawPeers != null && rawPeers.isNotEmpty) {
      try {
        final map = jsonDecode(rawPeers) as Map<String, dynamic>;
        for (final entry in map.entries) {
          if (entry.value is Map<String, dynamic>) {
            _pinnedPeers[entry.key] = PinnedPeerKey.fromJson(
              entry.value as Map<String, dynamic>,
            );
          }
        }
      } catch (_) {
        // Corrupt pinned peers: TOFU pins are re-established on next contact,
        // but the user should still know the store was damaged.
        _loadFailed = true;
      }
    }

    _loaded = true;
    notifyListeners();
  }

  E2eeIdentity? identityFor(String accountId) => _identities[accountId];

  Future<E2eeIdentity> getOrCreateIdentity(String accountId) async {
    await init();
    final existing = _identities[accountId];
    if (existing != null) return existing;
    final created = await E2eeService.generateIdentity();
    await saveIdentity(accountId, created);
    return created;
  }

  Future<void> saveIdentity(String accountId, E2eeIdentity identity) async {
    await init();
    _identities[accountId] = identity;
    notifyListeners();
    await _persistIdentities();
  }

  PinnedPeerKey? pinnedPeerFor(String handle) =>
      _pinnedPeers[normalizeHandle(handle)];

  Future<E2eePublicKey?> parsedPinnedPeerKey(String handle) async {
    final pinned = pinnedPeerFor(handle);
    if (pinned == null) return null;
    return E2eePublicKey.tryParse(pinned.encodedKey);
  }

  /// Observes a discovered [key] for [handle] using Trust-On-First-Use (TOFU).
  ///
  /// - If no key was previously pinned for [handle], pins it automatically.
  /// - If a *different* key was previously pinned, leaves the old pin intact
  ///   and returns `keyChanged: true` so the UI can warn the user.
  Future<({PinnedPeerKey pinned, bool keyChanged})> observePeerKey(
    String handle,
    E2eePublicKey key,
  ) async {
    await init();
    final norm = normalizeHandle(handle);
    final encoded = key.encode();
    final existing = _pinnedPeers[norm];
    if (existing == null) {
      final created = PinnedPeerKey(
        handle: norm,
        encodedKey: encoded,
        verified: false,
        pinnedAt: DateTime.now().toUtc(),
      );
      _pinnedPeers[norm] = created;
      notifyListeners();
      await _persistPeers();
      return (pinned: created, keyChanged: false);
    }
    if (existing.encodedKey != encoded) {
      return (pinned: existing, keyChanged: true);
    }
    return (pinned: existing, keyChanged: false);
  }

  /// Explicitly accepts a rotated/changed peer key (resets `verified` to false).
  Future<PinnedPeerKey> acceptChangedPeerKey(
    String handle,
    E2eePublicKey key,
  ) async {
    await init();
    final norm = normalizeHandle(handle);
    final updated = PinnedPeerKey(
      handle: norm,
      encodedKey: key.encode(),
      verified: false,
      pinnedAt: DateTime.now().toUtc(),
    );
    _pinnedPeers[norm] = updated;
    notifyListeners();
    await _persistPeers();
    return updated;
  }

  Future<void> markPeerVerified(String handle, bool verified) async {
    await init();
    final norm = normalizeHandle(handle);
    final existing = _pinnedPeers[norm];
    if (existing == null) return;
    _pinnedPeers[norm] = existing.copyWith(verified: verified);
    notifyListeners();
    await _persistPeers();
  }

  /// Attempts to decrypt [rawText] using any local identity (preferring
  /// [preferredAccountId] if provided).
  Future<E2eeDecryptedMessage?> tryDecrypt(
    String rawText, {
    String? preferredAccountId,
    String? senderHandle,
  }) async {
    if (!E2eeService.containsEnvelope(rawText)) return null;
    await init();

    E2eePublicKey? senderKey;
    if (senderHandle != null && senderHandle.trim().isNotEmpty) {
      senderKey = await parsedPinnedPeerKey(senderHandle);
    }

    final ordered = <E2eeIdentity>[
      if (preferredAccountId != null && _identities[preferredAccountId] != null)
        _identities[preferredAccountId]!,
      for (final entry in _identities.entries)
        if (entry.key != preferredAccountId) entry.value,
    ];

    for (final identity in ordered) {
      try {
        return await E2eeService.decryptMessage(
          rawText: rawText,
          myIdentity: identity,
          expectedSenderKey: senderKey,
        );
      } catch (_) {
        // Try next local identity.
      }
    }
    return null;
  }

  /// Extracts a published `mkey1:...` public key from a Mastodon [AccountProfile]
  /// (checking metadata fields first, then bio HTML).
  static Future<E2eePublicKey?> extractPublicKeyFromProfile(
    AccountProfile profile,
  ) async {
    for (final field in profile.fields) {
      final name = field.name.trim().toLowerCase();
      if (name == 'mammoth key' || name == 'e2ee key') {
        final key = await E2eePublicKey.tryParse(
          htmlToPlainText(field.valueHtml),
        );
        if (key != null) return key;
      }
    }
    for (final field in profile.fields) {
      final key = await E2eePublicKey.tryParse(
        htmlToPlainText(field.valueHtml),
      );
      if (key != null) return key;
    }
    return E2eePublicKey.tryParse(htmlToPlainText(profile.noteHtml));
  }

  Future<void> _persistIdentities() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _identitiesKey,
      jsonEncode({
        for (final entry in _identities.entries)
          entry.key: entry.value.toJson(),
      }),
    );
  }

  Future<void> _persistPeers() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _peersKey,
      jsonEncode({
        for (final entry in _pinnedPeers.entries)
          entry.key: entry.value.toJson(),
      }),
    );
  }
}
