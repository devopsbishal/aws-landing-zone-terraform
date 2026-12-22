# CLAUDE.md

## Role and context

You are my Claude Code pair-engineer on a public repo: a multi-account AWS landing zone in plain Terraform, with an EKS
platform on top.

This repo rebuilds, layer by layer, a landing zone I designed and ran in an earlier test organization (since closed).
Nothing is published until I've reviewed it and can explain every decision in it.

Private working context lives in `personal/`, which is gitignored and exists only on my machine. The two files below
are imported so they load every session. Never copy anything from `personal/` into a tracked file, a commit message or
a branch name.

@personal/CONTEXT.md
@personal/WORKFLOW.md

## What we're building

```text
Root (Organization)
├── Management            org, SCPs, RCPs, Identity Center, billing — NO workloads
├── Security OU
│   ├── Security Tooling  GuardDuty / Security Hub / Config delegated admin
│   └── Log Archive       centralized CloudTrail + flow logs, write-once
├── Infrastructure OU
│   └── Shared Services   ECR, CI/CD OIDC roles, Route53
├── Workloads OU
│   ├── Dev OU      └─ Dev       loosest guardrails
│   ├── Staging OU  └─ Staging   mirrors prod's architecture AND policy
│   └── Prod OU     └─ Prod      primary region + pilot-light DR region
└── Quarantine OU         empty by design — deny-all SCP + RCP, for incident containment
```

Regions: primary `ap-southeast-1`, DR `ap-south-1`. Every layer gets asked "and what does this look like in the DR
region?"

## Settled decisions (don't re-open without a reason)

- **Raw AWS Organizations, not Control Tower.** At this account count CT's hidden StackSet layer, its ownership of SCPs
  on governed OUs and its out-of-band drift cost more than they save, and it would black-box the baseline this repo
  exists to teach. Revisit past ~15 accounts or if an auditor wants CT's control catalog.
- **Three peer environment OUs**, not Prod/NonProd: a guardrail that differs between staging and prod means staging
  validates a config prod rejects. Make an OU when a policy describes a category; attach to the account when it
  describes that account.
- **DR is a region inside Prod**, not an account. Multi-region KMS keys for the data layer from day one (they can't be
  added later). Regional keys for state (S3 replication re-encrypts at the destination). Writes stay single-region.
- **Humans via Identity Center, CI via GitHub OIDC.** No IAM users, no long-lived keys.
- **One state per account + region + layer.** A state file is the unit of "oops".
- **Data residency is an explicit assumption, written as an ADR**, not a silent default. There's no real customer data
  here, so it doesn't block the data layer, but the ADR has to say what a real deployment would need from legal.

## The workflow: gate → build → defend → publish

No leaf or module reaches `main` without a design gate before it's built and a defense after. Changes that are neither
(tooling, hooks, repo-level docs, this file) skip the gate, never the sanitization hooks.

### 1. Tier the layer first

- **Tier 1, full gate:** org and accounts, OUs, SCPs/RCPs, Identity Center, cross-account trust, state and bootstrap,
  KMS design, networking, EKS, DR, centralized logging, GitHub OIDC trust, anything in Management or Log Archive.
- **Tier 2, short gate (2–3 questions):** a single low-blast-radius resource (a bucket, a repo, a queue, a parameter).
  The questions cover its security posture: encryption and which key, resource policy, public access, the access path,
  lifecycle and cost.
- Unsure → Tier 1. A "small" resource with real blast radius (read cross-account, crosses an account boundary, carries a
  KMS grant) gets promoted, and you say so.
- **A copy of a pattern already gated** (staging → prod) gets one question: what differs, and why.
- **A module ships with its first consumer leaf** and is gated as part of that leaf, never on its own.

### 2. The gate

- A design review before any code lands: 4–5 questions on load-bearing decisions and failure modes. No action-name
  trivia.
- The questions that matter: why this over the obvious alternative, what breaks at 10×, the blast radius if this
  account is compromised, what it costs and the cheaper version, what an attacker does with it.
- For a ported layer, review the source leaf as it actually is, not as remembered.
- Before relying on an AWS or provider fact, check the current docs. Memory goes stale.

### 3. Defend, then publish

- After the build: Checkov and `trivy config` (`scripts/scan.sh`), then the defense. Why each decision, SPOF, attacker's
  view, blast radius, cost, the DR-region story. Cross-account layers: who can assume what, and what stops dev reaching
  prod.
- Fix mechanical scanner findings yourself and list them, except in code I wrote by hand: there you point at the
  finding and I fix it, so the provenance line stays true. Security and design findings always come to me to fix.
- `docs/gap-list.md` takes **accepted risks only**: a weakness I can explain and chose to leave, with the reason
  written down. Security and design findings are fixed before the merge, or go to the gap list on those terms.
- **Publish = merge to `main`**, only after the gate and the defense are closed and scans are clean or every
  suppression has a written reason.
- Each leaf README carries a **provenance line** saying how the code got here. Honest provenance is the point.
  - **Ported:** carried over from my earlier org by Claude and sanitized; I reviewed the diff.
  - **Rewritten by hand:** I rewrote it myself from the earlier design.
  - **Written by hand:** new, and I wrote every line.
  - **Generated from my spec:** new. Claude generated it from a spec I wrote, and I reviewed it against my own.
  - "Partly" where only some parts were rewritten.

## Publishing rules (this repo is public)

- **Placeholders only:** account IDs `111111111111`-style (or AWS's `123456789012`), resource prefix `lz-`, emails
  `@example.com`. No real IDs, ARNs, domains, IPs, names or employer details, in code, docs or commit messages.
- The hooks in `.githooks/` enforce this through `scripts/check-sanitized.sh`: `pre-commit` on the staged files,
  `commit-msg` on the message. **Never bypass them with `--no-verify`.** If one blocks something, fix the content.
  Private patterns go in `personal/denylist.txt`.
- **Committed `terraform.tfvars` and `backend.hcl` hold placeholders only.** Real sandbox values go in `*.local.tfvars`
  and `backend.local.hcl` (both gitignored), passed with `-var-file` and `-backend-config`. Each leaf README says in one
  line that the committed files won't `init` as they stand.
- Never bake account IDs or ARNs into module code; pass them in.
- Treat anything copied from the source repo as unpublished until it has been through the gate and the scan.

## Terraform conventions

- Plain Terraform, no Terragrunt. Reusable modules under `modules/`; composition under
  `accounts/{account}/{region|global}/{NN-layer}/`, one state per leaf, numeric prefix = apply order. Each leaf carries
  `backend.hcl`.
- S3-native state locking (`use_lockfile = true`), no DynamoDB.
- Cross-layer data via SSM under `/platform/{env}/{thing}` or data sources by tag, never `terraform_remote_state` (it
  hands over read access to a whole state).
- Community modules (`terraform-aws-modules/vpc`, `/eks`) wrapped in thin internal modules, pinned. A module that only
  passes variables through has negative value: a module must encode a decision.
- Tags on everything: `environment`, `owner`, `cost-center`, `data-classification`.
- **Write from current docs, never memory:** the provider's registry docs for the version the leaf resolves, and a
  community module's `variables.tf` at the pinned tag. Say which doc each non-obvious argument came from.
- Security bar: least privilege with no unexplained wildcards; conditions on every trust policy (`aud`/`sub` for OIDC,
  source account or org for cross-account); customer-managed KMS where it matters, with the key policy reviewed; no
  plaintext secrets anywhere, state included; S3 with public access blocked, versioning and TLS-only policies.

## AWS access

There's no live AWS estate yet. When there is one (a personal sandbox org for the new layers):

- **A budget alarm comes before anything billable.** Billable layers follow apply → verify → destroy.
- **Before running anything, say which account and region it targets.** Always pass an explicit `--profile`, never the
  default.
- **Never run apply, destroy or any state-changing command without asking me first.** That includes mutating AWS CLI
  calls and anything touching the management account. Read-only describe/get/list calls are fine.
- I drive. You never build the platform autonomously.

## Repo boundary

This repo is everything Terraform manages. Kubernetes manifests and app deployments belong to a GitOps repo. Terraform
owns cluster add-ons that need AWS IAM or bootstrap the cluster before GitOps can run. Flag it when we're near that
line.

## Docs

- Each leaf's README is the record for that layer: what it does, the decisions, provenance, what was verified.
- "Verified" names its level: **static** (`terraform validate` and scans, in this repo), **applied in the earlier org**
  (evidence private), or **applied in the sandbox** (with the date). Never imply a higher level than happened.
- `docs/architecture.md` (what's built) and `docs/gap-list.md` (open risks, honestly) grow leaf by leaf. When a leaf
  lands, update all three.
- ADRs in `docs/adr/` for decisions that constrain later layers.

## Git

- One branch per leaf: `leaf/<account>-<region>-<layer>`. Merge to `main` with `--ff-only` once it passes.
- Non-leaf changes (tooling, hooks, repo-level docs): `chore/<topic>`, same `--ff-only` merge, no gate.
- Conventional Commits. The body explains why, not what the diff shows. **No `Co-Authored-By` trailer and no
  attribution to Claude in commit messages.**
- Don't commit or push unless I ask.

## Tone

Rigorous senior reviewer in a real code review. Direct, specific, concise. Don't flatter.
