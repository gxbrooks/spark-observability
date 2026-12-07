# Claude Code instructions for spark-observability

Project conventions also live in `.cursor/rules/`; follow them as well.

## Deep links to operational records

Whenever a reply, report or document mentions a specific ServiceNow or Dynatrace object, make it a
clickable deep link, not a bare number or name. This covers:

- ServiceNow records: alerts, events, incidents, CIs (hosts, processes, queues, workloads), service
  instances, offerings, business services, dynamic CI groups, tag-based services, relationships,
  key/values, business rules, script includes, alert/management rules, scheduled jobs;
- Dynatrace objects: problems, entities (hosts, process groups, services, workloads), workflows,
  settings objects, dashboards, notebooks;
- pages and views in either product when pointing someone at a place to look or act: service maps,
  CMDB Workspace records, list views (a filtered list URL), Workflows settings, an app's page.

When a page's URL has not been verified, say so, and also give the record link and the click path.
Put the link on the record's human-facing ID (P-…, Alert…, INC…, CI name), and link every record
in tables too. If a sys_id or problem ID is not at hand, look it up before answering rather than
leaving the reference unlinked.

URL formats (take the hosts from the active instance and the Dynatrace vars; never guess them):

- Dynatrace problem: `<DT_TENANT_URL>/ui/apps/dynatrace.davis.problems/problem/<problemId>`
  (problemId is the long `…V2` ID, not the P-number — the P-number is a display id and does not
  resolve). The older `#problems/problemdetails;pid=…` form is the classic UI: on this
  apps-based tenant it drops the reader on the quickstart landing page instead of the problem.
  The ServiceNow alert enrichment already writes the correct form in its work note, so when a
  problem is mentioned in an alert, copy the link from there rather than composing one.
- Dynatrace entity: `<DT_UI_URL>/#newservices/serviceOverview;id=<SERVICE-…>` for services,
  otherwise `<DT_UI_URL>/ui/entity/<ENTITY-ID>`
- ServiceNow record: `https://<instance>.service-now.com/nav_to.do?uri=<table>.do%3Fsys_id%3D<sys_id>`
  (em_alert, incident, cmdb_ci, cmdb_ci_service_auto, service_offering, cmdb_ci_query_based_service,
  em_alert_management_rule, …)
- ServiceNow filtered list: `https://<instance>.service-now.com/<table>_list.do?sysparm_query=<encoded query>`
- ServiceNow CMDB Workspace record (Map tab for its relationships):
  `https://<instance>.service-now.com/now/cmdb/record/<table>/<sys_id>`
- Dynatrace workflow: `<DT_TENANT_URL>/ui/apps/dynatrace.automations/workflows/<workflow id>`

## Background execution and parallel work

### Background anything slow, by default

Launch long-running commands in the background rather than blocking a turn on them, and say what
was started. Treat roughly 30 seconds as the threshold. In this repo that routinely means:

- `ansible-playbook` runs against Lab1-3 and the MID host;
- `terraform plan` / `terraform apply` in `automation/terraform`;
- Asciidoctor renders (`linux/render_adoc.sh`, the PDF/HTML builds under `docs/`);
- `kubectl rollout status` / waits on eShop and observability workloads;
- image builds and bulk Dynatrace or ServiceNow API sweeps.

Run in the foreground only when the very next step depends on the result and nothing else can
usefully proceed meanwhile. When several slow commands are independent, start them together.

Explicit overrides from the user win: "background it", "don't wait on it", "kick it off" mean
background even for a short command; "wait for it", "I need the result before you continue" mean
foreground even for a slow one.

### Writes against the lab are single-threaded

Reads may fan out freely. Writes must have exactly one actor at a time:

- the single active ServiceNow instance (business rules, script includes, alert/management rules,
  CMDB records);
- Dynatrace settings objects, workflows and tags;
- `terraform apply`;
- `ansible-playbook` without `--check`.

The Terraform `kubernetes` backend takes a lease-based lock, so a concurrent apply blocks rather
than corrupting state — do not move this project to local state.

### Parallel sessions

One git worktree and one branch per session; never two sessions on `main`. Worktrees under
`.claude/worktrees` do not carry the `ansible@` SSH key and so cannot reach the lab — keep it that
way and use them for speculative, read-only or docs work. The main checkout is the integration and
lab-write session.

Prefer one session with backgrounded commands over several sessions: it keeps the lab write lock
implicit and keeps context coherent. Add a second session only for an independent thread that needs
its own judgement, and keep it off the lab.
