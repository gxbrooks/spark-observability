#!/usr/bin/env python3
"""Build Queue_Runtime_CIs.drawio: the runtime CIs around one RabbitMQ queue, with every CSDM
record left out.

The companion diagram, Queue_CSDM_Model.drawio, shows how these same CIs reach a Business Service
Offering. This one answers the prior question — what the CMDB actually holds about the queue once
the service model is set aside — so the two can be read side by side.

Content is the live graph around the Ordering queue on brooks-lab / optimizincdemo1, read
2026-12-05: 59 CIs and 72 relationships within two hops, with CSDM classes and Service Mapping's
endpoint by-products filtered out. Repeated sets (ReplicaSets, pods, sibling queues) are collapsed
into one box with a count, because the shape matters more than the instances.

Usage: python3 build_queue_runtime_drawio.py [output.drawio]
"""
from __future__ import annotations

import sys
from pathlib import Path
from xml.sax.saxutils import escape

OUT = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[1] / "Queue_Runtime_CIs.drawio"

RAMP = {
    "queue":  ("#FAEEDA", "#633806"),   # broker objects
    "k8s":    ("#F1EFE8", "#2C2C2A"),   # Kubernetes objects
    "host":   ("#E1F5EE", "#085041"),   # hosts and clusters
}
PROV = {
    "sgc":      ("#1496FF", "3", "none"),   # SGC for Observability - Dynatrace SaaS
    "rabbitmq": ("#FF6600", "3", "8 4"),    # lab RabbitMQ-API discovery
}
LINE = "#73726C"
HILITE = "#534AB7"

cells: list[str] = []
_n = [2]


def attr(html: str) -> str:
    return escape(html, {'"': "&quot;"})


def cid(prefix: str) -> str:
    _n[0] += 1
    return f"{prefix}{_n[0]}"


def node(key, title, cls, x, y, w, h, ramp, prov, note=""):
    fill, font = RAMP[ramp]
    stroke, width, dash = PROV[prov]
    # "<br>" in a title is kept as a line break; everything else is escaped.
    label = f"<b>{escape(title).replace('&lt;br&gt;', '<br>')}</b>"
    label += f"<div style='font-size:9px'>{escape(cls)}</div>"
    if note:
        label += f"<div style='font-size:8px;color:#5F5E5A'>{escape(note)}</div>"
    style = (f"rounded=1;arcSize=8;whiteSpace=wrap;html=1;fillColor={fill};strokeColor={stroke};"
             f"strokeWidth={width};{'dashed=1;dashPattern=' + dash + ';' if dash != 'none' else 'dashed=0;'}"
             f"fontColor={font};fontSize=11;verticalAlign=middle;container=0;")
    cells.append(f'<mxCell id="{key}" value="{attr(label)}" style="{style}" vertex="1" parent="1">'
                 f'<mxGeometry x="{x}" y="{y}" width="{w}" height="{h}" as="geometry"/></mxCell>')
    return key


def band(key, title, x, y, w, h, stroke, fill):
    style = (f"rounded=1;arcSize=4;whiteSpace=wrap;html=1;fillColor={fill};strokeColor={stroke};"
             f"dashed=1;dashPattern=8 4;verticalAlign=top;align=left;spacingLeft=8;spacingTop=4;"
             f"fontSize=11;fontStyle=1;fontColor={stroke};container=0;")
    cells.append(f'<mxCell id="{key}" value="{attr(title)}" style="{style}" vertex="1" parent="1">'
                 f'<mxGeometry x="{x}" y="{y}" width="{w}" height="{h}" as="geometry"/></mxCell>')


def edge(src, dst, label, colour=LINE, width=1.4, dashed=False, exit_=None, entry=None,
         label_x=0, label_y=0):
    s = (f"edgeStyle=orthogonalEdgeStyle;rounded=1;html=1;endArrow=blockThin;endFill=1;"
         f"strokeColor={colour};strokeWidth={width};fontSize=9;fontColor={colour};"
         f"{'dashed=1;dashPattern=6 4;' if dashed else ''}")
    if exit_:
        s += f"exitX={exit_[0]};exitY={exit_[1]};exitDx=0;exitDy=0;"
    if entry:
        s += f"entryX={entry[0]};entryY={entry[1]};entryDx=0;entryDy=0;"
    eid = cid("e")
    cells.append(f'<mxCell id="{eid}" style="{s}" edge="1" parent="1" source="{src}" '
                 f'target="{dst}"><mxGeometry relative="1" as="geometry"/></mxCell>')
    if label:
        cells.append(
            f'<mxCell id="{cid("l")}" value="{attr(label)}" style="edgeLabel;html=1;align=center;'
            f'verticalAlign=middle;fontSize=9;fontColor={colour};labelBackgroundColor=#FFFFFF;'
            f'container=0;" vertex="1" connectable="0" parent="{eid}">'
            f'<mxGeometry relative="1" as="geometry"><mxPoint x="{label_x}" y="{label_y}" '
            f'as="offset"/></mxGeometry></mxCell>')


def text(value, x, y, w, h, size=10, colour="#5F5E5A", bold=False):
    style = (f"text;html=1;align=left;verticalAlign=top;whiteSpace=wrap;fontSize={size};"
             f"fontColor={colour};{'fontStyle=1;' if bold else ''}container=0;")
    cells.append(f'<mxCell id="{cid("t")}" value="{attr(value)}" style="{style}" vertex="1" '
                 f'parent="1"><mxGeometry x="{x}" y="{y}" width="{w}" height="{h}" '
                 f'as="geometry"/></mxCell>')


# ---------------------------------------------------------------------------
text("RabbitMQ queue — runtime CIs", 40, 20, 900, 30, size=20, colour="#2C2C2A", bold=True)
text("Everything the CMDB holds about the order-management queue <b>Ordering</b> and the workloads "
     "around it, with every CSDM record removed. Service model: <i>Queue_CSDM_Model.drawio</i>. "
     "Live graph, brooks-lab / optimizincdemo1, 2026-12-05.",
     40, 48, 900, 44, size=11)

band("band", "CMDB — runtime configuration items (no CSDM records)", 40, 110, 1120, 460,
     "#888780", "#FCFCFA")

ns = node("ns", "eshop", "cmdb_ci_kubernetes_namespace", 70, 150, 210, 46, "k8s", "sgc")
cluster = node("cl", "brooks-lab", "cmdb_ci_kubernetes_cluster", 330, 150, 210, 46, "host", "sgc")
ksvc = node("ksvc", "ordering-api", "cmdb_ci_kubernetes_service", 600, 150, 210, 46, "k8s", "sgc")

dep = node("dep", "ordering-api", "cmdb_ci_kubernetes_deployment", 320, 272, 250, 58, "k8s", "sgc",
           "the queue's consumer")
queue = node("q", "Ordering", "cmdb_ci_appl_rabbitmq_queue", 690, 272, 210, 58, "queue", "rabbitmq",
             "the order-management queue")
broker = node("br", "rabbit@rabbitmq", "cmdb_ci_appl_rabbitmq", 940, 272, 200, 58, "queue", "rabbitmq")
host = node("h", "lab2", "cmdb_ci_linux_server", 940, 400, 200, 46, "host", "sgc")

rs = node("rs", "ordering-api-7fc5cb46dd  + 4 more", "cmdb_ci_kubernetes_replicaset × 5",
          70, 390, 210, 58, "k8s", "sgc", "older rollouts' ReplicaSets persist")
pods = node("pods", "ordering-api-7fc5cb46dd-*", "cmdb_ci_kubernetes_pod × 2", 70, 492, 210, 58,
            "k8s", "sgc", "replaced on every rollout")
others = node("oq", "Basket · Catalog · Ordering.webapp<br>PaymentProcessor · Webhooks",
              "cmdb_ci_appl_rabbitmq_queue × 5", 320, 470, 250, 70, "queue", "rabbitmq",
              "ordering-api publishes to these")
pubs = node("pub", "order-processor · catalog-api<br>payment-processor",
            "cmdb_ci_kubernetes_deployment × 3", 660, 470, 270, 70, "k8s", "sgc",
            "publish to the Ordering queue")

# --- the two edges that carry the queue's identity -------------------------
edge(dep, queue, "Depends on::Used by", HILITE, 2.5, exit_=(1, 0.5), entry=(0, 0.5), label_y=-16)
edge(broker, queue, "Contains::Contained by", LINE, 1.4, exit_=(0, 0.5), entry=(1, 0.5), label_y=-12)

# --- the rest of the runtime graph -----------------------------------------
edge(ns, dep, "Contains::Contained by", LINE, 1.2, exit_=(0.5, 1), entry=(0, 0.3))
edge(dep, cluster, "Hosted on::Hosts", LINE, 1.2, exit_=(0.5, 0), entry=(0.5, 1))
edge(ksvc, dep, "Provided By::Provides", LINE, 1.2, exit_=(0.5, 1), entry=(0.85, 0),
     label_x=-40, label_y=10)
edge(dep, rs, "Owns::Owned by", LINE, 1.2, exit_=(0, 0.7), entry=(0.5, 0))
edge(dep, pods, "Instantiates::Instantiated by", LINE, 1.2, exit_=(0.15, 1), entry=(1, 0.3))
edge(others, dep, "Receives data from::Sends data to", LINE, 1.2, dashed=True,
     exit_=(0.5, 0), entry=(0.5, 1))
edge(queue, pubs, "Receives data from::Sends data to", LINE, 1.2, dashed=True,
     exit_=(0.5, 1), entry=(0.5, 0))
edge(broker, host, "Runs on::Runs", LINE, 1.2, exit_=(0.5, 1), entry=(0.5, 0))

# ---------------------------------------------------------------------------
band("reading", "How to read it", 40, 600, 1120, 195, "#993C1D", "#FFFDFC")
text("<b>The queue has exactly two identity-bearing neighbours.</b> Its broker <i>Contains</i> it, "
     "and its consumer <b>ordering-api</b> <i>Depends on</i> it. The consumer edge is the one the "
     "service model rides on: the queue belongs to no application service map of its own, so "
     "<code>FindService</code> hops to <b>ordering-api</b> and resolves <i>its</i> service "
     "instance instead (<i>Queue_CSDM_Model.drawio</i>).<br>"
     "<b>Publishers point the other way.</b> <i>Receives data from::Sends data to</i> has the queue "
     "as parent, so impact analysis never mistakes a publisher for a consumer. The same workload "
     "appears on both sides of the broker: <b>ordering-api</b> consumes <b>Ordering</b> and "
     "publishes to five sibling queues.<br>"
     "<b>Nothing here is modelled by hand.</b> Two discovery sources maintain the whole graph — the "
     "SGC for Dynatrace SaaS for the Kubernetes and host CIs, and the lab's RabbitMQ-API playbook "
     "for the broker and its queues. The publisher edges are the one join of the two: Dynatrace "
     "producer spans give the exchange and routing key, the broker's bindings resolve them to "
     "queues.<br>"
     "<b>Reconciliation lag is visible.</b> Five ReplicaSet CIs survive for one Deployment that has "
     "had one replica throughout; the connector adds each rollout's ReplicaSet and is slow to "
     "retire the old ones. Read ReplicaSet and pod CIs as a history, not an inventory.",
     60, 628, 1080, 160, size=11, colour="#2C2C2A")

band("leg", "Legend", 40, 825, 1120, 150, "#888780", "#FFFFFF")
node(cid("lg"), "Broker object", "queue, exchange, broker", 60, 853, 250, 46, "queue", "rabbitmq")
node(cid("lg"), "Kubernetes object", "namespace, workload, pod, service", 330, 853, 250, 46, "k8s", "sgc")
node(cid("lg"), "Host or cluster", "where it runs", 600, 853, 250, 46, "host", "sgc")
text("<b>Border = who maintains it.</b> "
     "<span style='color:#1496FF'>▬ thick blue</span> SGC for Observability - Dynatrace SaaS &nbsp;·&nbsp; "
     "<span style='color:#FF6600'>▬ thick dashed orange</span> the lab's RabbitMQ-API playbook, "
     "through the broker management API and the IRE.<br>"
     "<b>Line style.</b> Every line here is a <code>cmdb_rel_ci</code> relationship, drawn parent → "
     "child. Dashed marks the messaging direction (<i>Receives data from</i>), whose parent is the "
     "queue rather than the workload. Thick purple is the consumer edge the service model depends on.",
     60, 911, 1080, 58, size=10)

xml = ('<mxfile host="spark-observability" type="device">\n'
       '  <diagram name="Queue runtime CIs" id="queue-runtime-cis">\n'
       '    <mxGraphModel dx="1600" dy="1200" grid="1" gridSize="10" guides="1" tooltips="1" '
       'connect="1" arrows="1" fold="1" page="1" pageScale="1" pageWidth="1200" pageHeight="1000" '
       'math="0" shadow="0">\n      <root>\n        <mxCell id="0"/>\n'
       '        <mxCell id="1" parent="0"/>\n'
       + "\n".join("        " + c for c in cells)
       + '\n      </root>\n    </mxGraphModel>\n  </diagram>\n</mxfile>\n')
OUT.write_text(xml)
print(f"wrote {OUT} ({len(cells)} cells)")
