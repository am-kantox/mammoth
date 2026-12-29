# End-to-End Encrypted Direct Messages in Mammoth

A practical guide to how end-to-end encryption (E2EE) works in Mammoth, how to set it up, and what it protects.

---

## Why Use E2EE on Mastodon?

In standard Mastodon and ActivityPub, **"Direct" (Mentioned people only)** posts are **not** private end-to-end encrypted chats. They are regular posts stored in plaintext on both your server and your recipient’s server — meaning instance administrators, server backups, or anyone accidentally `@mentioned` in a reply can read them.

Mammoth adds **client-side End-to-End Encryption** ([FEP-e2ee-dm](fep-e2ee-dm.md)) directly on top of Mastodon Direct Messages:
- Your message is encrypted **on your device** before it is sent.
- Your Mastodon server and your recipient’s Mastodon server only see scrambled text (`MAMMOTH-E2EE-v1:...`).
- Only your recipient’s device (and your own devices with your key) can decrypt and read the message.
- **No server changes are required** — it works on `mastodon.social`, `mastodon.ml`, `infosec.exchange`, and any other Mastodon-compatible server.

> **Note:** Both you and the person you are messaging need to use **Mammoth** (or another client implementing `FEP-e2ee-dm`). If someone opens an encrypted DM in the regular Mastodon web interface, they will only see the `MAMMOTH-E2EE-v1:...` ciphertext block.

---

## Getting Started (Step by Step)

### 1. Publish Your Public Key

1. Open the **Tools** tab → **Server** → **Direct messages (E2EE)**.
2. Tap the **Key** icon (`🔑`) in the top-right corner.
3. Mammoth automatically generates your personal E2EE keypair on your device and displays your compact **public key** (`mkey1:...`).
4. Tap **Publish to profile**.

This adds a `Mammoth Key` field to your Mastodon profile metadata containing **only your public key**. Sharing your public key is completely safe — others use it to lock messages *for* you, while your **private key** never leaves your device.

### 2. Verify Your Contact (Safety Numbers)

1. Open your contact’s **Profile** in Mammoth.
2. If they have published a `Mammoth Key`, an **E2EE** lock badge appears next to their name.
3. Tap the **E2EE** badge to view your shared **Safety Number** (six 4-character hex groups, e.g. `A1B2-C3D4-E5F6-7890-1234-5678`).
4. Both you and your contact see the **exact same Safety Number**. Compare it over another channel (in person, voice call, Signal, etc.) and tap **Mark verified**. The badge will update to **E2EE Verified**.

### 3. Send an Encrypted Direct Message

You can start an encrypted DM in two ways:
- **From a contact’s profile**: Tap their **E2EE** badge → **Encrypted DM**.
- **From the Composer**: Tap **New Post** (`+`), switch visibility to **Direct**, tap the **Lock** icon (`🔒`) in the toolbar, mention `@username@instance`, type your message, and tap **Publish**.

**Safety guard against accidental leaks:** Before sending, Mammoth checks that *every* `@mentioned` account has a published `Mammoth Key`. If anyone mentioned does not have a key, Mammoth refuses to send the message rather than silently falling back to plaintext.

### 4. Read Encrypted Direct Messages

Open **Tools → Server → Direct messages (E2EE)** to view your DM inbox. Mammoth automatically detects `MAMMOTH-E2EE-v1:...` messages, decrypts them locally, and shows a status badge above the text:

| Badge | Meaning |
|---|---|
| **E2EE · Verified** *(accent)* | Decrypted and the sender’s digital signature matched their pinned public key. |
| **E2EE Encrypted** *(accent)* | Decrypted successfully; the sender’s key is not yet pinned on this device. |
| **E2EE · Invalid signature** *(red)* | Warning — the cryptographic signature did not match the sender’s pinned key. |
| **Key unavailable on this device** | The message was encrypted to a different key (for example, before you restored your key backup on a new device). |

---

## Using Multiple Devices (Backup & Restore)

Because your private key is generated and stored **locally on your device**, a second device (e.g., your phone + Linux desktop) won’t be able to read your encrypted DMs until you copy your key over.

### Exporting a Backup
1. Go to **Tools → Server → Direct messages (E2EE)** → **Key** icon (`🔑`).
2. Tap **Backup** and enter a strong passphrase.
3. Mammoth encrypts your private key with your passphrase (`MAMMOTH-KEY-BACKUP-v1:...`) and copies it to your clipboard.
4. Store this backup safely (for example, in a password manager).

### Restoring on Another Device
1. On the new device, go to **Direct messages (E2EE)** → **Key** icon (`🔑`) → **Restore**.
2. Paste your `MAMMOTH-KEY-BACKUP-v1:...` string and enter your passphrase.
3. Both devices now share the same identity key and can read all past and future encrypted DMs.

---

## Understanding "E2EE Key Changed" Warnings

Mammoth uses **Trust-On-First-Use (TOFU)**: the first time you see a contact’s `Mammoth Key`, Mammoth pins it locally.

If that contact’s profile later advertises a **different** key, Mammoth displays a red **E2EE Key Changed** warning badge on their profile and does **not** silently overwrite the old pin.

Why might a key change?
- **Normal reason**: Your contact reinstalled Mammoth or moved to a new device without restoring their key backup, so they generated a fresh key.
- **Suspicious reason**: Someone compromised their account or altered their profile field.

**What to do:** Confirm the new Safety Number with your contact over another channel, then tap **Accept new key** in the Safety Number dialog.

---

## What Is Protected — and What Is Not

We believe in being completely transparent about what client-side E2EE over ActivityPub can and cannot hide:

### Protected
- **Message contents**: Mastodon servers, admins, and network observers cannot read your message text.
- **Inline encrypted attachments**: Small media embedded inside the encrypted payload is decrypted and rendered natively on-device.
- **Authenticity & integrity**: Every message is digitally signed by the sender’s key and authenticated against tampering.
- **Self-decryption**: Every message you send is also encrypted to your own key so you can read your own sent history.

### Not Protected (Current Tier 1 Limitations)
- **Metadata**: Mastodon servers still know *who* messaged *whom* (the `@mentions` must remain visible for ActivityPub routing), *when* you messaged, and reply threading (`in_reply_to_id`).
- **Forward Secrecy**: In Tier 1, if someone steals your device’s private key *and* has saved copies of past encrypted DMs, they could decrypt those past messages. **Forward Secrecy** (Signal Double Ratchet / MLS) is planned for **Tier 2** — see [ROADMAP.md](ROADMAP.md).
- **Large photos on 500-character servers**: Standard Mastodon servers limit posts to 500 characters and re-encode media uploads. Full-resolution encrypted photo attachments require an encrypted blob relay (planned via Amic in Tier 2).

---

## Under the Hood (For the Curious)

Mammoth’s E2EE implementation is 100% pure Dart (behaving identically on Android, iOS, Linux, macOS, and Web) and uses audited, modern primitives:

- **Key Agreement**: `X25519` (ephemeral per-message keypair + recipient static public key) with `HKDF-SHA256` key derivation.
- **Encryption**: `XChaCha20-Poly1305` (256-bit random per-message Content Encryption Key, 192-bit nonce, associated data `"MAMMOTH-E2EE-v1"`).
- **Signatures**: `Ed25519` over the canonical envelope header and ciphertext.
- **Key Backups**: `PBKDF2-HMAC-SHA256` (60,000 iterations) + `XChaCha20-Poly1305`.

For the full technical wire format and protocol specification, see [FEP-e2ee-dm](fep-e2ee-dm.md).

---

## Frequently Asked Questions

**What happens if I remove the `Mammoth Key` field from my Mastodon profile?**
People who already pinned your key can still message you, and you can still read existing encrypted DMs, but new contacts won’t be able to discover your public key automatically until you publish it again.

**Can I send a group encrypted DM to multiple people?**
Yes! Mention all recipients (`@alice@a.social @bob@b.social`) with visibility set to **Direct** and the **Lock** icon enabled. Mammoth wraps the message key individually for every mentioned recipient (plus yourself) — provided every mentioned person has a published `Mammoth Key`.

**Why did Mammoth refuse to send my encrypted DM?**
Either you didn’t include an `@mention` in the message, or one of the `@mentioned` people hasn’t published a `Mammoth Key` yet. Turn off the lock icon only if you intentionally want to send a normal unencrypted Mastodon direct message.
