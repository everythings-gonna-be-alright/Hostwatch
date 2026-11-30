# 0009 Everything on disk is encrypted; the key lives where your other processes can't read it

**Context.** Hostwatch's files (patterns, stories, domains, sessions, logs, the activity history) were plain JSON
with mode 0600. That keeps other *users* out and nothing else: any process running as you, an AI agent included,
could read all of it. FileVault doesn't help (it protects the disk, not one user from their own processes).
Encrypting with a key that sits next to the data, or anywhere a same-user process can fetch it silently, would be
theatre.

**Decision.** One random 256-bit data key, AES-256-GCM for every file (`Vault`). The key is kept:

- in the **Secure Enclave** when there is one (Apple silicon, T2): wrapped by an Enclave key that never leaves it,
  the wrapped blob in `vault.key`; useless on another Mac or to anything but Hostwatch's own code, which the
  Enclave key's keychain access control checks;
- else as a **keychain item** whose access list names only Hostwatch's code (its designated requirement): any other
  process gets macOS's keychain dialog and needs your password.

Whole files: `HWV1` + the sealed box. Append-only files (the pattern journal, the MCP access log): one sealed,
base64 line each. History blocks: each sealed on its own, so Time Travel still reads only the blocks it needs.
A file or line without the marker was read as plain (older versions) and rewritten sealed on the next save. Since
the security audit of 2026-11 a plain file is refused once the key exists: another program could write one and
Hostwatch would load its decisions (marked as yours), rules or MCP token hash. Plain is trusted only with no key at
all, or in the run that makes the key (the move from 0.12). History blocks from before 0.13.0 are plain gzip and stay
readable, they can't be rewritten. Tests
use an in-memory key and never touch the keychain. The collector (root) writes none of these files.

**Status.** The Enclave path needs `com.apple.application-identifier` and a keychain access group, which a Developer
ID build may carry only with a provisioning profile (without one macOS kills the process at launch, seen 2026-11-07).
Until the profile is in place, released builds use the keychain item; the code wraps the key into the Enclave and
drops the item the first time the Enclave is reachable.

**Consequences.** `zcat`/`zgrep` on history files no longer work by hand; `--export-history` goes through the key,
and like every mode that prints sealed data it asks you first (Touch ID or your password), since any program running
as you can start the binary.
A backup of the files is only useful together with the keychain (Time Machine includes it); a lost Enclave key or
keychain item means the files can't be read, and Hostwatch starts over with a new key and says so. Reading and
writing cost nothing noticeable (hardware AES). The MCP server, the same signed binary, reads through the key.
