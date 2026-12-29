# Mammoth Roadmap

This document tracks major planned capabilities beyond the current release.

---

## Planned: Tier 2 E2EE Direct Messages (Signal / MLS-Grade)

Mammoth's current E2EE Direct Messages implement **Tier 1** ([FEP-e2ee-dm](fep-e2ee-dm.md)): pure-Dart X25519 + XChaCha20-Poly1305 + Ed25519 per-message authenticated encryption with zero server requirements, Mastodon profile key discovery, and TOFU Safety Numbers.

In the future, we plan to implement **Tier 2 (`MAMMOTH-E2EE-v2`)**:

- **Perfect Forward Secrecy (PFS) & Post-Compromise Security (PCS)** via **X3DH + Double Ratchet** or **MLS (RFC 9420)**.
- **PreKey / KeyPackage Service on Amic (`amic.oeditus.com`)**: publish and consume one-time PreKeys / MLS KeyPackages for both Mastodon and Amic identities without requiring Mastodon server changes.
- **Full-Resolution Encrypted Media via Opaque Blob Relay**: encrypt photos/audio client-side (after EXIF stripping), upload opaque ciphertext blobs to an Amic encrypted blob endpoint, and embed only the compact `{url, key, sha256}` pointer inside the encrypted DM (compatible with 500-char Mastodon instances).
- **Rich Decrypted Markup (LMML)**: support lightweight markup inside decrypted DM bodies for structured text and inline/referenced encrypted media.
- **OS Keychain / Hardware Keystore Binding**: store identity and ratchet private keys in platform-native secure enclaves with passphrase-encrypted cross-device backup/restore.
