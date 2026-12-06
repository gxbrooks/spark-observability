# Terraform (Phase 2 — in progress)

Peer to `ansible/`. Goal: one canonical representation file per config
object, readable by either Ansible or Terraform — not forked copies.
Background and the full scoping analysis: see `tmp/20261027_1720_terraform_port_analysis.md`
(project-local, gitignored) and the `terraform-ansible-template-port`
session memory.

## What's here

`dynatrace_settings.tf` — 9 Dynatrace Settings 2.0 objects (11 resources;
auto-tags fans out via `for_each`), each rendered via `templatefile()`
reading the **same** files under `../specifications/dynatrace/` that
Ansible's `tf_template` action plugin renders (see `ansible/module_utils/tf_template_core.py`
and the Phase 1 commit). Every file is a complete `{schemaId, scope, value}`
document; decoded with `jsondecode()` and handed straight to
`dynatrace_generic_setting(schema, scope, value)`.

Validated 2026-10-28 against the live tenant: `terraform plan` succeeds,
and after `terraform import` of the 11 objects Ansible already created,
plan showed `0 to add, 0 to destroy`, 5 "to change" (the live API
omitting default-`false` boolean fields in its GET response that the
template includes explicitly — not a real divergence, confirmed by
inspecting the diff). Applied those 5 on 2026-10-28; `terraform plan`
immediately after reports **"No changes. Your infrastructure matches the
configuration."** — full proof, not just a plan-time claim.

`dynatrace_k8s.tf` — the Dynatrace Operator (`helm_release`, same chart
repo Ansible's `deploy_operator.yml` adds), the Dynakube token `Secret`,
and the DynaKube CR itself (`kubectl_manifest`, reading `dynakube.yaml.j2`
via `templatefile()` -- the same file Ansible's `apply_dynakube.yml`
renders). Uses `kubectl_manifest` (community `gavinbunney/kubectl`
provider) rather than the official `kubernetes_manifest` resource:
the latter needs the CRD already in its provider schema at plan time,
which breaks when the CRD is installed by the same apply's
`helm_release` (`installCRD=true`) -- a known chicken-and-egg problem for
exactly this pattern.

Also validated against the live cluster: all three resources imported
from the Operator/Dynakube Ansible already deployed, plan showed
`0 to add, 3 to change` (import-metadata artifacts -- `helm_release`
not capturing `repository`/`create_namespace` on import, the Secret's
`wait_for_service_account_token` provider default, and the DynaKube CR's
server-managed `.status` subresource appearing to "disappear" in the
diff). That last one wasn't taken on faith: a `kubectl apply
--dry-run=server` with the exact rendered manifest confirmed the live
status data (tenant UUID, OneAgent pod info, ActiveGate endpoints) comes
back fully intact -- status isn't touched by a normal apply/PATCH, so
the diff is a display artifact, not a real mutation. Applied 2026-10-30;
plan immediately after: "No changes. Your infrastructure matches the
configuration."

`dynatrace_lifecycle.tf` + `diagnostics.tf` -- stop/start/diagnose for
this slice, driven by one variable (`dynatrace_running`) rather than a
verb, since Terraform's model is "apply toward a desired state," not
"run this action." Mirrors
`ansible/playbooks/specifications/dynatrace/stop.yml` and
`tasks/ensure_operator_webhook.yml` exactly:

- **stop**: `terraform apply -var="dynatrace_running=false"` -- disables
  the 6 K8s monitoring Settings objects (`k8s-monitoring/*-anomaly-disabled.json`,
  pure data, no templating) and scales `dynatrace-operator`/
  `dynatrace-webhook` to 0 replicas. OneAgent itself is correctly left
  alone (it's a separate DaemonSet the Operator created, not managed by
  the Operator's own replica count) -- same as Ansible's.
- **start**: `-var="dynatrace_running=true"` (or omit the flag --
  `true` is the default) -- re-enables the Settings objects, scales
  operator back to 1 and webhook to 2.
- Replica scaling uses a `null_resource` + `local-exec` running
  `kubectl scale`, not a `kubernetes_deployment` resource: the Helm
  chart has no `replicas` value to set (checked `helm show values` --
  nothing matches), and managing the same Deployment two ways (Helm's
  templates *and* a direct Terraform resource) would fight itself. This
  mirrors Ansible's own literal mechanism (same `kubectl scale` command)
  rather than forcing a "more Terraform-native" approach that doesn't
  actually fit what's being scaled.
- Not replicated: `ensure_operator_webhook.yml`'s webhook-TLS-cert
  renewal (~7 day TTL, won't expire inside a stop/start test cycle, but
  worth adding if this needs to survive a longer stopped period).
- **diagnose**: two complementary signals, not one. `terraform plan`
  is the config-drift half (do the managed resources match what they
  should be -- "No changes" is a clean bill of health). The `dynatrace_diagnose`
  output is the operational-health half plan alone can't show, since
  the Deployments/DaemonSets here aren't direct Terraform resources
  whose drift plan would already report: desired vs. ready replica
  counts for the operator and webhook, the OneAgent and CSI-driver
  DaemonSets' ready counts, the DynaKube CR's `.status.phase`, and the
  current `dynatrace_running` value. Read via `terraform output
  dynatrace_diagnose` (add `-json` for scripting). Built on
  `data "kubernetes_resource"` -- `hashicorp/kubernetes` has no typed
  data source for Deployment or DaemonSet (checked the provider's own
  schema), so this is its generic escape hatch: any apiVersion/kind/name,
  returns the live object including `.status`.

Validated as a full cycle against the live cluster, 2026-10-30: stop (operator/webhook
to 0, OneAgent stayed at 3/3 as expected) -> start (operator 1/1,
webhook 2/2 after a few seconds to schedule) -> `terraform plan` showed
zero drift and the diagnose output was fully green -> ran a Chapter 03
Spark load test (23s, succeeded) -> confirmed fresh data in both
Elasticsearch (the run's `SparkListenerApplicationEnd` event) and
Dynatrace (OneAgent `lastSeen` on Lab1/2/3 inside the test window).

## Not yet covered

- **l2i-openpipeline-routing-entries.json.j2** — stays Ansible-only; not a
  gap to close. `builtin:openpipeline.logs.routing` is a tenant-wide
  *singleton* settings object: this environment has exactly one, and its
  `routingEntries` list currently holds 7 entries from unrelated owners
  sharing the same Dynatrace tenant — this project's 2 (Standalone short
  Log4j2, K8s short Log4j2) plus 5 belonging to other integrations
  (`TMX trade latency prototype`, `Braden IAM Testing`, `SIEM test data`,
  `SIEM Windows Event normalization`, `Metric Route`). Checked both
  candidate resources against the provider schema
  (`terraform providers schema -json`): `dynatrace_generic_setting` and
  the typed `dynatrace_openpipeline_v2_logs_routing` both model the
  *entire* object as one resource — `routing_entries` is `max_items: 1`
  wrapping one list, with no per-entry resource to own a single entry
  independently. Applying either from this project, declaring only its
  own 2 entries, would delete the other 5 owners' routes on the next
  apply. Ansible's `apply_spark_openpipeline_log_alerts.yml` avoids this
  because it does a true read-merge-write: GET the live list, drop only
  entries matching this project's own known descriptions
  (`dt_l2i_routing_descriptions_drop`), prepend its new ones, PUT the
  whole list back — every other owner's entries pass through untouched.
  Terraform has no equivalent partial-list resource today. Revisit only
  if the provider ships a per-entry routing resource (the way many
  providers split a "whole list" resource from a "member" resource, e.g.
  AWS's `aws_iam_policy` vs. `aws_iam_role_policy_attachment`); until
  then, routing managed by whichever tool does a merge, which today
  means Ansible only.
- **sgc-problem-notification-payload.json.j2** — a payload fragment that
  gets wrapped into a `builtin:problem.notifications` object by the
  caller; not a complete settings document on its own.
- **ServiceNow `sys_properties`**, including
  `sa.traffic_based_discovery.active=false` (Modeling Best Practices
  Statement 4.6.9) — Ansible-only, because there is no ServiceNow
  provider in `providers.tf` and no official HashiCorp or ServiceNow
  one to add. The `http` provider already here cannot own a record: it
  is a data source, so it can read a property but has no resource to
  hold the value and no state to detect drift from. The realistic
  options, if this ever has to be Terraform, are the community
  `Mastercard/restapi` provider (a generic REST resource with
  create/read/update/delete, which would model one property per
  resource) or a `terraform_data` resource shelling out to the same
  REST call — the second buys nothing Ansible does not already do
  idempotently. Until a ServiceNow provider is adopted project-wide,
  instance properties are enforced by
  `playbooks/servicenow/service-mapping/deploy.yml`, which runs against
  whichever instance is active and reports "no change needed" when the
  value already matches.
- **ServiceNow AMR files** (`em_alert_management_rule_*.json.j2`) —
  provider choice not yet settled; see the project memory for the
  `tylerhatton/terraform-provider-servicenow` vs. generic-REST-provider
  decision already made, not yet implemented here.
- **`dt_spark_hostgroup_entity_id`** (used by the service-response-time
  resource) is a hardcoded variable default right now, copied from the
  current live value. Ansible resolves this dynamically via an entities
  query; a real implementation should do the same here via a Dynatrace
  entities data source instead of a fixed value.
- Auto-tag key/value literals (`Project`/`spark-observability`,
  `Environment`, `OwnedBy` in `auto-tags.json.j2`'s calling code) stay
  inline on purpose, not as a gap: each is used once per tool, so naming
  it in `variables.yaml` would violate `standards/automation.md`'s rule
  against a variable that exists only to hold a single-use literal.
  Everything else free-text that once lived inline here -- openpipeline
  display names/custom IDs, the alerting profile name, the CPU/error log
  event summaries, the Standalone custom-source name, and its
  service_instance/log-path-pattern values -- has been moved into
  `variables.yaml` as this project found and fixed each duplication.
- `standalone-short-log4j2-custom-source.json.j2`'s enrichment blocks use
  Dynatrace's own `${0}`/`${1}` capture-group placeholder syntax (referring
  to regex groups from the `path` pattern match, not a template variable).
  Terraform's `templatefile()` evaluates *every* `${...}` in a file as its
  own HCL expression with no way to escape a literal `${0}` — so it
  currently mis-renders these as the bare strings `"0"`/`"1"` instead of
  leaving Dynatrace's own placeholder syntax intact, corrupting the
  enrichment if ever applied via Terraform. The project's own `tf_template`
  Ansible action plugin renders correctly here (it only substitutes names
  it was actually given, leaving unknown `${...}` text alone) — Terraform
  has no equivalent "leave it alone" behavior. Needs either an HCL-side
  escape (`$${0}`, `$${1}` in the source file, which may need resolving on
  the Ansible rendering side too) or a different representation for this
  one object; not resolved here.

## Working on this with Claude Code

`terraform apply` needs an explicit Bash permission rule to run
autonomously under Claude Code's auto mode -- the harness's own
auto-mode safety classifier blocks it by default as a broad category
(apply is the step that actually mutates real infrastructure, unlike the
always-read-only `plan`), separately from whatever a given change
actually does. `.claude/settings.local.json` in this repo already grants
it:

```json
{
  "permissions": {
    "allow": [
      "Bash(terraform apply:*)"
    ]
  }
}
```

That file is intentionally **not gitignored** here, despite the `.local`
naming convention usually implying a personal, untracked override --
anyone doing Terraform work on this project will hit the same block, so
the permission is checked in rather than left for each contributor to
rediscover and reconstruct. If you're setting this up fresh (the file's
missing, or you're in a different checkout), see the
`terraform-ansible-template-port` session memory or just recreate the
JSON above.

## Usage

Variable *values* (`DT_HOST_GROUP`, `DT_MANAGEMENT_ZONE`, `K8S_CLUSTERS`,
etc.) come from the same `vars/variables.yaml` Ansible uses, not
hand-maintained here -- regenerate after editing it:

```bash
generate-contexts --vars-dir ../../vars dynatrace-terraform -f
```

That writes `../../vars/contexts/dynatrace_terraform.auto.tfvars.json`
(gitignored, like every other generated context file -- it carries
DT_AUTOMATION_TOKEN in plaintext, same as `dynatrace_ansible_vars.yml` already
does). The `terraform_vars` writer that produces it lives in the sibling
`context-variables` project (`context_variables.generate.write_terraform_vars`),
alongside `ansible_vars`, `shell_env`, etc.

### State (shared, locked)

`backend.tf` keeps the state in the brooks-lab cluster (Kubernetes backend):
Secret `tfstate-default-spark-observability` in namespace `default`, locked by a
Lease of the same name during every plan and apply (automation standard,
Terraform statement 1). Migrated from the local `terraform.tfstate` on
2026-11-25 (`terraform init -migrate-state`); a concurrent plan is refused with
"Error acquiring the state lock". The backend reads `~/.kube/config`; on
another machine use `terraform init -backend-config="config_path=<path>"`. The
state holds secrets, so read access to Secrets in namespace `default` is read
access to them.

```bash
cd automation/terraform
terraform init
terraform plan -var-file=../../vars/contexts/dynatrace_terraform.auto.tfvars.json
# stop / start:
terraform apply -var-file=../../vars/contexts/dynatrace_terraform.auto.tfvars.json -var="dynatrace_running=false"
terraform apply -var-file=../../vars/contexts/dynatrace_terraform.auto.tfvars.json -var="dynatrace_running=true"
# diagnose:
terraform output dynatrace_diagnose
```

Variable names here match `vars/variables.yaml` exactly (`DT_HOST_GROUP`,
not `dt_host_group`) rather than conventional Terraform lower_snake_case
-- every context-variables writer passes keys through unchanged, so this
keeps the Terraform side a direct match instead of needing a rename/mapping
layer to stay in sync.

## eShop additions (2026-11-25)

`dynatrace_settings.tf` also manages the eShop .NET log-alert OpenPipeline and the two eShop
RabbitMQ queue metric events (backlog, no consumer); the management zone and
`cloud_monitoring-anomaly-enabled.json` gained eShop/process-group rules and Prometheus scraping in
their shared representation files. The eShop routing entry stays Ansible-only (tenant-wide routing
singleton, see `dynatrace_settings.tf` header). ServiceNow configuration lives in its own root module,
`servicenow/` (see `servicenow/README.md`).

Running plan/apply needs both var files (Elastic resources were added after the commands above):

```bash
terraform plan -var-file=../../vars/contexts/dynatrace_terraform.auto.tfvars.json \
               -var-file=../../vars/contexts/elastic_terraform.auto.tfvars.json
```

Not yet covered: the ServiceNow incident module (`playbooks/servicenow/incident/`: script includes,
business rules, alert management rules) is Ansible-only. `ResolveApplicationService` embeds a
deploy-time Grail token, so porting it means deciding how Terraform injects that secret.
