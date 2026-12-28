from __future__ import annotations

import json
from datetime import datetime, timezone
from pathlib import Path
from urllib.parse import unquote

import boto3
import requests
from fastapi import FastAPI
from fastapi.staticfiles import StaticFiles

FAKECLOUD_URL = "http://localhost:4566"
REGION = "ap-south-1"

REPO_ROOT = Path(__file__).resolve().parents[2]
STATE_FILE = REPO_ROOT / "envs" / "dev" / "terraform.tfstate"
CACHE_DIR = Path(__file__).resolve().parent / "cache"
CACHE_DIR.mkdir(exist_ok=True)

app = FastAPI(title="Landing Zone Portal", version="0.3.0")


def _client(service: str):
    return boto3.client(
        service,
        endpoint_url=FAKECLOUD_URL,
        region_name=REGION,
        aws_access_key_id="test",
        aws_secret_access_key="test",
    )


def _load_state_outputs() -> dict:
    if not STATE_FILE.exists():
        return {}
    try:
        data = json.loads(STATE_FILE.read_text(encoding="utf-8"))
    except Exception:
        return {}
    return {k: v.get("value") for k, v in data.get("outputs", {}).items()}


def _cache_write(name: str, payload: dict) -> None:
    try:
        (CACHE_DIR / f"{name}.json").write_text(
            json.dumps(payload, indent=2, default=str), encoding="utf-8"
        )
    except Exception:
        pass


def _cache_read(name: str) -> dict | None:
    p = CACHE_DIR / f"{name}.json"
    if not p.exists():
        return None
    try:
        return json.loads(p.read_text(encoding="utf-8"))
    except Exception:
        return None


def _now_iso() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def _parse_doc(doc):
    if isinstance(doc, str):
        try:
            return json.loads(unquote(doc))
        except Exception:
            return doc
    return doc


def _trust_claims(doc) -> tuple[list[str], list[str]]:
    aud: list[str] = []
    subs: list[str] = []
    try:
        for st in doc.get("Statement", []):
            cond = st.get("Condition", {}) or {}
            for op in ("StringEquals", "StringLike"):
                block = cond.get(op, {}) or {}
                a = block.get("token.actions.githubusercontent.com:aud")
                if a:
                    aud.extend(a if isinstance(a, list) else [a])
                s = block.get("token.actions.githubusercontent.com:sub")
                if s:
                    subs.extend(s if isinstance(s, list) else [s])
    except Exception:
        pass
    return aud, subs


@app.get("/api/health")
def health():
    fakecloud = {"reachable": False, "version": None}
    try:
        r = requests.get(f"{FAKECLOUD_URL}/_fakecloud/health", timeout=2)
        if r.ok:
            data = r.json()
            fakecloud = {
                "reachable": True,
                "status": data.get("status"),
                "version": data.get("version"),
            }
    except Exception as exc:
        fakecloud["error"] = str(exc)
    return {"portal": "ok", "fakecloud": fakecloud}


@app.get("/api/org")
def org():
    state_outputs = _load_state_outputs()
    org_client = _client("organizations")

    try:
        roots = org_client.list_roots().get("Roots", [])
        root = roots[0] if roots else None
        root_id = root["Id"] if root else state_outputs.get("root_id")

        ous_raw = []
        if root_id:
            ous_raw = org_client.list_organizational_units_for_parent(
                ParentId=root_id
            ).get("OrganizationalUnits", [])
        ous = [
            {"id": ou["Id"], "name": ou["Name"], "arn": ou.get("Arn")}
            for ou in ous_raw
        ]

        policies_raw = org_client.list_policies(
            Filter="SERVICE_CONTROL_POLICY"
        ).get("Policies", [])

        policies = []
        for p in policies_raw:
            content = None
            if not p.get("AwsManaged"):
                try:
                    detail = org_client.describe_policy(PolicyId=p["Id"]).get("Policy", {})
                    raw = detail.get("Content", "{}")
                    try:
                        content = json.loads(raw)
                    except Exception:
                        content = raw
                except Exception:
                    content = None
            policies.append({
                "id": p["Id"],
                "name": p["Name"],
                "arn": p.get("Arn"),
                "managed": p.get("AwsManaged", False),
                "content": content,
            })

        attachments_by_ou = {}
        for ou in ous:
            try:
                resp = org_client.list_policies_for_target(
                    TargetId=ou["id"], Filter="SERVICE_CONTROL_POLICY"
                )
                attachments_by_ou[ou["id"]] = [
                    {
                        "policy_id": p["Id"],
                        "policy_name": p["Name"],
                        "managed": p.get("AwsManaged", False),
                    }
                    for p in resp.get("Policies", [])
                ]
            except Exception as exc:
                attachments_by_ou[ou["id"]] = [{"error": str(exc)}]

        payload = {
            "source": "live",
            "generated_at": _now_iso(),
            "state_outputs": {
                "organization_id": state_outputs.get("organization_id"),
                "root_id": state_outputs.get("root_id"),
                "ou_ids": state_outputs.get("ou_ids", {}),
                "scp_ids": state_outputs.get("scp_ids", {}),
            },
            "root": (
                {
                    "id": root.get("Id"),
                    "arn": root.get("Arn"),
                    "name": root.get("Name"),
                    "policy_types": root.get("PolicyTypes", []),
                }
                if root
                else None
            ),
            "ous": ous,
            "policies": policies,
            "attachments_by_ou": attachments_by_ou,
        }
        _cache_write("org", payload)
        return payload
    except Exception as exc:
        cached = _cache_read("org")
        if cached:
            cached = dict(cached)
            cached["source"] = "cache"
            cached["stale"] = True
            cached["error"] = str(exc)
            return cached
        return {"source": "error", "error": str(exc), "state_outputs": state_outputs}


@app.get("/api/baseline")
def baseline():
    state_outputs = _load_state_outputs()
    s3 = _client("s3")
    ct = _client("cloudtrail")
    cfg = _client("config")

    s3_info: dict = {}
    trail_info: dict = {}
    config_info: dict = {}

    try:
        buckets = [b["Name"] for b in s3.list_buckets().get("Buckets", [])]
        target = next((b for b in buckets if b.startswith("log-archive")), None)
        if target:
            s3_info["bucket_name"] = target
            s3_info["bucket_arn"] = state_outputs.get("log_archive_bucket_arn")
            try:
                v = s3.get_bucket_versioning(Bucket=target)
                s3_info["versioning"] = v.get("Status")
            except Exception as exc:
                s3_info["versioning_error"] = str(exc)
            try:
                enc = s3.get_bucket_encryption(Bucket=target)
                rules = enc.get("ServerSideEncryptionConfiguration", {}).get("Rules", [])
                algo = None
                if rules:
                    algo = rules[0].get("ApplyServerSideEncryptionByDefault", {}).get("SSEAlgorithm")
                s3_info["encryption"] = algo
            except Exception as exc:
                s3_info["encryption_error"] = str(exc)
            try:
                pab = s3.get_public_access_block(Bucket=target).get(
                    "PublicAccessBlockConfiguration", {}
                )
                s3_info["public_access_block"] = pab
                s3_info["public_access_blocked"] = all(
                    bool(pab.get(k))
                    for k in (
                        "BlockPublicAcls",
                        "IgnorePublicAcls",
                        "BlockPublicPolicy",
                        "RestrictPublicBuckets",
                    )
                )
            except Exception as exc:
                s3_info["public_access_block_error"] = str(exc)
            try:
                pol = json.loads(s3.get_bucket_policy(Bucket=target).get("Policy", "{}"))
                s3_info["policy_sids"] = [st.get("Sid") for st in pol.get("Statement", [])]
            except Exception as exc:
                s3_info["policy_error"] = str(exc)
        else:
            s3_info["error"] = "no log-archive bucket found"
    except Exception as exc:
        s3_info["error"] = str(exc)

    try:
        trails = ct.describe_trails().get("trailList", [])
        if trails:
            t = trails[0]
            trail_info = {
                "name": t.get("Name"),
                "arn": t.get("TrailARN"),
                "s3_bucket_name": t.get("S3BucketName"),
                "is_multi_region": t.get("IsMultiRegionTrail"),
                "log_file_validation": t.get("LogFileValidationEnabled"),
                "include_global_service_events": t.get("IncludeGlobalServiceEvents"),
                "is_organization_trail": t.get("IsOrganizationTrail"),
            }
            try:
                st = ct.get_trail_status(Name=t.get("Name"))
                trail_info["is_logging"] = st.get("IsLogging")
            except Exception as exc:
                trail_info["status_error"] = str(exc)
        else:
            trail_info["error"] = "no trail found"
    except Exception as exc:
        trail_info["error"] = str(exc)

    try:
        recs = cfg.describe_configuration_recorders().get("ConfigurationRecorders", [])
        chans = cfg.describe_delivery_channels().get("DeliveryChannels", [])
        statuses = []
        try:
            statuses = cfg.describe_configuration_recorder_status().get(
                "ConfigurationRecorderStatus", []
            )
        except Exception as exc:
            config_info["status_error"] = str(exc)

        if recs:
            r = recs[0]
            config_info["recorder_name"] = r.get("name")
            config_info["recorder_role_arn"] = r.get("roleARN")
            rg = r.get("recordingGroup", {}) or {}
            config_info["all_supported"] = rg.get("allSupported")
            config_info["include_global_resource_types"] = rg.get("includeGlobalResourceTypes")
        if chans:
            c = chans[0]
            config_info["channel_name"] = c.get("name")
            config_info["channel_s3_bucket"] = c.get("s3BucketName")
            config_info["channel_s3_prefix"] = c.get("s3KeyPrefix")
            props = c.get("configSnapshotDeliveryProperties", {}) or {}
            config_info["delivery_frequency"] = props.get("deliveryFrequency")
        if statuses:
            config_info["recording"] = statuses[0].get("recording")
        if not recs and not chans:
            config_info["error"] = "no config recorder/channel found"
    except Exception as exc:
        config_info["error"] = str(exc)

    payload = {
        "source": "live",
        "generated_at": _now_iso(),
        "s3": s3_info,
        "cloudtrail": trail_info,
        "config": config_info,
        "detection": {
            "guardduty": "not applied - toggle enable_detection_services=false (fakecloud does not implement GuardDuty)",
            "securityhub": "not applied - toggle enable_detection_services=false (fakecloud does not implement Security Hub)",
        },
    }
    _cache_write("baseline", payload)
    return payload


@app.get("/api/oidc")
def oidc():
    iam = _client("iam")
    provider: dict = {}
    roles: list = []

    try:
        plist = iam.list_open_id_connect_providers().get("OpenIDConnectProviderList", [])
        if plist:
            arn = plist[0]["Arn"]
            provider = {"arn": arn}
            try:
                d = iam.get_open_id_connect_provider(OpenIDConnectProviderArn=arn)
                provider.update({
                    "url": d.get("Url"),
                    "client_id_list": d.get("ClientIDList", []),
                    "thumbprint_list": d.get("ThumbprintList", []),
                })
            except Exception as exc:
                provider["detail_error"] = str(exc)
        else:
            provider["error"] = "no OIDC provider found"
    except Exception as exc:
        provider["error"] = str(exc)

    try:
        all_roles = iam.list_roles().get("Roles", [])
        for r in all_roles:
            name = r.get("RoleName", "")
            if not name.startswith("gha-deploy"):
                continue
            trust = _parse_doc(r.get("AssumeRolePolicyDocument", {}))
            aud, subs = _trust_claims(trust)
            entry = {
                "name": name,
                "arn": r.get("Arn"),
                "trust_aud": aud,
                "trust_subjects": subs,
                "policies": [],
            }
            try:
                pnames = iam.list_role_policies(RoleName=name).get("PolicyNames", [])
                for pn in pnames:
                    pd = iam.get_role_policy(RoleName=name, PolicyName=pn).get(
                        "PolicyDocument", {}
                    )
                    entry["policies"].append({"name": pn, "document": _parse_doc(pd)})
            except Exception as exc:
                entry["policies_error"] = str(exc)
            roles.append(entry)
    except Exception as exc:
        roles.append({"error": str(exc)})

    payload = {
        "source": "live",
        "generated_at": _now_iso(),
        "provider": provider,
        "roles": roles,
    }
    _cache_write("oidc", payload)
    return payload


FRONTEND_DIR = Path(__file__).resolve().parents[1] / "frontend"
app.mount("/", StaticFiles(directory=str(FRONTEND_DIR), html=True), name="frontend")
