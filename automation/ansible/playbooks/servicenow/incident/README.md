# Log-to-Incident ServiceNow automation playbooks

Deploy Dynatrace (SGC / **SGO-Dynatrace**) → Event Management → ITSM using:
OpenPipeline `sn-*` tags → Automated grouping on `metric_name` + `cmdb_ci` →
**enrich BRs** (`sn-impact`/`sn-urgency`; log alert CI = **service instance**;
K8s dash-key CI for infra) →
**EvtMgmtIncidentHandler** / **EvtMgmtCustomIncidentPopulator** remain for
enrich and for any Flow that still calls Create incident from Alert.
Incident **create** is OOTB AMR **SGO-Dynatrace** (log and metric).

## Event Management layers (who creates what)

| Layer | Who | Creates? | Filter guidance |
| ----- | --- | -------- | --------------- |
| Ingest | SGO webhook | **`em_event`** insert/update (`message_key` = ProblemID) | n/a |
| Event rule (manual EM UI) | EM | Does **not** create the event. Marks events **Ready** | `source=SGO-Dynatrace` only — include Warning (4) and OK/clear (5) so alerts open and close. |
| Alert rule (manual EM UI) | EM | **Creates/updates `em_alert`**; closes on clear updates | `source=SGO-Dynatrace` (legacy receiver; the brooks-lab push connector creates alerts itself) |
| Create AMR `SGO-Dynatrace` | L2I | **Creates/correlates `incident`** | `severity<=3`, not Secondary, not maintenance, CI bound |

Do **not** put `severity<=3` on the Event → Ready rule. That blocks RESOLVED/OK clears from reaching alert processing and also prevents Warning infra events from becoming alerts. `severity<=3` is the **incident promotion** gate only (AMR `SGO-Dynatrace`).

## Create path (OOTB AMR SGO-Dynatrace)

AMR **SGO-Dynatrace** with OOTB subflow **Create Incident** (not the SGC
**SGO-Dynatrace Alert Subflow**) creates incidents for log and metric alerts:

`source=SGO-Dynatrace^maintenance=false^incidentISEMPTY^severity<=3^correlation_group!=Secondary^parentISEMPTY^cmdb_ciISNOTEMPTY`

*Alert changes to filter.* `evt_mgmt.avoid_int_enabled` waits for the grouping
job; the filter still excludes Secondaries.

Virtual Automated/Tag groups use source **Group Alert**. AMR **Create Incident
for Primary Alert** (`source=Group Alert^maintenance=false^incidentISEMPTY`)
tickets those primaries.

BR `em-alert-create-log-incident` is retired: `deploy.yml` no longer manages it
(deactivate it once with the ephemeral `incident/tmp/` play if an instance still
has it active). Reserved AMR
**L2I Create Incident CRITICAL_LOG_EVENT** stays **inactive**.

## Why all-kebab `sn-*` keys (`sn-service-instance`, not `sn-service_instance`)

TBAC reads `additional_info` via a **dot-path** into JSON, e.g.
`ProblemDetailsJSON.rankedEvents[0].customProperties.sn-log-signature`.
Each `.` is a nested-object step, so **dots in the property name break TBAC**.

Lab convention for Dynatrace custom event properties that ServiceNow reads:

| Form | Verdict |
|------|---------|
| `sn.service_instance` | Don't (dots) |
| `sn-service-instance` | Prefer (all kebab) |
| `sn_service_instance` | Avoid here (all-snake not our standard) |
| `sn-service_instance` | Avoid (mixed `-` and `_`) |

## Playbooks

| Playbook | Purpose |
| -------- | ------- |
| `deploy.yml` | Upsert Script Includes, enrich BRs, grouping properties, SGO-Dynatrace AMR |
| `test.yml` | Assert recent SGO-Dynatrace events/alerts and spark-client incidents |
| `diagnose.yml` | Open SGO-Dynatrace alerts, log incidents; includes all `test.yml` checks |

## Active artifacts (after deploy)

| Name | Role |
| ---- | ---- |
| `ResolveApplicationService` | SI resolve helpers (`sn-service-instance`, `k8s-workload-name`, …); `enrichSgoRecord` |
| `EvtMgmtCustomIncidentPopulator` | L2I: incident CI = SI; correlate by SI + `sn-log-signature` |
| `L2IIncidentFromAlert` | Helper → `EvtMgmtIncidentHandler` (job / reprocess) |
| BR `em-event-enrich-sgo` / `em-alert-enrich-sgo` | Before insert/update: stamp `sn-impact`/`sn-urgency`; log CI = service instance; queue CI = RabbitMQ queue; else K8s dash-key CI; custom alerts (logs, queues) take severity from `sn-impact`/`sn-urgency` while open (both connectors map CUSTOM_ALERT to OK/Info) |
| BR `em-alert-create-log-incident` | **Retired, not managed by deploy** (inactive). Replaced by AMR `SGO-Dynatrace` |
| TBAC `L2I short Log4j2 SI + signature` | **Inactive.** Log grouping is Automated `metric_name` + `cmdb_ci` |
| AMR `L2I Create Incident CRITICAL_LOG_EVENT` | **Inactive** (reserved) |
| AMR `SGO-Dynatrace` | **Active.** Log + metric; OOTB **Create Incident** subflow; non-secondary; not maintenance; CI bound; `severity<=3` |
| Correlation rule `L2I Same CI and metric_name` | **Active.** Rule-based: same `cmdb_ci` + same `metric_name` |
| AMR `Create Incident for Primary Alert` | **Active** for `source=Group Alert` only |

## OpenPipeline tags (must be present on Davis events)

| Tag | Purpose |
| --- | ------- |
| `sn-event-kind=CRITICAL_LOG_EVENT` | Gate for incident create |
| `sn-log-signature` | Class:Line; also stamped as `metric_name=Log-Error:{signature}` |
| `sn-log-class` / `sn-log-line` | Parsed parts |
| `sn-environment` | Partition (no cross-env grouping) |
| `sn-service-instance` | Service instance clustering / resolve key |
| `sn-pipeline` | OpenPipeline customId |
| `sn-impact` | Incident impact (1=High, 2=Medium, 3=Low). DT stamps logs/CPU; SN enrich maps OOTB `ProblemSeverity` |
| `sn-urgency` | Incident urgency (same scale). Repeats of the same SI+signature bump urgency. SN **Data Lookup** calculates **priority** from impact × urgency (not set in L2I code) |
| `k8s-pod-name` | Dash alias of `k8s.pod.name` (TBAC-safe). Pod CI lookup |
| `k8s-workload-name` | Dash alias of `k8s.workload.name`. Deployment/workload CI lookup |
| `k8s-workload-kind` | `deployment` / `statefulset` / `daemonset` / `cronjob` / `job` |
| `k8s-cronjob-name` / `k8s-job-name` | CronJob / Job CI lookup when those dimensions are present |
| `k8s.pod.name` | Platform dotted key (JSON bracket in SI; do not put in TBAC keys) |

**Alert severity vs incident priority (current, not redesigned):** `em_alert.severity` is SGO’s 1–5 map of Dynatrace `ProblemSeverity` (this instance: `ERROR`→Major/2, `RESOURCE_CONTENTION`→Warning/4). `incident.priority` is OOTB Data Lookup from `incident.impact` × `incident.urgency`, which the populator copies from `sn-*`. **Only** AMR `SGO-Dynatrace` requires `severity<=3` (Warning alerts may exist; they do not auto-incident). See `specifications/servicenow/docs/Log_to_Incident/SGO-Dynatrace_Enhancements.md` for the mapping table and per-context payload attributes.

Standalone custom log source still stamps OneAgent `service_instance`; OpenPipeline maps it to `sn-service-instance`.

## Change-window maintenance (OOTB + Affected CIs)

OOTB **CI in Change Window** (`ImpactManager.getCisInActiveChangeWindow()`) is
the product path. Deploy re-asserts it **active**. It marks only
`change.cmdb_ci`. ServiceNow Event Management describes the OOTB gates as:

1. Change state is **Scheduled** (`-2`) or **Implement** (`-1`). **New (`-5`)
   does not qualify** (OOTB does not mark the primary CI in New).
2. `approval=approved`, not on hold.
3. Now is inside the **planned** `start_date`…`end_date` window **or** the
   **actual** `work_start`…`work_end` window (open-ended while `work_end` is
   empty after Implement sets `work_start`).
4. `cmdb_ci` is populated.

It does **not** mark Affected CIs (`task_ci`). That is a product gap; industry
practice is a second non-advanced rule on `task_ci` / `ci_item`. Deploy upserts
`specifications/servicenow/integrations/incident/em_maintenance_rule_affected_cis.json`
(**Affected CIs in Change Window**) with the **same** approval / hold /
Scheduled/Implement / planned-**or**-actual time gates. Advanced `findCisInMaint()` scripts are easy
to drop (wrong return type). The Maintenance Calculator job must be running
(~1 min). Proof is `em_impact_maint_ci.ci_id` (not `ci`). AMR filters already
require `maintenance=false`.

One-time cleanups (for example, deactivating a leftover rule named
**L2I Affected CIs in Change Window**) belong in this directory's `tmp/`
play, not in `deploy.yml`. Git ignores `tmp/`.

The stress driver (`run-stress.sh -cr MINUTES`) creates a **Standard** change,
walks New → Scheduled → Implement (`work_start` set), and moves to **Review**
when the window ends or the suite stops. Normal changes cannot jump to
Implement from REST (assignment-group approval). The change is created on the active instance, which
`create-sn-change-window.py` derives from the enabled brooks-lab Dynatrace
notification (`servicenow/sn_active_instance.py`; `SN_TARGET=<id>` overrides).
It fails when no instance is active. `--close` uses the instance the change was
opened on.

Event Management does **not** update CI `operational_status` or CSDM
`life_cycle_stage`. Confirm suppression on `em_impact_maint_ci` /
`em_alert.maintenance`, not CI history.

## Usage

Every playbook takes `-e target=demo1|demo3` (default: the active instance); see
[../README.md](../README.md#target-instance--e-target).

`deploy.yml` changes **instance-wide** Event Management behaviour, not just
brooks-lab rows: EM properties (`evt_mgmt.avoid_int_enabled`,
`sn_em_ai.evt_mgmt.disable_lists_auto_refresh`), Automated grouping
(`sa_analytics.agg.*`), the OOTB AMR **Create Incident for Primary Alert** (all
Group Alerts), the OOTB Script Include `EvtMgmtCustomIncidentPopulator`, and the
change-window maintenance rules. It runs on whichever instance is active, Demo3
included (the earlier Demo3 hold was lifted 2026-11-24), and those instance-wide
settings stay on an instance after a switch away; see
[Multi_Target_ServiceNow.md](../../../../../specifications/servicenow/docs/Multi_Target_ServiceNow.md). `diagnose.yml` is read-only and runs on
any target; `test.yml` runs only against the active instance. `deploy.yml` with another
target switches the lab to that instance first.

```bash
cd automation/ansible
ansible-playbook -i inventory.yml playbooks/servicenow/incident/deploy.yml -e @../vars/secrets.yaml -e target=demo1
ansible-playbook -i inventory.yml playbooks/servicenow/sgc/sources/dynatrace/events/deploy.yml -e @../vars/secrets.yaml
```

## brooks-lab connector marker and service resolution (2026-11-26)

**Connector marker.** Demo1 is shared, and alert `source` does not identify brooks-lab: some
SGO-Dynatrace events open alerts whose source reads `Dynatrace`, the source other teams' Dynatrace
connectors use. Root cause not found; no event rule, mapping rule or alert script sets it.
`BrooksLabConnector` therefore identifies brooks-lab at the event: an event on the SGO-Dynatrace
receiver carrying one of our SGC connection ids as `ConnectionId` gets
`event_class = brooks-lab` (properties `brooks_lab.connector.*`, set from `common/vars.yml`). Every
brooks-lab rule filters on that class:

- the SGO-Dynatrace alert management rule and the Create Incident for Primary Alert rule (group
  alerts get the class when one of our alerts joins them);
- both TBAC definitions, the same-CI correlation rule, and the reserved log-incident rule;
- the enrichment business rules and `ResolveApplicationService`.

Other teams' rules are tied to their own connector's class the same way. For example, Katie's
Dynatrace rules filter on `event_class=Optimiz - Demo`.

**Service resolution.** `FindService` (script include) implements the design's findService
pipeline. When a brooks-lab alert gets its incident, business rule `em-alert-find-service` (async)
runs:

    service = findService(alert, incident,
      findServiceOffering(alert, incident,
        findServiceInstance(alert, ci) || findDynamicCIGroup(alert, ci)))

It sets the incident's `service_offering` and `business_service`, and writes the decision trail as
one work note on the alert and on the incident. Verified paths:

| Alert CI | Resolution |
|---|---|
| Deployment | service instance → business offering → business service |
| RabbitMQ queue | consumer Deployment → its service instance → business offering → business service |
| Cluster | Dynamic CI Group → Kubernetes Platform |
| Service instance itself | business offering → business service |
| No CSDM home | `snow_service_offering` / `snow_business_service` alert tags |

**The queue's consumer hop (2026-12-05).** A queue CI is a member of the Dynamic CI Group
`RabbitMQ Queues (brooks-lab)` and of nothing else, so every queue incident used to land on the
technical offering `RabbitMQ - Production`. `findConsumingServiceInstance` adds one
`Depends on::Used by` hop from the alert's CI to the CIs that depend on it — for a queue, the
consumer workload RabbitMQ discovery related to it — and resolves that CI's service instance
instead. `Ordering` therefore reaches `ordering-api` → `eShop Ordering API` →
**eShop Ordering - Production** → **eShop Ordering**. Publishers
(`Receives data from::Sends data to`) are not followed: the workload that drains a queue owns its
backlog, and a queue has many publishers but one consumer. The hop runs only when the CI itself is
in no modelled service instance, so Deployment and service-instance alerts are unchanged, and the
Dynamic CI Group path still answers for CIs with no consumer. The technical offering that was
passed over is written to the alert's work note, unused, as the input to the multiple-offerings
work. Diagrams: Queue_CSDM_Model.drawio (SharePoint: Technology/CSDM-CMdb) (the path to the
offering) and `Queue_Runtime_CIs.drawio` (the same queue's runtime CIs).

Service instances that belong to no offering (Dynatrace-generated calculated services such as
"My web application") are skipped and logged, so they cannot block the Dynamic CI Group path.

## Log alert lifecycle, severity, joins and duplicates (2026-11-28)

**Log alerts open and close with their lines.** Each log pipeline sets
`dt.davis.timeout: 60` (minutes; `dt.davis.event_timeout`, used before, is not read by Davis and left every log event on the 15-minute default): a matching line opens the Davis event (and problem), every repeat
within the hour keeps it open, and it closes one hour after the last line. The alert closes with
it; the incident stays open for the assignee. Before this change enrich rewrote every close to
Major/Open ("durable log"), so log alerts never closed.

**Severity from `sn-impact`/`sn-urgency`.** Both Dynatrace connectors map the CUSTOM_ALERT
category (log alerts, eShop queue metric events) to OK/Info (5), below the incident gate
(`severity<=3`). `applySeverityFromSnTags` sets the alert severity to min(`sn-impact`,
`sn-urgency`) (1 Critical, 2 Major, 3 Minor) while the problem is open; a closing update is left
alone. A queue backlog alone now opens an incident.

**Service instance from the workload.** Spark and eShop pod templates carry
`metadata.dynatrace.com/sn-service-instance` (mirror of the `servicenow.com/service-instance`
label); Dynatrace copies it onto every log record as `sn-service-instance`, and the log pipelines
use it before their pod-name/workload fallback.

**Joining an open incident fills its service.** When a repeat log signature joins an open
incident (`EvtMgmtCustomIncidentPopulator`), FindService runs on that incident too, so an incident
opened without a service offering gets one. (The handler saves the alert without business rules,
so `em-alert-find-service` never saw these joins.) `applyOpenIncidentJoin` never picks the alert
itself as the open primary.

**No second incident for a group.** When a ticketed alert joins an Automated group,
`BrooksLabConnector.stampGroupOf` attaches the group alert to the member's incident in the same
update that gives the group our class, so **Create Incident for Primary Alert**
(`incidentISEMPTY`) skips it.

**Event path.** Besides the legacy SGO-Dynatrace receiver, events from the brooks-lab push
connector instance (source `Dynatrace`, event_class `brooks-lab`, payload `sn_source=dynatrace`)
are brooks-lab's. They come from the Dynatrace workflow (see
`../sgc/sources/dynatrace-saas/README.md`); its payload is flat (`flattened.davis_problem.*`) with
the problem's Davis event properties (`sn-*`, `k8s-*`) as top-level keys, which the enrichment
reads in place of `ProblemDetailsJSON.rankedEvents[0].customProperties`.
