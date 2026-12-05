#!/usr/bin/env python3
"""The contribution rules in CONTRIBUTING.md, checked.

  check-contribution.py pre-commit       the local hook: no commit on main, branch names
  check-contribution.py pre-merge-commit the local hook: a merge into main brings signed commits from one branch
  check-contribution.py pr REPO_DIR      GitHub Actions: a pull request follows every rule (reads the event and
                                         asks the GitHub API with GITHUB_TOKEN)
  check-contribution.py self-test        the rules on made-up cases (the test run calls it)

Standard library only: it runs on a bare GitHub runner and on a Mac with the Command Line Tools' Python 3.9.
On GitHub it is taken from main, never from the pull request, so a pull request can't change its own checks.
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import urllib.request

TYPES = ("feat", "fix", "docs", "chore", "refactor", "perf", "test", "build", "ci", "style", "revert")
BRANCH = re.compile(r"^(?:%s)/[a-z0-9]+(?:[-.][a-z0-9]+)*$" % "|".join(TYPES))
# The maintainer's version branches: 0.28.0, release/0.28.0.
RELEASE = re.compile(r"^(?:release/)?\d+\.\d+\.\d+$")
# A change this big, or one of these, is significant: its design needs an issue the maintainer marked approved.
# Every pull request is reviewed besides, small or not: that is branch protection's review rule (.github/CODEOWNERS).
SIGNIFICANT_LINES = 300
APPROVAL_TYPES = ("feat", "refactor", "perf")
SENSITIVE_PATHS = ("src/hostwatch/Collector/", "Package.swift", "scripts/hooks/", "scripts/check-contribution.py",
                   ".github/", "LICENSE")
# Written by scripts/build-docs.py: they follow a chapter, so they don't count toward a change's size.
GENERATED = re.compile(r"^docs/(?:docs/|llms[^/]*\.txt$|sitemap\.xml$)")
APPROVED_LABEL = "approved"
MAINTAINERS = ("OWNER", "MEMBER")


# MARK: The rules, pure

def branch_problem(name: str, release_ok: bool) -> str | None:
    if name == "main":
        return "Work on a branch made from main, not on main itself."
    if BRANCH.match(name) or (release_ok and RELEASE.match(name)):
        return None
    return (f"Branch \"{name}\" doesn't follow the naming rule. Use <type>/<short-name> in lowercase with hyphens, "
            f"where the type is one of {', '.join(TYPES)}. For example feat/port-scan-story or fix/menu-bar-dot.")


def approval_reasons(branch: str, files: list[tuple[str, int]]) -> list[str]:
    """Why a change needs an approved issue first, empty when it doesn't. `files`: (path, lines changed)."""
    reasons = []
    kind = branch.split("/", 1)[0]
    if kind in APPROVAL_TYPES:
        reasons.append(f"it is a {kind} change")
    lines = sum(n for path, n in files if not GENERATED.match(path))
    if lines > SIGNIFICANT_LINES:
        reasons.append(f"it changes {lines} lines (more than {SIGNIFICANT_LINES})")
    touched = sorted({p for path, _ in files for p in SENSITIVE_PATHS if path == p or path.startswith(p)})
    if touched:
        reasons.append("it changes " + ", ".join(touched))
    return reasons


# The app's code, and where a change to it is declared: the reference, an ADR, the changelog, the README.
CODE = re.compile(r"^src/")
DOCUMENTATION = re.compile(r"^(?:CHANGELOG\.md|README\.md|docs/(?!docs/)[^/]+(?:/[^/]+)*\.md)$")
# Only the author knows whether a change needs words: one that doesn't says so, with the reason.
NO_DOCS = re.compile(r"no docs needed\s*:\s*\S", re.IGNORECASE)


def docs_problem(paths: list[str], text: str) -> str | None:
    """A code change that declares itself nowhere and doesn't say why. `text`: the description or the commits."""
    if not any(CODE.match(p) for p in paths) or any(DOCUMENTATION.match(p) for p in paths) or NO_DOCS.search(text or ""):
        return None
    return ("This change touches the app's code but no documentation. Declare it where it belongs: the chapter in "
            "docs/reference/ for a change in behaviour, docs/adr/ for a decision, a line in CHANGELOG.md for anything "
            "people notice. If it really needs none, say why in the description, for example "
            "\"No docs needed: a refactor with no change in behaviour\" (CONTRIBUTING.md, Documentation).")


def referenced_issues(body: str) -> list[int]:
    return sorted({int(n) for n in re.findall(r"(?<![\w/])#(\d+)\b", body or "")})


def merge_problems(merges: list[list[str]], on_main) -> list[str]:
    """Merges inside a branch may only bring main in. `merges`: [commit, parent, parent…]."""
    out = []
    for commit, *parents in merges:
        foreign = [p for p in parents[1:] if not on_main(p)]
        if foreign:
            out.append(f"Commit {commit[:9]} merges another branch ({', '.join(p[:9] for p in foreign)}). "
                       "A branch is made from main and only main may be merged into it.")
    return out


def signing_problem(gpgsign: str, key: str, fmt: str) -> str | None:
    """Git's own settings, before a commit is made: the hook can't see the commit's signature, only whether git will
    sign it. An SSH key is a file path or the key itself, a GPG key may be git's default (empty)."""
    if gpgsign.strip().lower() not in ("true", "yes", "on", "1"):
        return "Commit signing is off. Turn it on with: git config commit.gpgsign true (CONTRIBUTING.md, Signed commits)."
    if fmt.strip() == "ssh" and not key.strip():
        return "Commit signing uses SSH but no key is set. Set it with: git config user.signingkey ~/.ssh/id_ed25519.pub"
    return None


def unsigned(commits: list[tuple[str, bool]]) -> list[str]:
    return [sha for sha, signed in commits if not signed]


# MARK: Git and GitHub

def git(*args: str, cwd: str | None = None, check: bool = True) -> str:
    r = subprocess.run(["git", *args], cwd=cwd, capture_output=True, text=True)
    if check and r.returncode != 0:
        raise SystemExit(f"git {' '.join(args)} failed: {r.stderr.strip()}")
    return r.stdout.strip()


def is_ancestor(commit: str, of: str, cwd: str | None = None) -> bool:
    return subprocess.run(["git", "merge-base", "--is-ancestor", commit, of], cwd=cwd).returncode == 0


def merges_between(base: str, tip: str, cwd: str | None = None) -> list[list[str]]:
    out = git("rev-list", "--merges", "--parents", f"{base}..{tip}", cwd=cwd)
    return [line.split() for line in out.splitlines() if line]


def has_signature(commit: str) -> bool:
    raw = git("cat-file", "commit", commit)
    header = raw.split("\n\n", 1)[0]
    return any(line.startswith(("gpgsig ", "gpgsig-sha256 ")) for line in header.splitlines())


def api(path: str) -> object:
    request = urllib.request.Request("https://api.github.com" + path, headers={
        "Authorization": f"Bearer {os.environ['GITHUB_TOKEN']}", "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28", "User-Agent": "contribution-rules"})
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.load(response)


def api_pages(path: str) -> list:
    items, page = [], 1
    while True:
        batch = api(f"{path}{'&' if '?' in path else '?'}per_page=100&page={page}")
        items += batch
        if len(batch) < 100:
            return items
        page += 1


def fail(problems: list[str], github: bool = False) -> int:
    if not problems:
        return 0
    for p in problems:
        print(f"::error::{p}" if github else f"  - {p}")
    return 1


# MARK: The checks

def pre_commit() -> int:
    # Every commit, wherever it's made: a detached one or a merge being concluded is signed too.
    problems = [p for p in [signing_problem(git("config", "--get", "commit.gpgsign", check=False),
                                            git("config", "--get", "user.signingkey", check=False),
                                            git("config", "--get", "gpg.format", check=False))] if p]
    branch = git("symbolic-ref", "--short", "-q", "HEAD", check=False)
    if branch and not os.path.exists(git("rev-parse", "--git-path", "MERGE_HEAD")):
        problem = branch_problem(branch, release_ok=True)
        if problem:
            problems.append(problem)
    if problems:
        print("pre-commit: the contribution rules (CONTRIBUTING.md) refuse this commit:")
    return fail(problems)


def pre_merge_commit() -> int:
    if git("symbolic-ref", "--short", "-q", "HEAD", check=False) != "main":
        return 0
    # While this hook runs git hasn't written MERGE_HEAD yet: what is merged is in GIT_REFLOG_ACTION ("merge x").
    action = os.environ.get("GIT_REFLOG_ACTION", "")
    name = action.split(" ", 1)[1] if action.startswith("merge ") else ""
    tip = git("rev-parse", "--verify", "-q", "MERGE_HEAD", check=False) \
        or (git("rev-parse", "--verify", "-q", f"{name}^{{commit}}", check=False) if name and " " not in name else "")
    if not tip:
        return 0                                  # an octopus or something unnamed: the gate still runs
    head, problems = git("rev-parse", "HEAD"), []
    if git("rev-parse", "--verify", "-q", f"refs/heads/{name}", check=False):
        problem = branch_problem(name, release_ok=True)
        if problem:
            problems.append(problem)
    commits = git("rev-list", f"{head}..{tip}").split()
    problems += [f"Commit {sha[:9]} isn't signed. Every commit is signed (CONTRIBUTING.md, Signed commits)."
                 for sha in unsigned([(sha, has_signature(sha)) for sha in commits])]
    problems += merge_problems(merges_between(head, tip), lambda p: is_ancestor(p, head))
    # Here the commit messages are the description: one of them may say "No docs needed: …".
    paths = git("diff", "--name-only", f"{git('merge-base', head, tip)}..{tip}").splitlines()
    problem = docs_problem(paths, git("log", "--format=%B", f"{head}..{tip}"))
    if problem:
        problems.append(problem)
    if problems:
        print("pre-merge-commit: the contribution rules (CONTRIBUTING.md) refuse this merge:")
    return fail(problems)


def pull_request(repo_dir: str) -> int:
    event = json.load(open(os.environ["GITHUB_EVENT_PATH"]))
    pr, repo = event["pull_request"], os.environ["GITHUB_REPOSITORY"]
    maintainer = pr.get("author_association") in MAINTAINERS
    branch, problems = pr["head"]["ref"], []

    if pr["base"]["ref"] != "main":
        problems.append(f"A pull request goes into main, not {pr['base']['ref']}.")
    problem = branch_problem(branch, release_ok=maintainer)
    if problem:
        problems.append(problem)

    head = "refs/pr/head"
    problems += merge_problems(merges_between("refs/remotes/origin/main", head, cwd=repo_dir),
                               lambda p: is_ancestor(p, "refs/remotes/origin/main", cwd=repo_dir))

    commits = api_pages(f"/repos/{repo}/pulls/{pr['number']}/commits")
    verified = [(c["sha"], bool(c["commit"].get("verification", {}).get("verified"))) for c in commits]
    problems += [f"Commit {sha[:9]} isn't signed, or GitHub can't verify its signature. Sign every commit and add "
                 "the key to your GitHub account as a signing key (CONTRIBUTING.md, Signed commits)."
                 for sha in unsigned(verified)]

    files = [(f["filename"], f.get("changes", 0)) for f in api_pages(f"/repos/{repo}/pulls/{pr['number']}/files")]
    problem = docs_problem([path for path, _ in files], pr.get("body") or "")
    if problem:
        problems.append(problem)
    reasons = approval_reasons(branch, files)
    if reasons and not maintainer:
        approved = []
        for n in referenced_issues(pr.get("body") or ""):
            try:
                issue = api(f"/repos/{repo}/issues/{n}")
            except Exception:
                continue
            if "pull_request" not in issue and any(l["name"] == APPROVED_LABEL for l in issue.get("labels", [])):
                approved.append(n)
        if not approved:
            problems.append("This change needs the maintainer's design approval before it is built, because "
                            + " and ".join(reasons) + f". Link the issue where it was approved (labelled "
                            f"\"{APPROVED_LABEL}\") in the description, for example \"Approved in #12\".")

    with open(os.environ.get("GITHUB_STEP_SUMMARY", os.devnull), "a") as summary:
        summary.write("## Contribution rules\n\n" + ("All rules are met.\n" if not problems
                      else "\n".join(f"- {p}" for p in problems) + "\n"))
    return fail(problems, github=True)


# MARK: Self-test

def self_test() -> int:
    cases = [
        (branch_problem("feat/port-scan-story", False) is None, "a typed branch"),
        (branch_problem("fix/menu-bar-dot.v2", False) is None, "dots and hyphens"),
        (branch_problem("main", True) is not None, "never main"),
        (branch_problem("Feat/Thing", False) is not None, "lowercase only"),
        (branch_problem("feature/thing", False) is not None, "feature is not a type"),
        (branch_problem("feat/", False) is not None, "a name after the type"),
        (branch_problem("feat/a--b", False) is not None, "no empty part"),
        (branch_problem("my-change", False) is not None, "a type first"),
        (branch_problem("0.28.0", True) is None and branch_problem("release/0.28.0", True) is None, "releases"),
        (branch_problem("0.28.0", False) is not None, "releases are the maintainer's"),
        (approval_reasons("fix/typo", [("README.md", 2)]) == [], "a small fix needs nothing"),
        (approval_reasons("feat/x", [("README.md", 2)]) != [], "every feature is approved first"),
        (approval_reasons("fix/x", [("src/hostwatch/Views/A.swift", 301)]) != [], "a big change"),
        (approval_reasons("docs/x", [("docs/reference/03-features.md", 20), ("docs/docs/features.html", 900)]) == [],
         "generated pages don't count"),
        (approval_reasons("fix/x", [("src/hostwatch/Collector/Agent.swift", 3)]) != [], "the root collector"),
        (approval_reasons("chore/x", [(".github/workflows/contribution-rules.yml", 1)]) != [], "the checks"),
        (referenced_issues("Approved in #12, see #7 and owner/repo#9 or a#3") == [7, 12], "issue references"),
        (merge_problems([["m1", "a", "main1"]], lambda p: p == "main1") == [], "main merged in"),
        (len(merge_problems([["m1", "a", "other"]], lambda p: p == "main1")) == 1, "another branch merged in"),
        (unsigned([("a", True), ("b", False)]) == ["b"], "unsigned commits"),
        (signing_problem("true", "/k.pub", "ssh") is None, "signing on with a key"),
        (signing_problem("", "/k.pub", "ssh") is not None, "signing off by default"),
        (signing_problem("false", "", "") is not None, "signing turned off"),
        (signing_problem("true", "", "ssh") is not None, "SSH signing without a key"),
        (signing_problem("true", "", "") is None, "GPG with its default key"),
        (docs_problem(["src/hostwatch/Views/A.swift"], "") is not None, "code without docs"),
        (docs_problem(["src/hostwatch/Views/A.swift", "CHANGELOG.md"], "") is None, "the changelog declares it"),
        (docs_problem(["src/x.swift", "docs/reference/03-features.md"], "") is None, "the reference declares it"),
        (docs_problem(["src/x.swift", "docs/adr/0030-x.md"], "") is None, "an ADR declares it"),
        (docs_problem(["src/x.swift", "docs/docs/features.html"], "") is not None, "a generated page isn't docs"),
        (docs_problem(["src/x.swift"], "No docs needed: a rename inside one file") is None, "a reason given"),
        (docs_problem(["src/x.swift"], "no docs needed:") is not None, "a reason is required"),
        (docs_problem(["tests/swift/A.swift", "scripts/test.sh"], "") is None, "tests and scripts need none"),
    ]
    failed = [name for ok, name in cases if not ok]
    for name in failed:
        print(f"check-contribution self-test failed: {name}")
    print(f"Contribution rules: {len(cases) - len(failed)} of {len(cases)} checks pass.")
    return 1 if failed else 0


if __name__ == "__main__":
    mode = sys.argv[1] if len(sys.argv) > 1 else ""
    if mode == "pre-commit":
        sys.exit(pre_commit())
    if mode == "pre-merge-commit":
        sys.exit(pre_merge_commit())
    if mode == "pr" and len(sys.argv) > 2:
        sys.exit(pull_request(sys.argv[2]))
    if mode == "self-test":
        sys.exit(self_test())
    sys.exit(__doc__)
