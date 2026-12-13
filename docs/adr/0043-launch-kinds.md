# 0043 New launches by kind

**Context.** Ask on Launches asked about every new command. In one day it would have asked 483 times. Most were scripts
in Claude Code's temp folder (329), scripts in projects (63) and Apple's `codesign` and `ditto` (48). People went back to
Watch within minutes.

**Decision.**

1. **Kinds settle what would be a question.** A new launch nothing decided gets a kind (`LaunchKinds.kind`), and your
   choice for that kind answers it in Ask. Your pattern decisions, threat lists, high risk and macOS's own programs
   come first. Strict ignores kinds. Watch counts by them.
2. **Every kind asks by default.** Nothing that asked before runs unasked until you choose. **Ask Less** allows apps from
   identified developers, Apple's tools, package-manager tools, scripts in your folders, scripts your coding agent
   wrote and what your builds make. On that day it left 34 questions.
3. **Risky kinds never allow.** Inline code, scripts from temp or Downloads, unsigned programs, starting at login and
   reading passwords offer only Ask or Block. Allowing them would trust an interpreter or a persistence tool broadly
   (ADR 0003).
4. **Scripts in your folders means folders that are yours.** A script is read against the folder it started in (the
   collector sends an interpreter's working folder, and a held launch's answer is reused only in the same folder).
   Its repository is yours when the reflog shows a commit made here, or when its `.git` is a week old. Folders outside
   git go by their own age. Anything else is *Scripts in new folders*, Ask or Block only. A quarantined script is a
   downloaded one. *Mine* and *Not Mine* on the page decide a folder by hand (`ScriptFolders`).
5. **The agent's folder is checked, not assumed.** `/tmp/claude-<uid>` counts only while you own it and nobody else may
   write in it. Anyone can create a folder in /tmp first.

**Rejected.** *A fifth mode between Watch and Ask*: one more word to learn, and Ask with choices says the same.
*Kinds as Safe marks on patterns*: a kind is a setting you can take back, not a decision on each pattern.
*Ask Less on by default*: protection never loosens by itself.

**Rejected, for folders.** *Your git email in the author line*: anyone can write it into a commit. *Asking git*: a launch
of its own for every question. *The whole home folder*: it trusted a repository the moment it was cloned.

**Consequences.** With Ask Less, a script in a repository you committed in runs unasked, and so does one in a repository
a week old. A poisoned script that waits a week, or lands in a repository you work in, still runs, but stays watched:
what it launches, reads and connects to is judged on its own. Install scripts stay under the package guard. Kinds don't
mark patterns, so turning a kind back to Ask brings its questions back.
