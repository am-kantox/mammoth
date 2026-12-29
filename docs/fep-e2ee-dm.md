---
slug: "e2ee-dm"
authors: Aleksei Matiushkin <am@oeditus.com>
status: DRAFT
dateReceived: 2026-12-29
trackingIssue: https://github.com/am-kantox/mammoth/issues
discussionsTo: https://github.com/am-kantox/mammoth/issues
---

# FEP-e2ee-dm: Client-Side End-to-End Encrypted Direct Messages over ActivityPub

## Summary

This proposal defines a lightweight, zero-server-change, client-side **End-to-End Encryption (E2EE)** envelope format and public-key discovery mechanism for ActivityPub / Mastodon direct messages (`visibility: "direct"`). It uses modern, pure-software cryptographic primitives (**X25519**, **Ed25519**, **HKDF-SHA256**, **XChaCha20-Poly1305**) so any Fediverse client on Android, iOS, Linux, macOS, or Web can exchange authenticated, confidential messages without requiring changes to existing Mastodon instances.

## Motivation

In ActivityPub and Mastodon, "Direct Messages" (`visibility: "direct"`) are ordinary `Note` objects whose `to` array contains only mentioned actors. They are stored in plaintext on both the sender's and recipient's servers, visible to instance administrators, database backups, and anyone inadvertently `@mentioned` in a reply.

While full Signal-style Double Ratchet or MLS (RFC 9420) protocols provide stronger properties (Forward Secrecy and Post-Compromise Security), they require a dedicated PreKey / KeyPackage server that standard Mastodon instances do not expose. This FEP specifies **Tier 1** — an immediately deployable, stateless, multi-recipient E2EE layer that works today on unmodified Mastodon servers — while defining a clean upgrade path to **Tier 2** (Double Ratchet / MLS via an external KeyPackage service such as Amic).

## Design Goals & Non-Goals

### Goals
- **Zero server changes required**: Works over existing Mastodon `/api/v1/statuses` (`visibility: "direct"`), `/api/v1/conversations`, and `/api/v1/accounts/*` APIs.
- **Multi-recipient & self-decryptable**: Every message encrypts a random 256-bit Content Encryption Key (CEK) to each recipient's public key *and* the sender's own public key so the sender can read their own sent DMs across devices.
- **Authenticated**: Envelopes are signed with the sender's Ed25519 identity key (in addition to AEAD authentication).
- **Compact wire format**: Fits comfortably inside standard 500-character Mastodon posts.
- **Trust-On-First-Use (TOFU) & Out-of-Band Verification**: Peers verify each other using short deterministic Safety Numbers; key changes trigger a prominent warning.

### Non-Goals (Tier 1)
- **Metadata hiding**: Servers still observe sender, recipients (`@mentions`), timestamps, and `in_reply_to_id` threading.
- **Perfect Forward Secrecy (PFS) & Post-Compromise Security (PCS)**: Deferred to **Tier 2** (see *Future Work*).

---

## Specification

### 1. Identity Keys

Each account generates a persistent **E2EE Identity Bundle** consisting of:
- **Encryption keypair (`enc`)**: `X25519` (32-byte raw public key).
- **Signing keypair (`sig`)**: `Ed25519` (32-byte raw public key).

The compact public identity string is encoded as:

```text
mkey1:<base64url(enc_pub_32 || sig_pub_32)>
```

- `enc_pub_32 || sig_pub_32` is exactly 64 bytes (`86` base64url characters without padding).
- Total length of `mkey1:...` is **92 characters** — easily fitting inside a Mastodon profile metadata field (255-character limit).

A 16-bit **Key ID (`kid`)** is derived as the first 8 bytes of `SHA-256(enc_pub_32 || sig_pub_32)` encoded as base64url (11 chars).

### 2. Public Key Discovery

Clients discover a peer's `mkey1:...` public key using any of the following mechanisms (checked in order):

1. **Mastodon Profile Metadata Field (`fields` / ActivityPub `PropertyValue`)**:
   - A profile field whose `name` matches `Mammoth Key` or `E2EE Key` (case-insensitive) and whose plain-text `value` contains a valid `mkey1:...` token.
   - Users can publish their key via `PATCH /api/v1/accounts/update_credentials` without any server modifications.
2. **Profile Bio (`note`) fallback**:
   - Any `mkey1:...` token found in the actor's profile bio text.
3. **Optional Key Directory (e.g. Amic)**:
   - Future / optional `/v1/keys/{actor}` endpoint returning the actor's `mkey1:...` (and in Tier 2, X3DH/MLS PreKey bundles).

### 3. Trust-On-First-Use (TOFU) & Safety Numbers

- When a client first observes a `mkey1:...` for a canonical `user@host`, it pins `(handle -> mkey1, verified: false)` locally.
- If a subsequent fetch returns a **different** `mkey1:...` for that handle, the client MUST warn the user of a key change before encrypting to the new key.
- A **Safety Number** between two identities `A` and `B` is computed deterministically by sorting `(pubBytes(A), pubBytes(B))` lexicographically, computing `SHA-256(min || max)`, and formatting the first 12 bytes as 6 uppercase 4-hex-digit groups (e.g. `A1B2-C3D4-E5F6-7890-1234-5678`) so both peers see the exact same string.

### 4. Encryption & Wire Format

Given a UTF-8 plaintext payload `P` (plain text or structured JSON/markup, see Section 5), sender keypair `(S_enc, S_sig)`, and recipient public keys `R_1, ..., R_n` (always including `S_enc` so the sender can decrypt):

1. **Content Encryption Key (CEK)**: Generate a cryptographically random 32-byte `CEK` and 24-byte `nonce`.
2. **Optional Compression**: If `P.length >= 128` bytes and `deflate(P)` is smaller than `P`, set flag `z = 1` and encrypt `deflate(P)`; otherwise `z = 0` and encrypt `P`.
3. **Encrypt Payload**:
   ```text
   (ciphertext, mac) = XChaCha20-Poly1305.encrypt(
       key: CEK,
       nonce: nonce,
       plaintext: payload_bytes,
       aad: "MAMMOTH-E2EE-v1"
   )
   ```
4. **Wrap CEK per Recipient**:
   - Generate a fresh ephemeral X25519 keypair `(E_priv, E_pub)` per message.
   - For each recipient `R_i`:
     - `shared_i = X25519(E_priv, R_i.enc_pub)`
     - `kek_i = HKDF-SHA256(ikm: shared_i, salt: E_pub, info: "mammoth-e2ee-v1-wrap", len: 32)`
     - Generate a 24-byte `wrap_nonce_i`
     - `wrapped_i = XChaCha20-Poly1305.encrypt(key: kek_i, nonce: wrap_nonce_i, plaintext: CEK)`
     - Entry: `{ "k": kid(R_i), "n": b64u(wrap_nonce_i), "w": b64u(wrapped_i) }`
5. **Sign Envelope**:
   - Construct unsigned JSON object `env`:
     ```json
     {
       "v": 1,
       "f": "<sender_kid>",
       "e": "<b64u(E_pub)>",
       "n": "<b64u(nonce)>",
       "z": 0,
       "r": [ { "k": "...", "n": "...", "w": "..." } ],
       "c": "<b64u(ciphertext || mac)>"
     }
     ```
   - Compute `sig = Ed25519.sign(S_sig, utf8(canonical_json(env)))` and set `"s": b64u(sig)`.
6. **Transport inside Mastodon `direct` status**:
   ```text
   @alice@mastodon.social
   MAMMOTH-E2EE-v1:<base64url(utf8(json(env)))>
   ```
   - `@mentions` MUST appear outside the envelope so ActivityPub / Mastodon delivers the `direct` status to the intended recipients.
   - Clients MUST warn the sender if any `@mentioned` actor does not have a known `mkey1:` key (since they would receive the ciphertext without being able to decrypt it).

### 5. Encrypted Payload Format & Embedded Media Analysis

The decrypted bytes `P` are either:
- **Plain UTF-8 text** (default for compact messages), or
- **Structured envelope** (when prefixed with a content-type marker or JSON/markup header) supporting rich text and inline encrypted media.

#### Analysis: Embedding Encrypted Attachments as "Text" Inside Encrypted Messages

Can we embed encrypted photos/audio/files directly as text inside encrypted DMs and render them back into native media in Mammoth? **Yes — with important size constraints that depend on the server's character limit:**

1. **Byte & Character Budget Math**:
   - Base64url encoding expands binary data by **4/3 (33.3%)**.
   - On a **500-character Mastodon instance** (`mastodon.social`, `mastodon.ml`, etc.):
     - Overhead for `@mention` + `MAMMOTH-E2EE-v1:` + JSON envelope (2 recipients: recipient + self) is ~**340 characters**.
     - That leaves ~**160 characters (~120 raw bytes)** in a single 500-char status — enough for short text messages (~100–140 chars, or more with deflate compression), **not** enough for a photo in a single post (even a tiny 15 KB WebP thumbnail takes ~20,000 base64 characters, or ~125 chained 500-char replies).
   - On **5,000–50,000-character instances** (Akkoma, Pleroma, GoToSocial, Sharkey, or Mastodon instances with raised `max_toot_chars`, e.g. `infosec.exchange` at 1,500 chars or 5,000+ chars):
     - A 5,000-char post holds ~**3.4 KB** of binary payload — enough for tiny icons, vector SVG/LMML diagrams, or ultra-compressed stickers/thumbnails.
     - A 50,000-char post holds ~**36 KB** — enough for a crisp AVIF/WebP photo!
   - **Multi-part Chunking (Reply Chain)**:
     - Splitting a 20 KB WebP photo across 500-char posts requires ~40–60 sequential Mastodon replies, which hits Mastodon rate limits and floods notification feeds. Chunking is practical only for **2–5 parts** (up to ~1–2 KB on 500-char servers, or ~15–25 KB on 5,000-char servers).

2. **Role of a Lightweight Markup Language (e.g. LMML)**:
   - A compact markup language (such as LMML or a minimal inline tag syntax inside the decrypted plaintext) is an **excellent fit for the decrypted body layer**:
     - The sender composes text + lightweight rich formatting + inline media blocks (e.g., `[media mime=image/webp alt="..." data=<base64>]` or `[media mime=image/webp alt="..." url=https://... key=<b64u> sha256=<b64u>]`).
     - The entire markup document is encrypted as one unit inside `MAMMOTH-E2EE-v1:...`.
     - On the recipient's side, after decryption, Mammoth's parser recognizes the media block:
       - **Inline mode (`data=...`)**: decodes the base64 bytes directly into `Image.memory(...)` (zero external fetches, ideal for small images/diagrams/SVG/stickers on high-char-limit instances).
       - **Encrypted-blob pointer mode (`url=... key=... sha256=...`)**: fetches an opaque encrypted blob from an external blob host (e.g. an Amic encrypted media endpoint), verifies `SHA-256`, decrypts with the per-attachment `key`, and renders it natively in `Image.memory(...)` / `ImageViewerDialog` — **even on 500-char Mastodon instances** and for full-resolution photos!
   - *(Note: `../lmml` was not present in the local workspace during drafting; once its grammar is available, the payload `contentType` field can declare `text/lmml` directly.)*

3. **Recommendation**:
   - **Phase 1 (Implemented now)**: Support compact UTF-8 text E2EE DMs + inline structured media markers (`[mammoth-media:mime;base64]` / JSON payload) so any small inline media embedded in text is automatically recognized and rendered back as a native image in the recipient's client!
   - **Phase 2 (Amic Encrypted Blob Store)**: Add an opaque encrypted blob upload endpoint to Amic so full-resolution photos work seamlessly inside 500-char Mastodon E2EE DMs using the same decrypted markup pointer format.

---

## Security Considerations

1. **Key Storage**: Private keys SHOULD be stored in OS-backed secure storage (Android Keystore, iOS/macOS Keychain, Linux Secret Service) and backed up only as passphrase-encrypted exports.
2. **Accidental Recipient Leakage**: Because Mastodon delivers `direct` statuses to every `@mentioned` handle, clients MUST highlight any `@mention` lacking a verified/known key before sending.
3. **Key Compromise**: Under Tier 1, compromise of a long-term X25519 private key allows decrypting past messages encrypted to that key. Users requiring Forward Secrecy should rotate keys periodically until Tier 2 is deployed.
4. **Signature Verification**: Clients MUST verify the Ed25519 signature against the sender's pinned `sig_pub` before displaying a "Verified" lock badge.

---

## Future Work: Tier 2 (Signal / MLS-Grade E2EE)

To achieve **Perfect Forward Secrecy (PFS)**, **Post-Compromise Security (PCS)**, and scalable encrypted group chats, **Tier 2** (`MAMMOTH-E2EE-v2`) is planned to adopt:
- **X3DH + Double Ratchet** (for 1:1 DMs) or **MLS (RFC 9420)** (for both 1:1 and multi-device/group DMs).
- **PreKey / KeyPackage hosting on Amic** (`amic.oeditus.com`), allowing any Mastodon or Amic user to publish ephemeral key packages without modifying Mastodon servers.

---

## References
- RFC 7748: Elliptic Curves for Security (X25519)
- RFC 8032: Edwards-Curve Digital Signature Algorithm (Ed25519)
- RFC 5869: HMAC-based Extract-and-Expand Key Derivation Function (HKDF)
- RFC 8439 / draft-irtf-cfrg-xchacha: XChaCha20-Poly1305
- RFC 9420: The Messaging Layer Security (MLS) Protocol
- ActivityPub W3C Recommendation
