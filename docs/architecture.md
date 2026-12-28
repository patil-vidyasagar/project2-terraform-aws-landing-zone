# Architecture

Two views: the AWS Organizations governance tree, and the GitHub Actions → IAM federation flow.
All identifiers below are illustrative — fakecloud regenerates org/OU/SCP IDs on every container restart, so the real values come from `terraform output`.

---

## 1. Organization tree + SCP attachments

```mermaid
flowchart TD
    ORG["AWS Organization<br/>feature_set = ALL<br/>enabled_policy_types = SERVICE_CONTROL_POLICY"] --> ROOT["Root"]

    ROOT --> OU_SANDBOX["OU: Sandbox"]
    ROOT --> OU_DEV["OU: Dev"]
    ROOT --> OU_STAGING["OU: Staging"]
    ROOT --> OU_PROD["OU: Prod"]
    ROOT --> OU_SEC["OU: Security"]

    OU_SANDBOX --> S1["deny-root<br/>region-lock<br/>deny-public-s3<br/>require-tags"]
    OU_DEV --> S2["deny-root<br/>region-lock<br/>deny-public-s3<br/>require-tags"]
    OU_STAGING --> S3["deny-root<br/>region-lock<br/>deny-public-s3<br/>require-tags"]
    OU_PROD --> S4["deny-root<br/>region-lock<br/>deny-public-s3<br/>require-tags"]
    OU_SEC --> S5["deny-root<br/>region-lock<br/>deny-public-s3<br/>require-tags"]

    classDef scp fill:#2d333b,stroke:#444c56,color:#adbac7
    class S1,S2,S3,S4,S5 scp
```

- 1 organization, 1 root, 5 OUs, 4 customer-managed SCPs, 20 attachments (5 OUs × 4 SCPs).
- SCPs are attached to **OUs**, not to the root — `aws organizations list-policies-for-target --target-id <root>` returns only `FullAWSAccess`, which is the expected result.
- `FullAWSAccess` (AWS-managed) remains attached alongside the custom SCPs; AWS evaluates the union of Allow and the intersection of Deny, so the SCPs act as guardrails rather than grants.

### SCP content summary

| SCP | Statement(s) | Mechanism |
|---|---|---|
| `deny-root` | `DenyRootUserActions` | Deny `*` when `aws:PrincipalArn` matches `arn:aws:iam::*:root` |
| `region-lock` | `DenyOutsideApprovedRegions` | `NotAction` on global services + `StringNotEquals aws:RequestedRegion [ap-south-1, us-east-1]` |
| `deny-public-s3` | `DenyPublicBucketAcl`, `DenyPublicAccessBlockDisable` | Deny public ACL values on `s3:PutBucketAcl`; deny `s3:PutBucketPublicAccessBlock` with `BlockPublicAcls=false` |
| `require-tags` | 3 separate Deny statements | One `Null` condition per tag (`Environment`, `Owner`, `CostCenter`) on create actions |

`require-tags` uses three statements because multiple keys inside a single `Null` block are AND-ed (would only deny when *all three* are missing).

---

## 2. GitHub Actions OIDC → IAM federation

```mermaid
sequenceDiagram
    autonumber
    participant GHA as GitHub Actions runner
    participant GH as token.actions.githubusercontent.com
    participant STS as AWS STS (fakecloud)
    participant ROLE as IAM role gha-deploy-dev
    participant RES as Baseline resources

    GHA->>GH: Request OIDC token<br/>aud = sts.amazonaws.com
    GH-->>GHA: JWT with sub = repo:patil-vidyasagar/...:environment:dev
    GHA->>STS: AssumeRoleWithWebIdentity<br/>RoleArn = gha-deploy-dev
    STS->>STS: Validate issuer, aud, sub claim
    STS-->>GHA: Temporary credentials
    GHA->>ROLE: Assume role session
    ROLE->>RES: s3:ListBucket/GetObject/PutObject on log-archive-dev-*
    ROLE->>RES: cloudtrail:DescribeTrails, config:Describe*, organizations:List*/Describe*
```

Trust policy shape (per environment):

```json
{
  "Effect": "Allow",
  "Action": "sts:AssumeRoleWithWebIdentity",
  "Principal": { "Federated": "<oidc-provider-arn>" },
  "Condition": {
    "StringEquals": { "token.actions.githubusercontent.com:aud": "sts.amazonaws.com" },
    "StringLike":   { "token.actions.githubusercontent.com:sub": [
      "repo:patil-vidyasagar/project2-terraform-aws-landing-zone:environment:dev",
      "repo:patil-vidyasagar/project2-terraform-aws-landing-zone:ref:refs/heads/main"
    ] }
  }
}
```

- One provider (`token.actions.githubusercontent.com`), two roles: `gha-deploy-dev` (environment + main branch subjects) and `gha-deploy-prod` (environment-only subject).
- No long-lived access keys anywhere — the repo contains only fakecloud's `test`/`test` credentials in the provider block.
- Role permissions are deliberately read-mostly plus write to the env-specific log prefix, so a compromised workflow cannot touch Organizations or SCPs.

---

## 3. Account baseline

```mermaid
flowchart LR
    CT["CloudTrail<br/>org-trail-dev<br/>multi-region, log file validation"] -->|PutObject| S3[("S3: log-archive-dev-123456789012<br/>versioning + SSE + block public")]
    CFG["AWS Config<br/>recorder + delivery channel<br/>6-hour snapshots"] -->|s3://.../config| S3
    CFG --> ROLE["IAM role config-recorder-role-dev<br/>AWS_ConfigRole"]
    GD["GuardDuty (code-only, count=0)"] -.->|toggle| X["enable_detection_services"]
    SH["Security Hub (code-only, count=0)"] -.->|toggle| X
```

- Bucket policy denies insecure transport and grants `cloudtrail.amazonaws.com` `GetBucketAcl` + scoped `PutObject` on `AWSLogs/<account-id>/*`.
- Config recorder has a `depends_on` chain: recorder → delivery channel → recorder status, so the recorder is not started before the channel exists.
- GuardDuty and Security Hub are present in `modules/account-baseline/detection.tf` behind `var.enable_detection_services` (default `false`); fakecloud does not implement either service.

---

## 4. Sandbox vs real AWS

In this sandbox every "account" is simulated inside fakecloud's single account `123456789012`. In real AWS the same module tree would be applied per account:

- Management account runs `modules/org`.
- Each member account runs `modules/account-baseline` and `modules/iam-oidc` with its own `account_name` / `account_id`.
- The log archive would live in a dedicated `Security`/`LogArchive` account, with the bucket policy extended to allow cross-account delivery from every member account.
- `aws_cloudtrail` would set `is_organization_trail = true` and be created in the management account.

The module inputs are already shaped for that split; only the root-module wiring differs.

---

## 5. State and tooling notes

- 46 resources in state: 1 organization + 5 OUs + 4 SCPs + 20 attachments (30) + 6 baseline (bucket, versioning, SSE, public-access block, bucket policy, CloudTrail) + 5 Config (role, managed attachment, recorder, channel, recorder status) + 5 OIDC (provider, 2 roles, 2 inline policies).
- State is local (`envs/dev/terraform.tfstate`, git-ignored). fakecloud is in-memory, so after a container restart `terraform apply -auto-approve` recreates everything from state in ~10 s.
- Provider endpoint map covers `sts`, `iam`, `organizations`, `s3`, `cloudtrail`, `config` — any new service must be added there or Terraform will call real AWS and fail with `UnrecognizedClientException`.