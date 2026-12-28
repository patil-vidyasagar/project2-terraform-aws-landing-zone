# What I'd do at 10x

This project is a single-account sandbox running on a local emulator. At 10x — a real company, dozens of accounts, multiple teams — almost nothing here scales as-is. This doc separates what stays from what changes.

---

## What stays the same

- **SCP guardrails as code.** The four policies (deny root, region lock, deny public S3, require tags) are exactly the kind of baseline any org wants. Only the attachment matrix changes.
- **Account baseline via a reusable module.** CloudTrail + Config + log bucket per account, parameterised by `account_name` / `account_id`.
- **GitHub OIDC federation.** No long-lived AWS keys is table stakes; the shape of the trust policy (aud + sub claims) is already production-grade.
- **Policy-as-code in CI.** `fmt` / `validate` / TFLint / Checkov on every PR before merge.

---

## What changes at 10x

### 1. State: local `.tfstate` → remote backend per layer

Local state cannot survive multiple operators or CI plans. At 10x:

- One **S3 bucket per environment** for state (versioned, SSE-KMS, blocked public), plus a **DynamoDB table** for locking — or S3 native locking on Terraform ≥ 1.10.
- State buckets live in a dedicated **bootstrap account** that Terraform itself creates (chicken-and-egg: bootstrap is applied once with local state, then handed off).
- Separate state files per blast radius: `org/`, `account-baseline/<account>/`, `iam-oidc/`. A bad plan on one account cannot corrupt the org root.
- `terraform_remote_state` or SSM Parameter Store for cross-layer outputs — never hard-coded account IDs.

### 2. Account vending machine

At 10x nobody creates accounts by hand. A vending pipeline (Terraform + `aws_organizations_account` + `accountfactory`-style module) does:

1. `aws_organizations_account` under the requested OU
2. Cross-account IAM role for the pipeline
3. Run `account-baseline` against the new account
4. Attach the OU's SCPs automatically
5. Write the account ID + ARNs into SSM Parameter Store

The vending code is a small PR-reviewed repo; account creation becomes a ticket, not a meeting.

### 3. Logging and audit: centralised, org-wide

- **Organization trail** (`is_organization_trail = true`) in the management account, writing to a `log-archive` account. Member accounts cannot disable it.
- **Log archive bucket** in its own account, with a bucket policy that allows the org trail and denies every other principal, KMS CMK with a key policy scoped to CloudTrail.
- **AWS Config** aggregated to a central `config-aggregator` in the Security account; conformance packs per OU (e.g. CIS on Prod, lighter set on Sandbox).
- **GuardDuty** delegated administrator in the Security account; findings routed to Security Hub and a SIEM (Splunk/Sentinel) via EventBridge → Firehose.
- **Retention**: S3 Object Lock (compliance mode) on the log archive; lifecycle to Glacier after 90 days.

### 4. IAM OIDC: fine-grained, per-environment, per-repo

At 10x the single OIDC provider stays, but the role matrix expands:

- **Per-env roles** with `sub` claims narrowed to `environment:prod`, `environment:staging`, etc. (already the shape here).
- **Per-repo roles** if multiple repos deploy to the same account — the `sub` claim includes `repo:<owner>/<repo>:...`, so one role per repo per env.
- **Permissions boundaries** on every deploy role, so a compromised role cannot escalate to admin.
- **Session duration** capped (1h for deploy, 15m for read-only) and `max_session_duration` reviewed by policy-as-code.
- **Audit**: every AssumeRoleWithWebIdentity lands in CloudTrail; alert on unexpected `repo:` claims.

### 5. Policy-as-code gates, not soft-fail

CI here runs Checkov with `--soft-fail` so findings are visible without blocking. At 10x:

- **Hard-fail** on a curated Checkov/TFLint ruleset; the allowlist is a reviewed file with expiry dates, not a blanket ignore.
- **OPA / Conftest** on `terraform plan -json` — encode org rules ("no public S3 unless tagged `DataClassification=public`", "no `*` in IAM actions", "prod changes require `environment:prod` subject"). This catches things static scanners miss because it operates on the actual planned diff.
- **Infracost** comment on every PR — cost delta visible before merge, blocking above a threshold.
- **`terraform plan` saved as an artifact** and applied in a separate job so a PR cannot race the plan.
- **Policy drift**: scheduled `terraform plan` on main per account; any diff opens a ticket.

### 6. Blast-radius controls

- **Separate AWS accounts per environment per team** — Sandbox/Dev/Staging/Prod/Security OUs here are the skeleton; at 10x there are 50–500 accounts, each with its own OU-level SCPs.
- **OU nesting** for exceptions (e.g. `Prod/PCI`, `Sandbox/Experiments`) rather than per-account SCP attachments.
- **SCPs attached to OUs, not accounts**, so a new account inherits the guardrails the moment it lands.
- **Break-glass role** documented, MFA-enforced, CloudTrail-alarmed, time-bounded.

### 7. Change management and runbooks

- Every Terraform module has an **owner** and a **CODEOWNERS** entry; module registry (private) with semver tags so consumers pin versions.
- **`terraform-docs`** generated and checked in CI — module READMEs stay in sync with variables/outputs.
- **Runbooks** for: revoking a leaked OIDC trust, rotating KMS keys on the log archive, disabling a compromised deploy role, emergency SCP override.
- **Post-incident**: every security event produces a policy-as-code rule, not a wiki page.

### 8. Observability of the landing zone itself

- CloudWatch alarms on: `Organizations` API errors, Config delivery failures, CloudTrail `StopLogging`, GuardDuty high-severity findings, root user activity.
- **Config conformance packs** as the single source of truth for "is this account compliant"; dashboards per OU.
- **Terraform state freshness** monitored — if a plan hasn't run in N days, alert.

---

## What I'd do first if I joined a team with none of this

1. Bootstrap account + remote state (S3 + DynamoDB lock) — everything else depends on it.
2. Org trail + log archive account — audit before anything else.
3. OIDC provider + one deploy role per env — stop issuing static keys.
4. A minimal SCP set: deny root, region lock, deny public S3. Add `require-tags` once teams are ready for it.
5. CI: fmt/validate/TFLint hard-fail; Checkov soft-fail for one month, then flip to hard-fail on a curated ruleset.

The order matters: audit and state first, guardrails second, convenience third.

---

## What this project deliberately does not do

- No real AWS account, no real spend. Every result here is from fakecloud.
- No remote backend, no multi-operator locking.
- No Account Factory / vending pipeline.
- No KMS CMKs (log bucket uses SSE-S3 AES256, not SSE-KMS).
- GuardDuty and Security Hub are code-only behind a toggle; fakecloud does not implement them.
- Checkov runs soft-fail in CI; findings are visible but do not block merges.