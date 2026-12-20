# Upstream watch (stay current with OpenClaw)

Tin Lobster is a **host shell under OpenClaw**. OpenClaw moves faster than our
release cadence. This note is how we avoid shipping a polished shell that
installs yesterday’s Node/npm/security contract.

## What we track

| Signal | Where | Why it matters |
|--------|--------|----------------|
| Node engines / recommended runtime | [Node.js](https://docs.openclaw.ai/install/node), [Install](https://docs.openclaw.ai/install), GitHub `node-version.mjs` | Admission floors + **security recommended** floors + NodeSource line |
| npm / pnpm / bun install flags | Install docs | `--allow-scripts=openclaw`, lifecycle script policy |
| First-run command | [Onboarding](https://docs.openclaw.ai/start/onboarding), getting started | Still `openclaw onboard` / `--install-daemon` classic? Quick start changed? |
| Control UI / dashboard | [Control UI](https://docs.openclaw.ai/web/control-ui), getting started | Still `openclaw dashboard` for first chat? |
| Update path | [Updating](https://docs.openclaw.ai/install/updating) | Prefer `openclaw update` vs manual npm |
| Doctor / migrations | CLI doctor docs, release notes | `doctor --fix`, breaking route migrations |
| Security baseline | [Security](https://docs.openclaw.ai/gateway/security), exposure runbook | doctor, `security audit`, DM/pairing, sandbox, masked secrets |
| Memory / embeddings | [Memory search](https://docs.openclaw.ai/concepts/memory-search), [llama.cpp](https://docs.openclaw.ai/plugins/llama-cpp) | Chat provider ≠ embeddings; local managed path |
| Cloud sessions (optional) | [Cloud sessions](https://docs.openclaw.ai/gateway/cloud-sessions) | Docs ceiling only; not bootstrap |
| Backup CLI | Backup / updating docs | `backup create --verify`, pre-update backups |
| Release version | npm `openclaw`, GitHub releases / docs releases hub | Workshop pin vs latest; OpenClaw 2.x line (e.g. 2026.12.x) |

## Cadence

| When | Who | What |
|------|-----|------|
| **Before every public RC / go-live** | Maintainer or agent | Full checklist below |
| **Monthly** (or before a meetup) | Maintainer or agent | Quick drift scan |
| **When OpenClaw announces a breaking install/security change** | Whoever sees it | Open a Tin Lobster issue the same day |

Do **not** wait for a user to hit a bootstrap failure in a workshop.

## Full pre-release checklist

Run from a clean checkout of Tin Lobster `main` (git host primary):

1. Read OpenClaw:
   - https://docs.openclaw.ai/
   - https://docs.openclaw.ai/install
   - https://docs.openclaw.ai/start/getting-started
   - https://docs.openclaw.ai/install/updating
   - https://docs.openclaw.ai/gateway/security
   - https://docs.openclaw.ai/gateway/security/exposure-runbook
   - latest release notes + https://docs.openclaw.ai/install/node (security floors)
   - https://docs.openclaw.ai/concepts/memory-search (embeddings)
2. Spot-check GitHub `openclaw/openclaw`:
   - `package.json` `version` + `engines`
   - `node-version.mjs` floors
   - README install snippet
3. Compare against Tin Lobster:
   - `bootstrap-tin-lobster.sh` Node install + OpenClaw npm install
   - `docs/user-manual.md` first-run path + memory note
   - `docs/admin-guide.md` update + exposure + alignment table
   - `scripts/first-run-checklist.sh`
   - `README.md` / `SECURITY.md` claims
4. Open a git host issue for any drift (one issue; branch from fresh main).
5. Smoke on a disposable Ubuntu 24.04 VM when install path changed:
   bootstrap → onboard → `doctor` → `security audit` → dashboard message →
   `memory status` → backup.

## Quick monthly scan (10–15 min)

```bash
# Published package signal
npm view openclaw version engines

# Local docs touchpoints (from tin-lobster checkout)
grep -nE 'Node\\.js|allow-scripts|openclaw update|security audit|24\\.16|24\\.24|26\\.15|onboard --install-daemon' \
  bootstrap-tin-lobster.sh docs/user-manual.md docs/admin-guide.md \
  scripts/first-run-checklist.sh README.md SECURITY.md
```

Then open the five OpenClaw URLs above and ask only:

1. Did the **install one-liner** change?
2. Did the **Node admission floor** change (24.16 / 26.1)?
3. Did the **Node security recommended floors** change (24.24 / 26.15.1)?
4. Did the **update** command change?
5. Did the **security ritual** change (`security audit`, pairing, exposure)?
6. Did **onboard** still install the daemon the same way (classic vs Quick start)?
7. Did **memory/embeddings** defaults or local setup change?
8. Did **Control UI / dashboard** first-chat path change?

If any answer is yes → git host issue → small PR. No drive-by rewrites.

## Product rules that reduce thrash

1. **git host is source of truth**; GitHub is a clean publish export after Mike approves.
2. Tin Lobster configures the **host**, not OpenClaw channel/model secrets.
3. Prefer linking official OpenClaw docs over copying long upstream prose.
4. Teach **OpenClaw’s own** doctor/audit/update tools; host scripts stay complementary.
5. For workshops, document whether class day uses **latest** or a **pinned** OpenClaw version.

## Optional automation later

Nice-to-haves (not required for v0.1):

- Cron/heartbeat note: “run upstream-watch quick scan”
- CI job that fails if bootstrap Node gate drifts from a pinned `engines` snapshot
- Release script that dumps `npm view openclaw version engines` into the RC notes

Until then, this document + a git host issue is enough.

## Related

- [Design guide](../design-guide.md)
- [Admin guide](../admin-guide.md)
- [Testing matrix](testing.md)
- OpenClaw docs: https://docs.openclaw.ai/
