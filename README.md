# majidev-security-workflows

Central reusable GitHub Actions workflows for the majidev repos (fe, services, demo).

| File | Purpose |
|---|---|
| `.github/workflows/reusable-secret-scan.yml` | Secret scan of (1) every commit on every branch and pull request — TruffleHog + Gitleaks, and (2) each Docker image the caller lists — built locally, scanned with TruffleHog + Trivy, deleted. One combined findings list per run. |
| `templates/secret-scan-*.yml` | Thin callers to copy into each repo (see *Caller templates*). A caller owns the schedule, the manual trigger, the image list and the credentials. |

## How it works

### How other repos use it

Each project repo holds one small caller file. It owns *when* the scan runs and *what* to scan; this repo owns *how*. Credentials are read from each caller repo's own secrets.

```mermaid
flowchart LR
  subgraph org["Account: Majid-Ali-Watto"]
    S[("Repo secrets (in each caller)<br/>SMTP_*, ALERT_RECIPIENTS,<br/>SLACK_WEBHOOK_URL")]
    V[("Repo variable<br/>SECURITY_SCAN_NOTIFY")]
    C["majidev-security-workflows<br/>reusable-secret-scan.yml"]
  end
  subgraph repos["Each project repo: fe, services, demo, ..."]
    F["full-secret-scan.yml (caller)<br/>cron + manual trigger<br/>images list, notify channel"]
  end
  F -- "uses: ...@main<br/>with: notify, images, scan_images,<br/>max_parallel_images, only_verified" --> C
  S -. "secrets: inherit<br/>(a repo secret of the same name overrides)" .-> F
  V -. "default channel" .-> F
  C --> R["GitHub-hosted runner<br/>ubuntu-latest"]
  R --> A["Email and/or Slack alert<br/>+ run summary"]
```

| Owned by the repo's caller | Owned by this central workflow |
|---|---|
| Schedule (cron) and manual trigger | Checkout, scanners, and their flags |
| `images` list, `scan_images`, `max_parallel_images`, `notify`, `only_verified` | Building, scanning and deleting images |
| Optional own SMTP / Slack secrets | Building one findings list, alert, cleanup |

### What happens in one run

```mermaid
flowchart TD
  T["Trigger in the caller repo<br/>Monthly cron or manual run"] --> V1["Validate inputs<br/>notify, images"]
  V1 --> P["Install and check scanners"]
  P --> CO["Checkout full history<br/>every branch"]
  CO --> H["Scan git history<br/>TruffleHog + Gitleaks<br/>(run in parallel)"]
  H --> Q{"scan_images on<br/>and images listed?"}
  Q -- no --> RP
  Q -- yes --> L
  subgraph L["Images: up to max_parallel_images at once<br/>(one image shown)"]
    B["docker buildx build --load<br/>no push, no login"] --> I1["TruffleHog docker scan<br/>+ Trivy secret scan<br/>(run in parallel)"] --> D["docker image rm"]
  end
  L --> RP["Report: collect ALL results<br/>from every tool and target"]
  RP --> Z{"findings or errors?"}
  Z -- no --> OK["Pass, no alert"]
  Z -- yes --> AL["Send ONE alert: email, Slack or both<br/>+ run summary, then fail the job"]
  OK --> CL["Cleanup, always runs<br/>remove images, delete scan reports"]
  AL --> CL
```

A scanner that crashes or an image that fails to build does not stop the run: it is recorded, the remaining targets are still scanned, and it appears under *Scan errors* in the alert.

## One-time setup

1. **Host this as its own repo** under `Majid-Ali-Watto`. If it is private: Settings → Actions → General → Access → *Accessible from repositories owned by the user*. If it is public, nothing to set.
2. **Runner:** nothing to set up. The workflow runs on GitHub-hosted `ubuntu-latest`, which already has `docker` (buildx), `python3` and `flock`. An "Install scanners" step downloads `gitleaks`, `trufflehog` and (only when `images` is used) `trivy`, each pinned to a version and SHA-256. To upgrade one, bump its version and hash in that step.
3. **Secrets** in each caller repo (Settings → Secrets and variables → Actions). A personal account has no account-level secrets, so add them to every repo that runs the scan:
   - Email: `SMTP_SERVER`, `SMTP_PORT`, `ALERT_RECIPIENTS`; `SMTP_USERNAME` / `SMTP_PASSWORD` only if the relay needs auth.
   - Slack: `SLACK_WEBHOOK_URL` (incoming webhook).
4. **Optional repo variable** `SECURITY_SCAN_NOTIFY` = `email` | `slack` | `both` | `none` — the central default channel for scheduled runs (falls back to `email`).
5. In each repo copy the matching template from `templates/` to `.github/workflows/full-secret-scan.yml` (the owner is already `Majid-Ali-Watto`).

## Caller templates

Pick one per repo; every file is a complete, ready-to-copy workflow.

| Template | Use for |
|---|---|
| `secret-scan-fe.yml` | Frontend repo, or a demo frontend repo. History + `frontend` image. 1st of the month, 22:00 UTC. |
| `secret-scan-services.yml` | Backend repo, or a demo backend repo. History + the 5 service images. 1st of the month, 22:15 UTC. |
| `secret-scan-fe-and-services.yml` | One repo that holds both. History + frontend + all service images. 1st of the month, 22:30 UTC. |
| `secret-scan-history-only.yml` | Repos without a Dockerfile. History only; the runner needs no docker/trivy. 1st of the month, 22:45 UTC. |
| `secret-scan-manual-only.yml` | No schedule: run from the Actions tab only. |
| `secret-scan-own-credentials.yml` | The repo supplies its own SMTP / recipients / Slack webhook via its own secrets. |
| `secret-scan-explicit-all-values.yml` | Every input and all six secrets passed explicitly by the repo; no central default and no `inherit`. |
| `secret-scan-all-options.yml` | Reference with every option (`notify`, `images`, `scan_images`, `max_parallel_images`, `only_verified`) in one file. |

Stagger the cron minute per repo so runs don't all start at once.

## Per-repo control

| Want | Do |
|---|---|
| Different schedule | Edit the `cron` in the repo's caller (templates default to the 1st of the month, 22:00-22:45 UTC). |
| Manual only | Delete the `schedule` block. |
| Manual run | Actions → Full Secret Scan → Run workflow (choose `notify`). |
| Different channel for one repo | Set repo variable `SECURITY_SCAN_NOTIFY`, or edit `notify:` in the caller. |
| Own SMTP / Slack values | Use `secret-scan-own-credentials.yml` to map differently named repo secrets. |
| Different images | Edit the `images` list (name, optional `dockerfile` and `context`); delete it for history only. |
| Image build concurrency | `max_parallel_images` (1-8, default 2). Use 1 for heavy builds (Angular, .NET, Odoo), more for light ones. |
| Skip image scanning | `scan_images: false` in the caller: no image is built or scanned and docker/trivy aren't needed, but the `images` list stays for later. Default is `true`. Also a checkbox on manual runs in `secret-scan-all-options.yml`. |
| Only live credentials from TruffleHog | `only_verified: true` (see `secret-scan-all-options.yml`). |

## What gets scanned and what the run does

| Target | How | Reported as |
|---|---|---|
| Code | All commits on all remote branches and pull requests | `[history] trufflehog / gitleaks: rule - file:line @ commit` |
| Each image in `images` | `docker buildx build --load` from the repo's Dockerfile, then `trufflehog docker` + `trivy image --scanners secret` on every layer | `[image <name>] tool: rule - file (layer)` |
| FE output folder | Scanned through the FE image (its runtime stage contains `.output`), not by running `npm run build` on the runner | same as image |

- **Parallelism:** all inside the one job, so there is still one combined report. TruffleHog and Gitleaks run together on the history; up to `max_parallel_images` (default 2) images are built and scanned at once, and each image's TruffleHog and Trivy run together. Trivy goes through `/tmp/trivy-scan.lock` because its cache can't be opened by two processes at once. Each image's log is printed as one block when it finishes.
- It never stops at the first finding. Every tool runs on every target, then one list goes to email/Slack plus the run summary. By default findings do **not** fail the job (it stays green with a warning annotation, since the alert is the notification); set `fail_on_findings: true` in the caller to fail on findings too. A tool that crashes or an image that fails to build is listed under *Scan errors* (that target was not fully scanned) and always fails the run, as does an alert that could not be delivered.
- **Email attachment:** each alert email carries `secret-scan-report-<owner>_<repo>-<run>.html`, a self-contained report of ALL findings (the email body is capped at 100) with a clickable link to each file and line at its commit. Slack alerts have no attachment (webhooks can't send files); they use the links in the message.
- Secret values are never in the list, logs or alerts. TruffleHog's raw JSON (which contains them) is deleted at the end of the run.
- `only_verified: true` limits TruffleHog to credentials it confirmed are live (less noise). Default is everything it matches.

## Execution safety

- Triggers: `schedule` and `workflow_dispatch` only, so only default-branch code is built. **Do not call this from `pull_request` / `pull_request_target`**: it builds the repo's Dockerfiles (`npm ci`, `pip install`, build scripts) on the runner.
- No `docker push`, no `docker login`, no registry credentials, no build args or secrets, no deploy, token is `contents: read`. Base images are pulled anonymously (node, python are public).
- Build cache: the CI's local buildx cache dir is not used, so a scan can't poison a deploy build. The daemon's own BuildKit cache is left alone (it is shared with CI; pruning it would slow their builds).
- Images are tagged `majidev-secret-scan/<name>:<run>-<attempt>` and labelled per run. Each is removed right after its scan, and a final `always()` step (runs on failure and cancellation too) removes anything left by that label, so a parallel scan of another repo on the same runner is never touched.
- `images` comes from the caller and reaches a docker command line, so names and paths are validated (no `..`, absolute paths, leading `-`, duplicates).

## Notes

- GitHub only reads `schedule` from the workflow in the repo itself, so the cron cannot live here. The template carries the monthly default; each repo owns its copy.
- Scheduled runs fire only from the repo's default branch.
- SMTP credentials are only sent over TLS (implicit on 465, STARTTLS otherwise); the step refuses otherwise. Slack/email failures never hide a scan failure — the job is already red.
- Alerts list up to 100 findings; the run summary holds up to 1000.
- **Ignoring reviewed false positives:** put them in files at the repo root (a file is read from the default branch).
  - Gitleaks runs its default rules plus shared password rules and placeholder allowlists, all in `reusable-secret-scan.yml`. Fix a false positive that can hit several repos there. A `.gitleaks.toml` in a repo replaces them.
  - `.gitleaksignore` (Gitleaks): one fingerprint per line, `<full commit sha>:<file>:<rule>:<line>`; the fingerprint is in Gitleaks' own report.
  - `.trufflehogignore` (TruffleHog, git history): one path regex per line; `#` comments and blank lines are fine. Unverified matches in these files are dropped; a credential TruffleHog confirms is live is still reported. Prefer exact paths (`^docs/hosts\.md$`) over whole folders.
  - `.trufflehogignore-images` (TruffleHog, images): one glob per line (`/usr/lib/**`, `/app/node_modules/**`), matched against paths inside the image, `#` comments allowed. Globs, not regexes, and they cannot contain a comma.
  - Callers must use a version of this workflow that has these files.
- **Run log and summary:** they can be public (and every finding links to the flagged file at its commit), so they show counts only, in every repo. The full list goes only to the email (attachment) or Slack alert. With `notify: none`, nothing lists the findings.
