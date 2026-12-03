# 0027 Urgent notices are signed plain text from the public repository

**Context.** When a release has a serious security flaw, everyone running Hostwatch should hear about it at once, not
at the next daily update check and not only if they read GitHub. But a message that pops up on every user's Mac is a
target: a stolen GitHub token could post "Hostwatch found malware, run this command to fix it" to all of them, from an
app they trust to tell them about threats.

**Decision.**

1. **One file, the update check's host.** `NOTICE.txt` at the root of the public repository, read through
   `api.github.com` (contents, raw) about 20 s after launch and every 3 hours, with only `Hostwatch/<version>` as the
   user agent. No new host leaves the Mac. A missing file means no notice: that is how one is withdrawn.
2. **Signed with a key that isn't on GitHub.** Ed25519. The public key is built into the app
   (`NoticeFormat.publicKey`), the private key stays in the developer's login Keychain (`Hostwatch --notice-key`).
   `Hostwatch --sign-notice draft.txt` signs a draft after the same checks the app makes. A notice that is unsigned,
   altered or signed by another key is never shown. Write access to the repository is not enough.
3. **Text and nothing more.** Strict UTF-8, at most 8 KB, a title of 120 characters and 3,000 of text. No control
   characters, no invisible formatting (direction overrides, zero-width), no private-use or unassigned code points. A
   fixed header (`id`, optional `below` and `until`, `signature`) and any other field rejects the file. Shown with
   `Text(verbatim:)`: no Markdown, no link detection, nothing to click but its two buttons.
4. **Shown at once.** A new notice opens in a small window over other apps (`UrgentNoticeWindow`, floating, all
   Spaces). **I've Read It** keeps it from showing again. **Remind Me Later** shows it at the next check.
5. **Only to those it concerns.** `below: 0.26.1` shows it only to older versions, `until: 2027-01-31` stops it after
   that day. It can be turned off in Settings ▸ General.

**Consequences.** Losing the private key means no notices until a release carries a new public key: keep a copy of it
offline. Whoever holds the key can still write a misleading notice, and an old signed notice could be posted again,
which `until` limits. A notice can't carry a link by design: it names where to look in words ("the release page").
