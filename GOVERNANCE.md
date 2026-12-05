# Governance

How Hostwatch is run: who decides what, how, and where it is written down.

## Roles

Hostwatch has one maintainer today. This file says so plainly rather than describe a committee that doesn't exist.

| Role | Who | Does |
|---|---|---|
| Maintainer | [everythings-gonna-be-alright](https://github.com/everythings-gonna-be-alright), the licensor | Sets the direction, approves designs, reviews and merges every pull request, makes releases, handles security reports. Holds the licence, the release signing keys and the repository settings. |
| Reviewer | None yet | Reviews pull requests in an area they know. Can't merge or release. |
| Contributor | Anyone who sends an issue, a report or a pull request | Builds, tests, documents and reports, under [CONTRIBUTING.md](CONTRIBUTING.md). |

## How decisions are made

Every decision has an owner and a public record. Security is the one exception: it is discussed privately until the
fix ships ([SECURITY.md](SECURITY.md)).

| Decision | How | Recorded in |
|---|---|---|
| A fix, a refactor, a test, a docs change | A pull request, reviewed and approved by the maintainer | The pull request, `CHANGELOG.md` |
| A feature, a detection, a significant change | A Proposal issue, the `approved` label, then a pull request | The issue, an ADR when it chose between alternatives |
| A promise Hostwatch makes, or anything new that leaves the Mac | An issue and an ADR before any code | `docs/adr/` |
| The licence, the editions, these rules | The maintainer, after an issue open for comment for at least 14 days | This file, `CONTRIBUTING.md`, `LICENSE` |

While Hostwatch is in active development, before 1.0, the maintainer may change the design and build features
without a proposal. The record stays public: the commits, the changelog, and an ADR for a choice between
alternatives.

A proposal isn't a promise to build it, and a pull request isn't a promise to merge it. When the answer is no, the
issue or the pull request says why.

## Response times

Targets, not guarantees: one person answers.

| Event | Target |
|---|---|
| A security report | A reply in 3 days, then as [SECURITY.md](SECURITY.md) says |
| An issue | A reply in 7 days |
| A pull request | A review in 30 days |
| A proposal | A decision in 30 days |

## Releases

Only the maintainer releases, because a release is signed with the maintainer's Developer ID. Every release:

- passes the full test run on the merged result
- is notarized by Apple and published with a SHA-256 checksum
- has a signed tag and a section in `CHANGELOG.md`

Versions are `MAJOR.MINOR.PATCH`. Before 1.0, a minor version brings features and a patch version only fixes. Only
the latest release gets security fixes.

## Becoming a reviewer or a maintainer

Trust is earned by steady, careful work: several merged pull requests over a few months, good reviews of other
people's changes, and the project's promises kept. The maintainer invites. A new reviewer gets review rights first,
merge rights later. The release signing keys stay with the licensor.

## If the maintainer is gone

Hostwatch runs entirely on your Mac. If the project stops, your copy keeps working, and threat lists keep coming from
their own publishers. The source stays public under the [licence](LICENSE).

## Changing this file

By a pull request that stays open for comment for at least 14 days. Fixes to wording need no wait.

## Conduct

Everyone in the project follows the [code of conduct](CODE_OF_CONDUCT.md).
