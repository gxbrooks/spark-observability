# Project ToDos

## Security & Infrastructure

### Define Comprehensive Certificate Strategy

**Priority**: High  
**Status**: Not Started  
**Estimated Effort**: 2-3 days

**Description**:
Develop and document a comprehensive certificate management strategy for the entire Elastic-on-Spark platform. Currently, certificates are managed ad-hoc across different components, which creates security gaps and operational complexity.

**Scope**:

1. **Application SSL/TLS Certificates**
   - Elasticsearch (HTTPS API, inter-node communication)
   - Kibana (HTTPS UI)
   - Grafana (HTTPS UI)
   - Spark History Server (HTTPS UI)
   - JupyterHub (HTTPS UI - when re-enabled)

2. **Container Registry Certificates**
   - Docker registry on Lab2 (currently HTTP, should be HTTPS)
   - Certificate distribution to all cluster nodes
   - containerd/Docker daemon trust configuration

3. **Kubernetes Internal Certificates**
   - API server certificates
   - Kubelet certificates
   - Service account tokens
   - Pod-to-pod mTLS (service mesh consideration)

4. **Certificate Authority (CA) Architecture**
   - Root CA strategy (self-signed vs. enterprise CA)
   - Intermediate CAs for different trust domains
   - CA certificate distribution across Windows and Linux hosts

5. **Certificate Lifecycle Management**
   - Generation and signing process
   - Automated renewal strategy
   - Expiration monitoring and alerting
   - Revocation process

6. **Certificate Storage & Distribution**
   - Secure storage locations (avoid plain text in repos)
   - Kubernetes Secrets for runtime certificates
   - Ansible-based distribution for host-level certificates
   - Certificate synchronization between environments

**Current Pain Points**:
- Registry runs HTTP instead of HTTPS (current blocker for Spark 4.0)
- Elasticsearch CA certificate manually distributed
- No automated certificate rotation
- Self-signed certificates require manual trust configuration
- No centralized certificate inventory or expiration tracking

**Deliverables**:
1. **Architecture Document**: `docs/Certificate_Architecture.md`
   - Overall strategy and design decisions
   - Trust boundaries and certificate scopes
   - CA hierarchy diagram

2. **Implementation Playbooks**:
   - `automation/ansible/playbooks/certificates/generate-ca.yml`
   - `automation/ansible/playbooks/certificates/generate-app-certs.yml`
   - `automation/ansible/playbooks/certificates/distribute-certs.yml`
   - `automation/ansible/playbooks/certificates/rotate-certs.yml`

3. **Monitoring**:
   - Grafana dashboard for certificate expiration
   - Elasticsearch index for certificate inventory
   - Alerts for certificates expiring within 30 days

4. **Documentation**:
   - Certificate generation procedures
   - Trust configuration for new nodes
   - Troubleshooting guide

**Related Issues**:
- Spark 4.0 upgrade blocked by HTTP registry (tmp/996_spark40_upgrade_in_progress.md)
- Elasticsearch uses self-signed CA (specifications/certs/init-certs.sh)
- JupyterHub would require HTTPS for production use

**Dependencies**:
- Decision on CA strategy (self-signed vs. Let's Encrypt vs. enterprise CA)
- Certificate naming conventions
- Key size and algorithm standards (RSA 2048/4096, ECDSA P-256, etc.)

**Success Criteria**:
- All external interfaces use HTTPS/TLS
- All internal registries use TLS
- Certificates auto-renew before expiration
- Zero manual certificate distribution steps
- All nodes trust the CA automatically
- Certificate expiration monitoring in place

---

## Logstash

### Upgrade Logstash to a Version Supporting Native Log Rotation Settings
**Priority**: Medium  
**Status**: Not Started  
**Estimated Effort**: < 1 day

**Description**:
Logstash 8.15.0 does not support the `logstash.yml` settings `log.rotation.size`, `log.rotation.age`, and `log.rotation.keep`. Log rotation is currently handled via `log4j2.properties`. Newer Logstash versions (8.17+) may reintroduce native rotation settings in `logstash.yml`. Upgrading would simplify configuration and reduce the reliance on `log4j2.properties` overrides.

**Current Workaround**: Log rotation is configured in `specifications/logstash/config/log4j2.properties`.

**Action**:
1. Check Elastic release notes for Logstash versions that support `log.rotation.*` settings natively.
2. Upgrade the `LOGSTASH_VERSION` variable in `vars/variables.yaml`.
3. Test that `log.rotation.size`, `log.rotation.age`, and `log.rotation.keep` work in `logstash.yml`.
4. Remove the `log4j2.properties` override once native settings are confirmed working.
5. Update `docs/architecture-and-resources.md` log rotation section.

**Related Files**:
- `vars/variables.yaml` (`LOGSTASH_VERSION`)
- `specifications/logstash/config/logstash.yml`
- `specifications/logstash/config/log4j2.properties`
- `docs/architecture-and-resources.md`

---

## Future Enhancements

### Migrate to Spark 4.0 with Python 3.11
**Priority**: High  
**Status**: In Progress (95% complete - blocked by registry certificates)  
**Blockers**: Registry certificate configuration (see above)  
**Document**: tmp/996_spark40_upgrade_in_progress.md

### Re-enable JupyterHub for Multi-User Jupyter
**Priority**: Medium  
**Status**: Deferred  
**Prerequisites**: 
- Spark 4.0 upgrade completed
- Python 3.11 environment stabilized
- HTTPS certificate strategy implemented

### Spark History Server SparkListener for Direct Event Ingestion
**Priority**: Medium  
**Status**: Not Started  
**Description**: Replace file-based event log collection with direct SparkListener that pushes events to Elasticsearch via HTTP. This eliminates the need to parse event log files and provides real-time event ingestion.

### Modernize Batch Event Start-End Matching
**Priority**: Medium  
**Status**: Not Started  
**Estimated Effort**: 1-2 days

**Description**:
Replace the current Watcher-based polling approach for matching Spark batch event Start/End pairs with a more efficient on-demand lookup method using Elasticsearch 8.15 capabilities.

**Current Implementation**:
- **Mechanism**: Elasticsearch Watcher (`batch-match-join.watcher.json`)
- **Polling Interval**: Every 5 seconds
- **Query**: `has_parent` query to find unmatched End events with parent Start events
- **Actions**: Creates trace records in `batch-traces` and marks events as `matched: true`
- **Requirements**: Trial/Platinum license for Watcher functionality
- **Location**: `specifications/elasticsearch/batch-events/match-join.watcher.json`

**Problems with Current Approach**:
- Polling overhead (runs every 5 seconds even when no events)
- 5-second latency between End event arrival and trace creation
- Watcher complexity and trial license requirement
- Resource usage from continuous polling
- Three watcher variants exist (match-join, match-join-error, match-mustache)

**Proposed Solutions** (Choose One):

**Option 1: Enrich Processor (Recommended)**
- Create enrich policy with Start events as source
- Use ingest pipeline to enrich End events on arrival
- Lookup by `start_event_uid` or `trace_id`
- Immediate matching (no polling delay)
- No license requirements beyond basic

**Option 2: Ingest Pipeline with Painless Script**
- Add ingest pipeline to `batch-events` template
- Use Painless script to lookup Start event when End arrives
- Calculate duration and create trace record inline
- Single-stage processing

**Option 3: Transform with Lookup**
- Continuous transform that processes new End events
- Uses scripted metric to lookup matching Start
- More resource-efficient than polling
- Better suited for batch processing

**Scope**:
1. Design and implement chosen approach
2. Create ingest pipeline or enrich policy configuration
3. Update `init-index.sh` to create new infrastructure
4. Test matching accuracy and performance
5. Migrate from Watcher to new approach
6. Update documentation
7. Deprecate/remove old Watcher files

**Benefits**:
- ✅ On-demand processing (no polling overhead)
- ✅ Lower latency (immediate vs 5-second delay)
- ✅ No trial license required
- ✅ Better resource utilization
- ✅ Simpler architecture
- ✅ Native ES 8.15 capabilities

**Deliverables**:
1. **Configuration Files**:
   - Enrich policy or ingest pipeline JSON
   - Updated batch-events template
   - Migration script from Watcher approach

2. **Updated Scripts**:
   - `init-index.sh` - Add new enrich/pipeline creation
   - Remove Watcher creation steps

3. **Documentation**:
   - `docs/Batch_Event_Matching.md` - New architecture
   - Update `specifications/elasticsearch/docs/Elasticsearch_indices.md` (moved from `docs/`)
   - Update `docs/Spark_Jobs_Pane.md`

4. **Testing**:
   - Verify matching accuracy
   - Performance comparison (latency, resource usage)
   - Backward compatibility with existing batch-traces

**References**:
- Current implementation: `specifications/elasticsearch/batch-events/`
- Documentation: `docs/Spark_Jobs_Pane.md` (lines 145-168)
- Index template: `specifications/elasticsearch/batch-events/batch-events.template.json`

**Success Criteria**:
- 100% matching accuracy maintained
- < 1 second latency from End event to trace creation
- No polling overhead
- Works with basic Elasticsearch license
- Existing Grafana dashboards continue to function

---

## Kubernetes & HDFS

### HDFS DataNode coverage and failed pods on Lab3

**Priority**: Medium  
**Status**: Not Started  

**Description**:  
After disk-pressure recovery on **lab3**, the `hdfs` namespace still showed only one **hdfs-datanode** pod (scheduled on **lab2**, alongside **hdfs-namenode-0**). A second datanode instance on **lab3** had been in **Error** and was deleted; the **DaemonSet** did not replace it on **lab3**, leaving unclear whether HDFS is intentionally single-datanode or whether **nodeSelector**, **tolerations**, **taints**, or **resource** constraints prevent scheduling on the control-plane/worker node.

**Symptoms observed** (diagnostics / `kubectl`):
- `kubectl get pods -n hdfs` → one `Running` datanode (`wj7c4` on lab2), namenode on lab2; no datanode on lab3.
- Earlier: datanode pod on lab3 in **Error**; another datanode **Running** on lab2.

**Investigation**:
1. Inspect HDFS Helm/manifests or Ansible templates under `ansible/` (e.g. Hadoop/HDFS deploy playbooks) for **DaemonSet** vs **Deployment**, **replicas**, and **node affinity**.
2. Confirm whether **lab3** is expected to run a datanode (hostPath/bind mounts for HDFS data on lab3).
3. If a per-node datanode is required: fix scheduling (tolerations for control plane if needed, or dedicated worker-only pool).
4. Review **namenode** placement vs **datanode** spread for fault tolerance.

**Related**:
- `automation/ansible/playbooks/k8s/` Hadoop/HDFS deploy and `playbooks/deploy.yml` (`hadoop` tag).
- Cluster diagnostics: `ansible-playbook playbooks/k8s/diagnose.yml`, `kubectl describe pod` / `kubectl get ds -n hdfs`.

**Success Criteria**:
- Documented intended topology (how many datanodes, which nodes).
- All expected datanodes **Running**; no unexplained **Error** / missing DaemonSet pods on lab3 (or explicit exclusion documented).

---

---

## ServiceNow CMDB / CSDM

### Observability management zone attribute on CIs (multi-vendor pattern)

**Priority**: Medium  
**Status**: Not Started  

**Description**:  
Dynatrace **management zones** (and analogous scopes in other observability and cloud platforms) are **not** CSDM `location` values. They are vendor-specific visibility/filter boundaries. Today SGC connection rows and Dynatrace alerting use management zones, but CMDB CIs lack a normalized cross-vendor attribute for “which observability scope owns this entity.”

**Goal**:  
Define and implement a **repeatable pattern** for storing observability scope on CIs — without overloading `location` — that works across:

| Source | Scope concept | Example |
| ------ | ------------- | ------- |
| Dynatrace | Management zone | `Spark Observability` |
| AWS / Azure / GCP | Account / subscription / project + tags | `bradens-cloud` |
| Datadog / New Relic / Splunk (future) | Org / environment / tag sets | TBD |
| ServiceNow Discovery | Schedule / MID / location | `brooks-lab` (physical site — keep separate) |

**Proposed approach** (pick one in design):

1. **Custom CMDB attributes** per source family (e.g. `u_observability_scope`, `u_cloud_account`) with IRE/SGC post-import population; or  
2. **Standard tags** on CIs (`observability:scope=…`) consumed by Dynamic CI Groups and Service Mapping tag-based services; or  
3. **Reference table** `u_observability_scope` + `cmdb_rel_ci` **Monitored by::Monitors** to scope records.

**Deliverables**:

1. Design note in `specifications/servicenow/docs/` (or standards) describing the chosen pattern and mapping from `vars/variables.yaml` registries (`K8S_CLUSTERS`, `DOCKER_HOSTS`, SGC connection config).  
2. Post-import BR or transform (mirror `sgc-inherit-location-from-host`) to set scope from SGC/Dynatrace — **not** from management zone → location.  
3. Diagnose playbook check: CIs in brooks-lab lab hosts have expected observability scope attribute populated.

**Out of scope**: Mapping management zone directly to `cmn_location` (explicitly rejected — different CSDM semantics).

---

### Other teams' CIs that alert into our path but reach no Service Offering

**Priority**: Low
**Status**: Not Started
**Raised**: 2026-12-06 (RI-01 classes 3 and 4; see `tmp/Residual_Issues.md`)

**Description**:
Demo1 is shared. A 30-day alert sample found two classes of CI that produce alerts, resolve to
no offering, and are not ours to model. They are listed here so that a later pass decides
scope rather than re-discovering them.

**Class 3 — Kubernetes Service / workload CIs with no service membership.** The highest alert
volume in the window, and all of it the OpenTelemetry demo rather than brooks-lab:

| CI | Alerts (30 d) | Member of |
| -- | ------------- | --------- |
| `flagd` | 1,252 | 0 service instances |
| `frontend` | 79 | 1, with no offering |
| `frontend-proxy` | 49 | 0 |
| `checkout` | 9 | 0 |
| `product-catalog` | 1 | 0 |

**Class 4 — host CIs outside any modelled service.** `braden-zorin-17` (Linux Server),
`ISD-Grudge-Core-Systems` and `DESKTOP-37MHA5J.corp.simlab.test` (Windows Servers). Other
teams' machines, discovered on the shared instance.

**The decision, not the fix**: these are not modelling gaps in brooks-lab. The question is
whether our alert and incident path should see them at all. Options:

1. Scope our alert management and correlation rules to the brooks-lab region, so other teams'
   CIs never enter our path — consistent with the region boundary the CSDM specifications
   already draw.
2. Leave them: they are someone else's to model, and filtering hides a genuine instance-wide
   signal.
3. Raise it with the owning teams, since an alert that reaches no offering is a gap on their
   side too.

**Deliverables**: a recorded decision, and if option 1, the region filter on the alert
management rule plus a note in the incident README saying what it excludes and why.

**Out of scope**: modelling other teams' services for them.

---

### Review listing vs figure policy (illustrative config snippets)

**Priority**: Medium  
**Status**: Not Started  
**Estimated Effort**: 0.5 day

**Description**:  
Review `specifications/servicenow/docs/Log_to_Incident/Observability - Service Management Documentation.tpg.md` §2 (Figures and specifications) and §5 (Tables and listings) against the Spark Master StatefulSet pod-template YAML near `Log_to_Incident.adoc` ~line 302.

That snippet is illustrative configuration (not a Graphviz/draw.io diagram), but readers may want figure-like presentation: indent, numbered caption, cross-reference. Current TPG **must** use **`Specification {section}-{sequence}`** for configuration listings and reserves auto-numbered **Figure** captions for diagrams.

**Review questions**:

1. Should short, narrative-adjacent config excerpts (e.g. pod `metadata.labels`) use **Listing N** captions (`:listing-caption:`) with optional `[.figure-indent]`, instead of or in addition to Specification ids?
2. Keep Specification ids only for “deployable” configs (Log4j, OpenPipeline, webhook JSON), and allow titled listings for illustrative excerpts?
3. Caption placement: above (AsciiDoc default) vs below (figure-like) — document what HTML/PDF can actually support.
4. Caption typography: listing/figure titles currently render larger/italic than body; set smaller caption font in `docinfo` CSS and `problem-to-incident-theme.yml` (`code.caption.font_size` / `caption.font_size`).

**Example locus**: `specifications/servicenow/docs/Log_to_Incident/Log_to_Incident.adoc` (Service-side CMDB / pod template labels, ~line 302).

**Deliverables**:

1. Decision recorded in the TPG (update statements if policy changes).  
2. If listings get figure-like treatment: extend `.figure-indent` CSS to `.listingblock`, set `:listing-caption:` (or keep Spec ids), and tune caption font size in theme + `docinfo`.  
3. Apply the chosen pattern to the Spark Master pod-template example (and note any other similar excerpts).

**Related**: AsciiDoc has no native indent on `[source,yaml]`; indent is via role + CSS. Listing numbers need `:listing-caption: Listing`. Caption-below for code is limited (PDF theme `code.caption.end: bottom` may work; HTML needs CSS reorder).

---

**Last Updated**: 2026-07-23

### Investigate Elasticsearch SSL Handshake Warnings
**Priority**: Medium  
**Status**: In Progress  
**Description**: Elasticsearch is logging SSL handshake errors (`bad_certificate`) - 6,663+ occurrences detected. All configured services (Logstash, Kibana, OTEL Collector, Grafana) are correctly configured with HTTPS and CA certificates. This indicates a misconfigured client is attempting to connect without proper SSL.  
**Documentation**: `tmp/20251116_SSL_WARNINGS_ANALYSIS.md`  
**Action Required**: Identify the source client from `remoteAddress` in error logs and fix its SSL configuration.

### CoreDNS on K8s
Where Kubernetes resolves GaryPC.local:
- Inside the OTel collector pods, when the Elasticsearch exporter connects to GaryPC.local:9200.
- The error lookup GaryPC.local on 10.96.0.10:53: no such host shows it’s using CoreDNS (10.96.0.10:53), not mDNS.

Why mDNS doesn’t work in Kubernetes pods:
1. Pods use CoreDNS, not the host’s DNS resolver.
1. CoreDNS doesn’t support mDNS (.local).
1. Pods run in isolated network namespaces, so mDNS multicast doesn’t reach them.

Best practices:
- Use Kubernetes Service names for internal communication (e.g., es01.observability.svc.cluster.local:9200).
- Use DNS names for external services when possible, but .local won’t work from pods.
- For external services outside the cluster:
   - Use proper DNS names (if available).
   - Use IP addresses as a fallback.
   - Or configure CoreDNS to forward .local queries to the host’s DNS.

**Current situation**:
* Elasticsearch runs in Docker Compose on GaryPC, not in Kubernetes.
* The OTel collector runs in Kubernetes and needs to reach Elasticsearch.

**Options**:
1. Use the IP address (current workaround: 192.168.1.115).
1. Configure CoreDNS to forward .local queries to the host DNS.
1. Create a Kubernetes Service/Endpoint pointing to the external Elasticsearch.
1. Use a proper DNS name if available.

**Recommendation**:
* Short term: Keep the IP address for now.
* Long term: Create a Kubernetes Service/Endpoint or configure CoreDNS to forward .local queries.


### Why `batch-events` works without `references` but `otel-traces` needs it

**Pattern 1: Direct index name (no references needed)**
- `batch-events-events.search.json`: `"index": "batch-events"`
- `completed-batch-jobs.search.json`: `"index": "batch-traces"`
- `spark-logs-default.search.json`: `"index": "spark-logs"`

**Pattern 2: Index reference (requires references section)**
- `otel-traces.search.json`: `"indexRefName": "kibanaSavedObjectMeta.searchSourceJSON.index"` + `references` array
- `spark-gc-search.search.json`: `"indexRefName": "..."` + `references`
- `spark-log-metrics-default.search.json`: `"indexRefName": "..."` + `references`

#### Why the difference

1. Automatic resolution: When using `"index": "batch-events"`, Kibana resolves the data view by title/name if it exists. This works when:
   - The data view title matches the index name
   - The data view was created before the search
   - Kibana can find it automatically

2. Explicit references: When using `"indexRefName": "..."`, you must provide a `references` array because:
   - It references a saved object by ID (not name)
   - Kibana requires explicit linkage for saved object relationships
   - It’s the recommended approach for programmatic creation

3. Why `otel-traces` needs it: The working search references UUID `27af13a4-34fb-4057-b0be-12073ed7ac03`, which suggests:
   - The data view was created manually first (auto-generated UUID)
   - The search was created to reference that existing data view
   - Using `"index": "otel-traces"` didn’t resolve because the data view title didn’t match or wasn’t found

#### Best practice

Use `indexRefName` with `references` for:
- Programmatic creation via API
- Ensuring the search links to the correct data view
- Avoiding ambiguity when multiple data views match

The direct `"index": "..."` approach works when:
- The data view title exactly matches the index name
- The data view exists before the search is created
- You’re okay with Kibana’s automatic resolution

#### Recommendation

For consistency and reliability, update all search objects to use `indexRefName` with `references`. This ensures:
- Explicit linkage to data views
- Works regardless of data view creation order
- Aligns with Kibana’s saved objects model

Should I update the other search objects (`batch-events`, `batch-traces`, `spark-logs`) to use the `indexRefName` + `references` pattern for consistency?


### Revisit where all the spark files go for client mode
- Decide on where Spark logs should go on a client i.e /opt/spark/logs -> spark/logs?
- what to do with events? It is a similar issue, but events are going on an NFS share? That may not be necessary
### Watcher credentials
- Note: The watcher uses hardcoded credentials (elastic:changeme). For production, consider using Elasticsearch Watcher secrets for secure credential storage.

---

## Node Setup & Automation

### Install pip for Python 3.11 on Managed Nodes
**Priority**: Medium  
**Status**: Not Started

**Description**:  
`assert_managed_node.sh` prints `Warning: pip for Python 3.11 not found` on every run. Ansible
modules that install Python packages (e.g. `ansible.builtin.pip`) require pip to be present on
the managed node. The managed node currently has Python 3.11 (`/usr/bin/python3.11`) but the
corresponding `pip3.11` binary is missing.

**Fix**:  
Add a step in `assert_managed_node.sh` (or `assert_python_version.sh`) to install
`python3.11-pip` (or bootstrap pip via `ensurepip`) when it is not found.

```bash
# Candidate fix in assert_python_version.sh or assert_managed_node.sh
if ! command -v pip3.11 &>/dev/null; then
    sudo apt-get install -y python3-pip
    # or: python3.11 -m ensurepip --upgrade
fi
```

**Success Criteria**:
- `pip3.11 --version` exits 0 on a freshly provisioned managed node
- No pip warning during `assert_managed_node.sh` runs

---

### Review generate_contexts.sh Secrets Warning on Managed Nodes
**Priority**: Low  
**Status**: Not Started

**Description**:  
When `assert_managed_node.sh` runs in apply mode it calls `vars/generate_contexts.sh managed-node`,
which emits a noisy error block about missing Elasticsearch/Grafana secrets
(`ES_PASSWORD`, `EB_ENCRYPTION_KEY`, `KB_PASSWORD`, `GF_SECURITY_ADMIN_PASSWORD`).
These secrets are irrelevant to a managed node (they are only needed on the devops client /
observability stack). The warning is misleading and clutters the output.

**Options**:  
1. Suppress the error block in `generate_contexts.sh` for the `managed-node` context.  
2. Skip `generate_contexts.sh` entirely in `assert_managed_node.sh` (it is already skipped in
   check mode).  
3. Document that secrets warnings during managed-node provisioning are expected and harmless.

**Success Criteria**:
- `assert_managed_node.sh` apply-mode output contains no secrets-related error blocks

---

### Investigate dual rendering paths in `linux/generate_spark_defaults.sh`
**Priority**: Medium  
**Status**: Not Started

**Description**:  
`linux/generate_spark_defaults.sh` currently has two generation paths:
1. Python + Jinja2 rendering (preferred)
2. `sed` substitution fallback when Jinja2 import is unavailable

This creates two code paths that can drift in behavior, escaping rules, and required variable handling.

**Investigation Questions**:
1. Why is the `sed` fallback still needed in current environments?
2. Can we make Jinja2 rendering mandatory and fail-fast when unavailable?
3. If fallback must remain, can it be generated from the same mapping table to prevent drift?
4. Should rendering be centralized in `vars/generate_contexts.py` with a dedicated context instead?

**Success Criteria**:
- Clear decision documented on one-path vs two-path rendering.
- If two paths remain, equivalence tests or validation added.
- If one path is chosen, fallback removed and prerequisites documented.

---

## Developer Environment (myenv boundary)

The rule: **myenv owns the workstation, this repository owns the lab and the
Spark/observability stack.** The AsciiDoctor toolchain and the `.adoc` renderer moved to
myenv on 2026-12-06 (`~/repos/myenv/assert/assert_asciidoctor.sh`,
`~/repos/myenv/utils/render_adoc.sh`, `~/repos/myenv/assets/asciidoctor/`). The items below
are the rest of that migration, deliberately deferred.

### Migrate the Ansible and Terraform installs to myenv

**Priority**: Medium
**Status**: Not Started
**Estimated Effort**: 0.5–1 day

**Description**:
Ansible and Terraform are prerequisites for every automation project, not just this one,
but myenv installs neither today — it has no `ansible`, `terraform`, `kubectl`, `pipx` or
`java` anywhere in its tree. They are currently installed only as a side effect of running
this repository's client-node setup, so a fresh machine cannot run Ansible or Terraform
until spark-observability is cloned.

**What to move**:

1. `linux/assert_terraform.sh` → myenv. The installer (resolve the latest release, download
   the official zip from `releases.hashicorp.com`, install to `/usr/local/bin` or
   `~/.local/bin`) is entirely generic. Its only coupling is reading `required_version` out
   of `automation/terraform/providers.tf` (`>= 1.9`); give the myenv version a
   `--Version` / `--Constraint` flag and leave a thin caller here that passes this
   repository's constraint.
2. The general half of `PACKAGES=(...)` in `linux/assert_client_node.sh` (~line 224) →
   myenv's package policy: `ansible-core`, `jq`, `make`, `tree`, `tmux`, `unzip`,
   `yamllint`, `kubectl`, `keychain`, `bind9-dnsutils`, `traceroute`. Keep `maven`,
   `python3-toml` and `hdfs-cli` here.
3. Add `ansible-lint` via `pipx` on the myenv side.

**What stays here**: Ansible *collections* and Python libraries are project dependencies,
not workstation tooling. This repository uses `ansible.posix`, `community.general` and
`kubernetes.core` with no manifest at all — add `automation/ansible/requirements.yml` as
part of this work, so the line is clean: myenv supplies `ansible-galaxy`, this repository
says what to fetch.

**Do not move** `linux/assert_packages.sh`. It is a generic primitive, but
`assert_managed_node.sh` calls it when bootstrapping lab nodes that never have myenv
checked out, so this copy must stand alone. myenv's same-named script is a package
*policy*, a different thing that happens to share a name.

**Related clean-ups** (fold in or split out):
- `linux/assert_chrome_installed.sh` duplicates myenv's `google-chrome-stable` in
  `EXTERNAL_REPO_PACKAGES`. Drop the call at `linux/assert_client_node.sh` ~line 423.
- The shared docinfo still lives at
  `specifications/servicenow/docs/Log_to_Incident/docinfo/` (with
  SharePoint Technology/CSDM-CMdbdocinfo` symlinked to it, and `.vscode/settings.json`
  pointing at it for preview). myenv now carries the canonical copy in
  `assets/asciidoctor/docinfo/`. Decide whether this repository keeps a local override
  under `docs/asciidoctor/docinfo/` or drops its copy entirely.
- `render_adoc.sh` passes `-a pdf-theme=...` on the command line, which outranks a
  document's own `:pdf-theme:`. `Log_to_Incident.adoc` declares
  `:pdf-theme: {docdir}/../styles/problem-to-incident-theme.yml` and is therefore being
  rendered with the shared theme instead. Make theme precedence symmetric with docinfo
  (the document wins) once the output change has been eyeballed.

**Success Criteria**:
- A fresh workstation can run `ansible --version` and `terraform version` after
  `~/repos/myenv/assert_myenv.sh` alone, with no project repository cloned.
- `linux/assert_client_node.sh` installs only Spark/observability-specific tooling.

---

### Migrate the Grafana build utilities (Go and Node.js) to myenv

**Priority**: Low
**Status**: Not Started
**Estimated Effort**: 0.5 day

**Description**:
`linux/assert_grafana_build_utilities.sh` installs `golang-go` and `nodejs`. Those are
general development toolchains wearing a project-specific name — nothing in the script is
Grafana-specific beyond the comment and the verification output.

**Action**:
Split it once a second repository needs Go or Node. The install belongs in myenv (as
`assert_go.sh` / `assert_node.sh`, or as entries in the workstation package policy); if any
Grafana-plugin-specific step survives the split, keep that part here and have it depend on
the myenv toolchain. Until a second consumer exists, leaving it here is the cheaper
position — splitting now buys nothing and adds a cross-repository dependency.

**Success Criteria**:
- Go and Node.js are available on a workstation set up by myenv alone.
- `linux/assert_grafana_build_utilities.sh` is either removed or reduced to
  Grafana-plugin-specific steps.
