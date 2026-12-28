const $ = (sel) => document.querySelector(sel);

function esc(s) {
  return String(s ?? "")
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
}

function pill(text, cls = "pill-muted") {
  return `<span class="pill ${cls}">${esc(text)}</span>`;
}

function kv(label, value) {
  return `<div class="kv"><span class="kv-label">${esc(label)}</span><span class="kv-value">${value}</span></div>`;
}

function boolPill(v, yes = "yes", no = "no") {
  if (v === true) return pill(yes, "pill-green");
  if (v === false) return pill(no, "pill-red");
  return pill("n/a", "pill-muted");
}

function jsonBlock(obj) {
  return `<details class="json"><summary>policy JSON</summary><pre>${esc(JSON.stringify(obj, null, 2))}</pre></details>`;
}

function renderOrg(org) {
  const root = org.root;
  const ous = org.ous || [];
  const att = org.attachments_by_ou || {};

  $("#org-meta").textContent = `org ${org.state_outputs?.organization_id ?? "?"} · root ${root?.id ?? "?"}`;

  $("#org-root").innerHTML = root ? `
    <div class="card root-card">
      <div class="card-title">Root</div>
      <div class="mono">${esc(root.id)}</div>
      <div class="mono small">${esc(root.arn)}</div>
    </div>` : `<div class="card error">No root returned (source: ${esc(org.source)})</div>`;

  $("#org-ous").innerHTML = ous.map((ou) => {
    const policies = att[ou.id] || [];
    const pills = policies.map((p) =>
      p.error
        ? pill("error", "pill-red")
        : pill(p.policy_name, p.managed ? "pill-muted" : "pill-blue")
    ).join(" ");
    return `
      <div class="card ou-card">
        <div class="card-title">${esc(ou.name)}</div>
        <div class="mono small">${esc(ou.id)}</div>
        <div class="pills">${pills}</div>
      </div>`;
  }).join("");
}

function renderScps(org) {
  const custom = (org.policies || []).filter((p) => !p.managed);
  $("#scps").innerHTML = custom.map((p) => `
    <div class="card scp-card">
      <div class="card-head">
        <div class="card-title">${esc(p.name)}</div>
        <span class="mono small">${esc(p.id)}</span>
      </div>
      ${p.content ? jsonBlock(p.content) : `<div class="meta">content not returned</div>`}
    </div>`).join("");
}

function renderBaseline(b) {
  const s3 = b.s3 || {};
  const ct = b.cloudtrail || {};
  const cfg = b.config || {};

  const s3Card = `
    <div class="card">
      <div class="card-title">Log archive S3</div>
      ${kv("Bucket", `<span class="mono">${esc(s3.bucket_name ?? "—")}</span>`)}
      ${kv("Versioning", s3.versioning ? pill(s3.versioning, "pill-green") : pill("n/a"))}
      ${kv("Encryption", s3.encryption ? pill(s3.encryption, "pill-green") : pill("n/a"))}
      ${kv("Public access blocked", boolPill(s3.public_access_blocked))}
      ${kv("Policy SIDs", (s3.policy_sids || []).map((s) => pill(s, "pill-blue")).join(" "))}
      ${s3.error ? `<div class="err">${esc(s3.error)}</div>` : ""}
    </div>`;

  const ctCard = `
    <div class="card">
      <div class="card-title">CloudTrail</div>
      ${kv("Trail", `<span class="mono">${esc(ct.name ?? "—")}</span>`)}
      ${kv("Multi-region", boolPill(ct.is_multi_region))}
      ${kv("Logging", boolPill(ct.is_logging))}
      ${kv("File validation", boolPill(ct.log_file_validation))}
      ${kv("S3 target", `<span class="mono">${esc(ct.s3_bucket_name ?? "—")}</span>`)}
      ${ct.error ? `<div class="err">${esc(ct.error)}</div>` : ""}
    </div>`;

  const cfgCard = `
    <div class="card">
      <div class="card-title">AWS Config</div>
      ${kv("Recorder", `<span class="mono">${esc(cfg.recorder_name ?? "—")}</span>`)}
      ${kv("Channel", `<span class="mono">${esc(cfg.channel_name ?? "—")}</span>`)}
      ${kv("Bucket / prefix", `<span class="mono">${esc(cfg.channel_s3_bucket ?? "—")}${cfg.channel_s3_prefix ? "/" + esc(cfg.channel_s3_prefix) : ""}</span>`)}
      ${kv("Frequency", cfg.delivery_frequency ? pill(cfg.delivery_frequency, "pill-blue") : pill("n/a"))}
      ${kv("Recording", cfg.recording === true ? pill("enabled", "pill-green") : cfg.recording === false ? pill("disabled", "pill-red") : pill("not reported", "pill-muted"))}
      ${kv("All supported", boolPill(cfg.all_supported))}
      ${cfg.error ? `<div class="err">${esc(cfg.error)}</div>` : ""}
    </div>`;

  $("#baseline").innerHTML = s3Card + ctCard + cfgCard;

  $("#detection").innerHTML = `
    <div class="card detection-card">
      <div class="card-title">Detection services (toggled off)</div>
      <div class="meta">enable_detection_services = false — fakecloud does not implement these</div>
      ${kv("GuardDuty", pill("not applied", "pill-amber"))}
      ${kv("Security Hub", pill("not applied", "pill-amber"))}
    </div>`;
}

function renderOidc(o) {
  const p = o.provider || {};
  $("#oidc-provider").innerHTML = `
    <div class="card">
      <div class="card-title">OIDC provider</div>
      ${kv("ARN", `<span class="mono small">${esc(p.arn ?? "—")}</span>`)}
      ${kv("URL", `<span class="mono">${esc(p.url ?? "—")}</span>`)}
      ${kv("Audience", (p.client_id_list || []).map((a) => pill(a, "pill-blue")).join(" "))}
    </div>`;

  $("#oidc-roles").innerHTML = (o.roles || []).map((r) => {
    if (r.error) return `<div class="card error">${esc(r.error)}</div>`;
    const subs = (r.trust_subjects || []).map((s) => `<li class="mono small">${esc(s)}</li>`).join("");
    const pols = (r.policies || []).map((pl) =>
      `<div class="policy-entry"><div class="card-subtitle">${esc(pl.name)}</div>${jsonBlock(pl.document)}</div>`
    ).join("");
    return `
      <div class="card">
        <div class="card-head">
          <div class="card-title">${esc(r.name)}</div>
        </div>
        <div class="mono small">${esc(r.arn)}</div>
        <div class="card-subtitle">trust subjects</div>
        <ul class="subs">${subs}</ul>
        ${pols}
      </div>`;
  }).join("");
}

async function getJson(url) {
  const r = await fetch(url, { cache: "no-store" });
  if (!r.ok) throw new Error(`${url} -> HTTP ${r.status}`);
  return r.json();
}

async function loadAll() {
  const banner = $("#banner");
  banner.classList.add("hidden");

  const [h, org, baseline, oidc] = await Promise.allSettled([
    getJson("/api/health"),
    getJson("/api/org"),
    getJson("/api/baseline"),
    getJson("/api/oidc"),
  ]);

  const healthPill = $("#health-pill");
  if (h.status === "fulfilled") {
    const fc = h.value.fakecloud || {};
    if (fc.reachable) {
      healthPill.textContent = `fakecloud ${fc.version ?? ""} · ok`;
      healthPill.className = "pill pill-green";
    } else {
      healthPill.textContent = "fakecloud unreachable";
      healthPill.className = "pill pill-red";
    }
  } else {
    healthPill.textContent = "portal unreachable";
    healthPill.className = "pill pill-red";
  }

  if (org.status === "fulfilled") {
    renderOrg(org.value);
    renderScps(org.value);
  } else {
    $("#org-ous").innerHTML = `<div class="card error">org: ${esc(org.reason)}</div>`;
  }

  if (baseline.status === "fulfilled") renderBaseline(baseline.value);
  else $("#baseline").innerHTML = `<div class="card error">baseline: ${esc(baseline.reason)}</div>`;

  if (oidc.status === "fulfilled") renderOidc(oidc.value);
  else $("#oidc-roles").innerHTML = `<div class="card error">oidc: ${esc(oidc.reason)}</div>`;

  const staleParts = [];
  for (const [name, res] of [["org", org], ["baseline", baseline], ["oidc", oidc]]) {
    if (res.status === "fulfilled" && res.value.source && res.value.source !== "live") {
      staleParts.push(`${name}: ${res.value.source}`);
    }
  }
  if (staleParts.length) {
    banner.textContent = "Emulator offline — showing cached snapshot (" + staleParts.join(", ") + ")";
    banner.classList.remove("hidden");
  }

  $("#last-updated").textContent = "updated " + new Date().toLocaleTimeString();
}

$("#refresh-btn").addEventListener("click", loadAll);
loadAll();
