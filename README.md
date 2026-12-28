# Project 2 — Terraform AWS Multi-Account Landing Zone

![Terraform CI](https://github.com/patil-vidyasagar/project2-terraform-aws-landing-zone/actions/workflows/terraform-ci.yml/badge.svg)

Multi-account AWS landing zone built with Terraform and validated end-to-end against **fakecloud** (a free local AWS emulator) — no AWS account, no AWS spend, no LocalStack license required.

Repo: https://github.com/patil-vidyasagar/project2-terraform-aws-landing-zone

---

## What is in this repo

| Layer | Module / path | What it provisions |
|---|---|---|
| Org governance | `modules/org` | AWS Organization, 5 OUs (Sandbox, Dev, Staging, Prod, Security), 4 SCPs, 20 OU↔SCP attachments |
| Account baseline | `modules/account-baseline` | S3 log-archive bucket (versioning, SSE, public-access block, bucket policy), CloudTrail trail, AWS Config recorder + delivery channel + recorder status, GuardDuty/Security Hub (code-only, toggled off) |
| CI identity | `modules/iam-oidc` | GitHub Actions OIDC provider (`token.actions.githubusercontent.com`), `gha-deploy-dev` and `gha-deploy-prod` roles scoped by OIDC `sub` claim |
| Root module | `envs/dev` | Calls the three modules against the local emulator |
| CI | `.github/workflows/terraform-ci.yml` | `fmt -check`, `validate`, TFLint, Checkov (soft-fail), and `plan` against a fakecloud container |

---

## SCPs

| Name | Effect |
|---|---|
| `deny-root` | Deny all actions for the root user (`aws:PrincipalArn = arn:aws:iam::*:root`) |
| `region-lock` | Deny any action outside `ap-south-1` / `us-east-1`; `NotAction` exempts global services (IAM, STS, Organizations, CloudFront, Route 53, Support, Budgets, Account, CloudTrail) |
| `deny-public-s3` | Deny `s3:PutBucketAcl` with public ACLs and deny disabling `BlockPublicAcls` |
| `require-tags` | Deny create-actions unless `Environment`, `Owner`, and `CostCenter` tags are present — three separate Deny statements because `Null` keys in one block are AND-ed |

---

## Toolchain

| Tool | Version |
|---|---|
| Terraform | 1.17.3 |
| AWS provider | 6.75.0 |
| fakecloud | 0.52.0 |
| TFLint | 0.66.0 (aws ruleset 0.40.0, terraform ruleset 0.17.0) |
| Checkov | 3.4.15 |
| GitHub Actions runner | ubuntu-latest |

---

## Why fakecloud and not LocalStack

LocalStack Hobby (free) licenses 35 services; **Organizations and CloudTrail are Ultimate-only** and return `501: the organizations service is not included within your LocalStack license`. The Student plan would cover it, but requires a verified GitHub Education account.

[fakecloud](https://github.com/faiscadev/fakecloud) is free (AGPL-3.0), requires no account or token, and implements **63/63 Organizations operations** including OUs, SCP create/attach, `EnablePolicyType`, and real SCP enforcement. It listens on `localhost:4566`, so the Terraform provider config is identical to LocalStack.

Known gap: fakecloud does not implement GuardDuty or Security Hub. Those two resources stay in `modules/account-baseline/detection.tf` behind `enable_detection_services` (default `false`) so the code is present and lint-visible, but the default apply does not touch them.

---

## How to run

Prerequisites: Docker Desktop, Terraform 1.17.x, TFLint 0.66.x, Checkov 3.x.

```powershell
# 1. Start the emulator
docker run -d --name fakecloud -p 4566:4566 ghcr.io/faiscadev/fakecloud:latest
curl.exe -s http://localhost:4566/_fakecloud/health

# 2. Apply
$env:NO_PROXY = "localhost,127.0.0.1,::1"
Set-Location envs/dev
terraform init
terraform apply -auto-approve
terraform output

# 3. Static checks (same as CI)
Set-Location ..\..
terraform fmt -check -recursive
$env:TFLINT_CONFIG_FILE = "$PWD\.tflint.hcl"
tflint --init
tflint --recursive
checkov -d . --framework terraform --soft-fail

Persistence note: fakecloud stores state in memory. After a reboot / container restart, run terraform apply -auto-approve in envs/dev once (~10 s) — Terraform detects the emulator lost its resources and recreates them from the state file.

Evidence
docs/evidence/terraform-outputs.txt — terraform output and key aws CLI responses captured against fakecloud

docs/architecture.md — Mermaid org tree and cross-account flow

docs/what-id-do-at-10x.md — how this maps to a real 10x environment

docs/screenshots/ — CI run and terminal screenshots

Latest green CI run: https://github.com/patil-vidyasagar/project2-terraform-aws-landing-zone/actions

Repo layout
.
├── .github/workflows/terraform-ci.yml
├── .tflint.hcl
├── docs/
│   ├── architecture.md
│   ├── evidence/
│   ├── screenshots/
│   └── what-id-do-at-10x.md
├── envs/
│   ├── dev/          # root module: org + account_baseline + iam_oidc
│   └── prod/         # placeholder for env-per-account split
├── modules/
│   ├── account-baseline/
│   ├── iam-oidc/
│   └── org/
└── sandbox/          # original Terraform↔fakecloud smoke test

Known limitations / next
envs/prod is a placeholder; the module design is per-account (account_name, account_id are inputs) so a prod root is a copy of envs/dev with different values.

GuardDuty and Security Hub need a real AWS account (or a future emulator) to apply; the code is ready and toggled off.

Checkov runs --soft-fail in CI so policy findings are reported but do not block; tightening that is a follow-up.

SCPs cannot inspect S3 bucket policy JSON, so deny-public-s3 covers ACL and PublicAccessBlock paths only.

No remote state backend — local .tfstate only (ignored by git).
---

## Portal (local dashboard)

FastAPI backend + vanilla HTML/CSS/JS dashboard on http://127.0.0.1:8000/. Reads Terraform outputs and queries fakecloud live via boto3.

### Run

- Start fakecloud: `docker start fakecloud`
- Start backend: run `portal/.venv/Scripts/python.exe -m uvicorn main:app --host 127.0.0.1 --port 8000` in `portal/backend`
- Open: http://127.0.0.1:8000/

### Endpoints

- `GET /api/health` - portal + fakecloud reachability
- `GET /api/org` - root, 5 OUs, SCPs with decoded JSON, attachment matrix
- `GET /api/baseline` - S3 log archive, CloudTrail, Config recorder/channel
- `GET /api/oidc` - OIDC provider, gha-deploy-* roles, trust subjects, inline policies

Cached fallback: `portal/backend/cache/<name>.json` (amber banner when fakecloud is offline).

Screenshot: `docs/screenshots/portal-dashboard.png`
