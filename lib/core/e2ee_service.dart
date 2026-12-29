import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Pure-Dart Tier 1 E2EE engine implementing FEP-e2ee-dm:
/// - Key exchange: X25519 + HKDF-SHA256
/// - Authenticated encryption: XChaCha20-Poly1305 (24-byte nonce)
/// - Signatures: Ed25519
/// - Multi-recipient CEK wrapping (always includes sender for self-decryption)
/// - Optional inline media payloads decoded back to native bytes on receive.

const String kE2eePublicKeyPrefix = 'mkey1:';
const String kE2eeEnvelopePrefix = 'MAMMOTH-E2EE-v1:';
const String kE2eeBackupPrefix = 'MAMMOTH-KEY-BACKUP-v1:';
const String kE2eeProfileFieldName = 'Mammoth Key';

String _b64uEncode(List<int> bytes) =>
    base64UrlEncode(bytes).replaceAll('=', '');

Uint8List _b64uDecode(String input) {
  final normalized = base64Url.normalize(input.trim());
  return Uint8List.fromList(base64Url.decode(normalized));
}

/// Public portion of an account's E2EE identity (`X25519` + `Ed25519`).
class E2eePublicKey {
  E2eePublicKey({
    required Uint8List encPublicBytes,
    required Uint8List sigPublicBytes,
    required this.keyId,
  }) : encPublicBytes = Uint8List.fromList(encPublicBytes),
       sigPublicBytes = Uint8List.fromList(sigPublicBytes);

  final Uint8List encPublicBytes;
  final Uint8List sigPublicBytes;
  final String keyId;

  Uint8List get combinedBytes {
    final out = Uint8List(64);
    out.setRange(0, 32, encPublicBytes);
    out.setRange(32, 64, sigPublicBytes);
    return out;
  }

  /// Encodes as compact 92-character `mkey1:...` token suitable for Mastodon
  /// profile metadata fields.
  String encode() => '$kE2eePublicKeyPrefix${_b64uEncode(combinedBytes)}';

  /// Extracts and parses the first valid `mkey1:...` token from [text], or
  /// returns `null` if none is found.
  static Future<E2eePublicKey?> tryParse(String text) async {
    final match = RegExp(r'mkey1:[A-Za-z0-9_-]{80,96}').firstMatch(text);
    if (match == null) return null;
    final token = match.group(0)!;
    final body = token.substring(kE2eePublicKeyPrefix.length);
    try {
      final raw = _b64uDecode(body);
      if (raw.length != 64) return null;
      final enc = Uint8List.sublistView(raw, 0, 32);
      final sig = Uint8List.sublistView(raw, 32, 64);
      final kid = await E2eeService.computeKeyId(raw);
      return E2eePublicKey(
        encPublicBytes: enc,
        sigPublicBytes: sig,
        keyId: kid,
      );
    } catch (_) {
      return null;
    }
  }

  /// Deterministic symmetric Safety Number shared between this key and [other].
  Future<String> safetyNumberWith(E2eePublicKey other) async {
    final a = combinedBytes;
    final b = other.combinedBytes;
    var aFirst = true;
    for (var i = 0; i < 64; i++) {
      if (a[i] != b[i]) {
        aFirst = a[i] < b[i];
        break;
      }
    }
    final input = Uint8List(128);
    if (aFirst) {
      input.setRange(0, 64, a);
      input.setRange(64, 128, b);
    } else {
      input.setRange(0, 64, b);
      input.setRange(64, 128, a);
    }
    final hash = await Sha256().hash(input);
    final hex = hash.bytes
        .take(12)
        .map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join();
    final groups = <String>[];
    for (var i = 0; i < hex.length; i += 4) {
      groups.add(hex.substring(i, i + 4));
    }
    return groups.join('-');
  }
}

/// Full local E2EE identity keypair for a connected account.
class E2eeIdentity {
  E2eeIdentity({
    required Uint8List encPrivateBytes,
    required Uint8List sigPrivateBytes,
    required this.publicKey,
  }) : encPrivateBytes = Uint8List.fromList(encPrivateBytes),
       sigPrivateBytes = Uint8List.fromList(sigPrivateBytes);

  final Uint8List encPrivateBytes;
  final Uint8List sigPrivateBytes;
  final E2eePublicKey publicKey;

  Map<String, dynamic> toJson() => {
    'encPriv': _b64uEncode(encPrivateBytes),
    'sigPriv': _b64uEncode(sigPrivateBytes),
    'encPub': _b64uEncode(publicKey.encPublicBytes),
    'sigPub': _b64uEncode(publicKey.sigPublicBytes),
    'kid': publicKey.keyId,
  };

  factory E2eeIdentity.fromJson(Map<String, dynamic> json) {
    final encPub = _b64uDecode(json['encPub'] as String);
    final sigPub = _b64uDecode(json['sigPub'] as String);
    return E2eeIdentity(
      encPrivateBytes: _b64uDecode(json['encPriv'] as String),
      sigPrivateBytes: _b64uDecode(json['sigPriv'] as String),
      publicKey: E2eePublicKey(
        encPublicBytes: encPub,
        sigPublicBytes: sigPub,
        keyId: json['kid'] as String,
      ),
    );
  }
}

/// An inline media attachment embedded inside an encrypted DM payload.
class E2eeInlineMedia {
  const E2eeInlineMedia({
    required this.mimeType,
    required this.bytes,
    this.alt = '',
  });

  final String mimeType;
  final Uint8List bytes;
  final String alt;
}

/// Result of decrypting a `MAMMOTH-E2EE-v1:...` message envelope.
class E2eeDecryptedMessage {
  const E2eeDecryptedMessage({
    required this.plaintext,
    required this.senderKeyId,
    required this.signatureVerified,
    this.inlineMedia = const [],
  });

  final String plaintext;
  final String senderKeyId;

  /// `true` if verified against the sender's known public key, `false` if the
  /// signature failed verification, or `null` if the sender's public key is not
  /// yet pinned locally.
  final bool? signatureVerified;
  final List<E2eeInlineMedia> inlineMedia;
}

class E2eeException implements Exception {
  E2eeException(this.message);
  final String message;

  @override
  String toString() => 'E2eeException: $message';
}

/// Pure-Dart cryptographic service implementing FEP-e2ee-dm Tier 1.
class E2eeService {
  static final _x25519 = X25519();
  static final _ed25519 = Ed25519();
  static final _aead = Xchacha20.poly1305Aead();
  static final _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  static final _aadBytes = utf8.encode('MAMMOTH-E2EE-v1');
  static final _wrapInfo = utf8.encode('mammoth-e2ee-v1-wrap');
  static const String _structuredMarker = '\u0000M1:';

  static Future<String> computeKeyId(List<int> combinedPub64) async {
    final digest = await Sha256().hash(combinedPub64);
    return _b64uEncode(digest.bytes.sublist(0, 8));
  }

  /// Generates a fresh X25519 + Ed25519 identity keypair.
  static Future<E2eeIdentity> generateIdentity() async {
    final encKeyPair = await _x25519.newKeyPair();
    final sigKeyPair = await _ed25519.newKeyPair();
    final encPriv = Uint8List.fromList(await encKeyPair.extractPrivateKeyBytes());
    final sigPriv = Uint8List.fromList(await sigKeyPair.extractPrivateKeyBytes());
    final encPub = Uint8List.fromList((await encKeyPair.extractPublicKey()).bytes);
    final sigPub = Uint8List.fromList((await sigKeyPair.extractPublicKey()).bytes);
    final combined = Uint8List(64)
      ..setRange(0, 32, encPub)
      ..setRange(32, 64, sigPub);
    final kid = await computeKeyId(combined);
    return E2eeIdentity(
      encPrivateBytes: encPriv,
      sigPrivateBytes: sigPriv,
      publicKey: E2eePublicKey(
        encPublicBytes: encPub,
        sigPublicBytes: sigPub,
        keyId: kid,
      ),
    );
  }

  /// Returns `true` if [text] contains a `MAMMOTH-E2EE-v1:` envelope.
  static bool containsEnvelope(String text) =>
      text.contains(kE2eeEnvelopePrefix);

  /// Extracts the raw `MAMMOTH-E2EE-v1:...` token from [text], or `null`.
  static String? extractEnvelope(String text) {
    final match = RegExp(
      r'MAMMOTH-E2EE-v1:[A-Za-z0-9_-]+',
    ).firstMatch(text);
    return match?.group(0);
  }

  /// Encrypts [plaintext] (and optional [inlineMedia]) to [recipients] plus
  /// [sender]'s own key so the sender can decrypt their own sent DMs.
  static Future<String> encryptMessage({
    required String plaintext,
    required E2eeIdentity sender,
    required List<E2eePublicKey> recipients,
    List<E2eeInlineMedia> inlineMedia = const [],
  }) async {
    // Deduplicate recipients and always include sender.publicKey.
    final uniqueRecipients = <String, E2eePublicKey>{
      sender.publicKey.keyId: sender.publicKey,
    };
    for (final r in recipients) {
      uniqueRecipients[r.keyId] = r;
    }

    final Uint8List payloadBytes;
    if (inlineMedia.isEmpty) {
      payloadBytes = Uint8List.fromList(utf8.encode(plaintext));
    } else {
      final structured = jsonEncode({
        't': plaintext,
        'm': [
          for (final media in inlineMedia)
            {
              'mime': media.mimeType,
              if (media.alt.isNotEmpty) 'alt': media.alt,
              'd': _b64uEncode(media.bytes),
            },
        ],
      });
      payloadBytes = Uint8List.fromList(
        utf8.encode('$_structuredMarker$structured'),
      );
    }

    // 1. Random 32-byte CEK and 24-byte nonce.
    final cek = await _aead.newSecretKey();
    final cekBytes = await cek.extractBytes();
    final nonce = _aead.newNonce();

    // 2. Encrypt payload with XChaCha20-Poly1305.
    final secretBox = await _aead.encrypt(
      payloadBytes,
      secretKey: cek,
      nonce: nonce,
      aad: _aadBytes,
    );
    final cipherAndMac = Uint8List(
      secretBox.cipherText.length + secretBox.mac.bytes.length,
    )
      ..setRange(0, secretBox.cipherText.length, secretBox.cipherText)
      ..setRange(
        secretBox.cipherText.length,
        secretBox.cipherText.length + secretBox.mac.bytes.length,
        secretBox.mac.bytes,
      );

    // 3. Wrap CEK per recipient using a fresh ephemeral X25519 keypair.
    final ephemeralKeyPair = await _x25519.newKeyPair();
    final ephemeralPubBytes = (await ephemeralKeyPair.extractPublicKey()).bytes;

    final recipientEntries = <Map<String, String>>[];
    for (final rec in uniqueRecipients.values) {
      final shared = await _x25519.sharedSecretKey(
        keyPair: ephemeralKeyPair,
        remotePublicKey: SimplePublicKey(
          rec.encPublicBytes,
          type: KeyPairType.x25519,
        ),
      );
      final kek = await _hkdf.deriveKey(
        secretKey: shared,
        nonce: ephemeralPubBytes,
        info: _wrapInfo,
      );
      final wrapNonce = _aead.newNonce();
      final wrappedBox = await _aead.encrypt(
        cekBytes,
        secretKey: kek,
        nonce: wrapNonce,
      );
      final wrappedBytes = Uint8List(
        wrappedBox.cipherText.length + wrappedBox.mac.bytes.length,
      )
        ..setRange(0, wrappedBox.cipherText.length, wrappedBox.cipherText)
        ..setRange(
          wrappedBox.cipherText.length,
          wrappedBox.cipherText.length + wrappedBox.mac.bytes.length,
          wrappedBox.mac.bytes,
        );
      recipientEntries.add({
        'k': rec.keyId,
        'n': _b64uEncode(wrapNonce),
        'w': _b64uEncode(wrappedBytes),
      });
    }

    // 4. Build unsigned envelope and sign with sender's Ed25519 key.
    final unsignedEnv = <String, dynamic>{
      'v': 1,
      'f': sender.publicKey.keyId,
      'e': _b64uEncode(ephemeralPubBytes),
      'n': _b64uEncode(nonce),
      'r': recipientEntries,
      'c': _b64uEncode(cipherAndMac),
    };
    final sigKeyPair = SimpleKeyPairData(
      sender.sigPrivateBytes,
      publicKey: SimplePublicKey(
        sender.publicKey.sigPublicBytes,
        type: KeyPairType.ed25519,
      ),
      type: KeyPairType.ed25519,
    );
    final signature = await _ed25519.sign(
      utf8.encode(jsonEncode(unsignedEnv)),
      keyPair: sigKeyPair,
    );

    final signedEnv = <String, dynamic>{
      ...unsignedEnv,
      's': _b64uEncode(signature.bytes),
    };
    return '$kE2eeEnvelopePrefix${_b64uEncode(utf8.encode(jsonEncode(signedEnv)))}';
  }

  /// Decrypts a `MAMMOTH-E2EE-v1:...` envelope embedded in [rawText].
  static Future<E2eeDecryptedMessage> decryptMessage({
    required String rawText,
    required E2eeIdentity myIdentity,
    E2eePublicKey? expectedSenderKey,
  }) async {
    final token = extractEnvelope(rawText);
    if (token == null) {
      throw E2eeException('No E2EE envelope found in message.');
    }
    final encoded = token.substring(kE2eeEnvelopePrefix.length);
    final Map<String, dynamic> env;
    try {
      env = jsonDecode(utf8.decode(_b64uDecode(encoded))) as Map<String, dynamic>;
    } catch (_) {
      throw E2eeException('Malformed E2EE envelope.');
    }

    if (env['v'] != 1) {
      throw E2eeException('Unsupported E2EE envelope version: ${env['v']}');
    }

    final senderKid = env['f'] as String? ?? '';
    final ephemeralPub = _b64uDecode(env['e'] as String);
    final nonce = _b64uDecode(env['n'] as String);
    final cipherAndMac = _b64uDecode(env['c'] as String);
    final recipientsList = (env['r'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();

    // Optional signature verification against expected sender key.
    bool? signatureVerified;
    final sigStr = env['s'] as String?;
    if (expectedSenderKey != null && sigStr != null && sigStr.isNotEmpty) {
      final unsignedEnv = <String, dynamic>{
        'v': env['v'],
        'f': env['f'],
        'e': env['e'],
        'n': env['n'],
        'r': env['r'],
        'c': env['c'],
      };
      final sigBytes = _b64uDecode(sigStr);
      signatureVerified = await _ed25519.verify(
        utf8.encode(jsonEncode(unsignedEnv)),
        signature: Signature(
          sigBytes,
          publicKey: SimplePublicKey(
            expectedSenderKey.sigPublicBytes,
            type: KeyPairType.ed25519,
          ),
        ),
      );
    }

    // Find recipient entry matching our identity's keyId.
    Map<String, dynamic>? myEntry;
    for (final entry in recipientsList) {
      if (entry['k'] == myIdentity.publicKey.keyId) {
        myEntry = entry;
        break;
      }
    }
    if (myEntry == null) {
      throw E2eeException('Message was not encrypted for this key.');
    }

    // Unwrap CEK.
    final myEncKeyPair = SimpleKeyPairData(
      myIdentity.encPrivateBytes,
      publicKey: SimplePublicKey(
        myIdentity.publicKey.encPublicBytes,
        type: KeyPairType.x25519,
      ),
      type: KeyPairType.x25519,
    );
    final shared = await _x25519.sharedSecretKey(
      keyPair: myEncKeyPair,
      remotePublicKey: SimplePublicKey(
        ephemeralPub,
        type: KeyPairType.x25519,
      ),
    );
    final kek = await _hkdf.deriveKey(
      secretKey: shared,
      nonce: ephemeralPub,
      info: _wrapInfo,
    );

    final wrapNonce = _b64uDecode(myEntry['n'] as String);
    final wrappedAll = _b64uDecode(myEntry['w'] as String);
    if (wrappedAll.length < 16) {
      throw E2eeException('Corrupt wrapped key.');
    }
    final wrappedCipher = wrappedAll.sublist(0, wrappedAll.length - 16);
    final wrappedMac = Mac(wrappedAll.sublist(wrappedAll.length - 16));
    final cekBytes = await _aead.decrypt(
      SecretBox(wrappedCipher, nonce: wrapNonce, mac: wrappedMac),
      secretKey: kek,
    );

    // Decrypt payload.
    if (cipherAndMac.length < 16) {
      throw E2eeException('Corrupt ciphertext.');
    }
    final cipherText = cipherAndMac.sublist(0, cipherAndMac.length - 16);
    final mac = Mac(cipherAndMac.sublist(cipherAndMac.length - 16));
    final plainBytes = await _aead.decrypt(
      SecretBox(cipherText, nonce: nonce, mac: mac),
      secretKey: SecretKey(cekBytes),
      aad: _aadBytes,
    );
    final decodedText = utf8.decode(plainBytes);

    if (decodedText.startsWith(_structuredMarker)) {
      final rawJson = decodedText.substring(_structuredMarker.length);
      final map = jsonDecode(rawJson) as Map<String, dynamic>;
      final mediaList = <E2eeInlineMedia>[];
      for (final item in (map['m'] as List<dynamic>? ?? const [])) {
        if (item is Map<String, dynamic>) {
          final mime = item['mime'] as String? ?? 'image/png';
          final data = item['d'] as String? ?? '';
          if (data.isNotEmpty) {
            mediaList.add(
              E2eeInlineMedia(
                mimeType: mime,
                bytes: _b64uDecode(data),
                alt: item['alt'] as String? ?? '',
              ),
            );
          }
        }
      }
      return E2eeDecryptedMessage(
        plaintext: map['t'] as String? ?? '',
        senderKeyId: senderKid,
        signatureVerified: signatureVerified,
        inlineMedia: mediaList,
      );
    }

    return E2eeDecryptedMessage(
      plaintext: decodedText,
      senderKeyId: senderKid,
      signatureVerified: signatureVerified,
    );
  }

  /// Exports [identity] encrypted with [passphrase] (PBKDF2-HMAC-SHA256 +
  /// XChaCha20-Poly1305) for transferring keys between devices.
  static Future<String> exportEncryptedBackup(
    E2eeIdentity identity, {
    required String passphrase,
  }) async {
    if (passphrase.isEmpty) {
      throw E2eeException('Passphrase cannot be empty.');
    }
    final salt = _aead.newNonce().sublist(0, 16);
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: 60000,
      bits: 256,
    );
    final key = await pbkdf2.deriveKeyFromPassword(
      password: passphrase,
      nonce: salt,
    );
    final nonce = _aead.newNonce();
    final box = await _aead.encrypt(
      utf8.encode(jsonEncode(identity.toJson())),
      secretKey: key,
      nonce: nonce,
    );
    final combined = Uint8List(box.cipherText.length + box.mac.bytes.length)
      ..setRange(0, box.cipherText.length, box.cipherText)
      ..setRange(
        box.cipherText.length,
        box.cipherText.length + box.mac.bytes.length,
        box.mac.bytes,
      );
    final payload = jsonEncode({
      'v': 1,
      's': _b64uEncode(salt),
      'n': _b64uEncode(nonce),
      'c': _b64uEncode(combined),
    });
    return '$kE2eeBackupPrefix${_b64uEncode(utf8.encode(payload))}';
  }

  /// Imports a passphrase-encrypted identity backup created by
  /// [exportEncryptedBackup].
  static Future<E2eeIdentity> importEncryptedBackup(
    String backup, {
    required String passphrase,
  }) async {
    final trimmed = backup.trim();
    if (!trimmed.startsWith(kE2eeBackupPrefix)) {
      throw E2eeException('Invalid backup format.');
    }
    final data =
        jsonDecode(
              utf8.decode(
                _b64uDecode(trimmed.substring(kE2eeBackupPrefix.length)),
              ),
            )
            as Map<String, dynamic>;
    final salt = _b64uDecode(data['s'] as String);
    final nonce = _b64uDecode(data['n'] as String);
    final combined = _b64uDecode(data['c'] as String);
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: 60000,
      bits: 256,
    );
    final key = await pbkdf2.deriveKeyFromPassword(
      password: passphrase,
      nonce: salt,
    );
    final plain = await _aead.decrypt(
      SecretBox(
        combined.sublist(0, combined.length - 16),
        nonce: nonce,
        mac: Mac(combined.sublist(combined.length - 16)),
      ),
      secretKey: key,
    );
    return E2eeIdentity.fromJson(
      jsonDecode(utf8.decode(plain)) as Map<String, dynamic>,
    );
  }
}
