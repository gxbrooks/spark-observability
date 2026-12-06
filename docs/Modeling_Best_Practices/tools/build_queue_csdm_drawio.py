#!/usr/bin/env python3
"""Build Queue_CSDM_Model.drawio: the CI chain that carries a RabbitMQ queue alert to a
Business Service Offering and a Business Service, and the technical chain it is chosen over.

The companion diagram, Queue_Runtime_CIs.drawio, shows the same queue's runtime CIs with no
CSDM records at all; this one shows how those runtime CIs reach the service model.

Colours are the lab's ServiceNow CSDM ramps, the same ones build_eshop_architecture_pptx.py uses:
purple for the business side, teal for the technology side, amber for dynamic CI groups, grey for
infrastructure CIs. Provenance is a border, not a fill, so a CI's CSDM role and the system that
maintains it read independently.

Usage: python3 build_queue_csdm_drawio.py [output.drawio]
"""
from __future__ import annotations

import sys
from pathlib import Path
from xml.sax.saxutils import escape

OUT = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[1] / "Queue_CSDM_Model.drawio"

# ServiceNow CSDM ramps: (fill, stroke, font)
RAMP = {
    "purple": ("#EEEDFE", "#534AB7", "#3C3489"),   # business side (BA, BS, BSO, business SI)
    "teal":   ("#E1F5EE", "#0F6E56", "#085041"),   # technology side (TMS, TMO)
    "amber":  ("#FAEEDA", "#854F0B", "#633806"),   # dynamic CI group
    "gray":   ("#F1EFE8", "#888780", "#2C2C2A"),   # infrastructure CIs
    "coral":  ("#FAECE7", "#993C1D", "#712B13"),   # Event Management records
}
# Provenance borders. Fill stays the CSDM role's colour.
PROV = {
    "spec":     ("#888780", "1", "none"),          # modelled as code (sn-sync CSDM specification)
    "sgc":      ("#1496FF", "3", "none"),          # SGC for Observability - Dynatrace SaaS
    "rabbitmq": ("#FF6600", "3", "8 4"),           # lab RabbitMQ-API discovery (broker mgmt API)
    "populator": ("#888780", "2", "4 4"),          # members written by a Service Mapping populator
}
LINE = "#73726C"
DT_BLUE = "#1496FF"
HILITE = "#534AB7"

def attr(html: str) -> str:
    """draw.io keeps a cell's HTML label inside an XML attribute, so the markup is escaped."""
    return escape(html, {'"': "&quot;"})


cells: list[str] = []
_next = [2]


def cid(prefix: str) -> str:
    _next[0] += 1
    return f"{prefix}{_next[0]}"


def node(key, title, subtitle, x, y, w, h, ramp, prov, note=""):
    fill, stroke, font = RAMP[ramp]
    pstroke, pwidth, pdash = PROV[prov]
    dash = f"dashed=1;dashPattern={pdash};" if pdash != "none" else "dashed=0;"
    label = f"<b>{escape(title)}</b>"
    if subtitle:
        label += f"<div style='font-size:9px'>{escape(subtitle)}</div>"
    if note:
        label += f"<div style='font-size:8px;color:#5F5E5A'>{escape(note)}</div>"
    style = (f"rounded=1;arcSize=8;whiteSpace=wrap;html=1;fillColor={fill};strokeColor={pstroke};"
             f"strokeWidth={pwidth};{dash}fontColor={font};fontSize=11;verticalAlign=middle;"
             f"container=0;shadow=0;")
    cells.append(
        f'<mxCell id="{key}" value="{attr(label)}" style="{style}" vertex="1" parent="1">'
        f'<mxGeometry x="{x}" y="{y}" width="{w}" height="{h}" as="geometry"/></mxCell>')
    return key


def band(key, title, x, y, w, h, stroke, fill):
    style = (f"rounded=1;arcSize=4;whiteSpace=wrap;html=1;fillColor={fill};strokeColor={stroke};"
             f"dashed=1;dashPattern=8 4;verticalAlign=top;align=left;spacingLeft=8;spacingTop=4;"
             f"fontSize=11;fontStyle=1;fontColor={stroke};container=0;")
    cells.append(
        f'<mxCell id="{key}" value="{attr(title)}" style="{style}" vertex="1" parent="1">'
        f'<mxGeometry x="{x}" y="{y}" width="{w}" height="{h}" as="geometry"/></mxCell>')


def edge(src, dst, label, colour=LINE, width=1.5, dashed=False, exit_=None, entry=None,
         style_extra="", font_size=9, label_x=None, label_y=None):
    s = (f"edgeStyle=orthogonalEdgeStyle;rounded=1;html=1;endArrow=blockThin;endFill=1;"
         f"strokeColor={colour};strokeWidth={width};fontSize={font_size};fontColor={colour};"
         f"{'dashed=1;dashPattern=6 4;' if dashed else ''}{style_extra}")
    if exit_:
        s += f"exitX={exit_[0]};exitY={exit_[1]};exitDx=0;exitDy=0;"
    if entry:
        s += f"entryX={entry[0]};entryY={entry[1]};entryDx=0;entryDy=0;"
    eid = cid("e")
    cells.append(
        f'<mxCell id="{eid}" style="{s}" edge="1" parent="1" source="{src}" target="{dst}">'
        f'<mxGeometry relative="1" as="geometry"/></mxCell>')
    if label:
        geo = '<mxGeometry relative="1" as="geometry">'
        geo += f'<mxPoint x="{label_x or 0}" y="{label_y or 0}" as="offset"/>'
        geo += '</mxGeometry>'
        cells.append(
            f'<mxCell id="{cid("l")}" value="{attr(label)}" '
            f'style="edgeLabel;html=1;align=center;verticalAlign=middle;fontSize={font_size};'
            f'fontColor={colour};labelBackgroundColor=#FFFFFF;container=0;" vertex="1" '
            f'connectable="0" parent="{eid}">{geo}</mxCell>')


def text(value, x, y, w, h, size=10, colour="#5F5E5A", bold=False, align="left"):
    style = (f"text;html=1;align={align};verticalAlign=top;whiteSpace=wrap;fontSize={size};"
             f"fontColor={colour};{'fontStyle=1;' if bold else ''}container=0;")
    cells.append(
        f'<mxCell id="{cid("t")}" value="{attr(value)}" style="{style}" vertex="1" parent="1">'
        f'<mxGeometry x="{x}" y="{y}" width="{w}" height="{h}" as="geometry"/></mxCell>')


# ---------------------------------------------------------------------------
# Title
# ---------------------------------------------------------------------------
text("RabbitMQ queue — from CI to Service Offering", 40, 20, 940, 30, size=20, colour="#2C2C2A", bold=True)
text("How the queue CI <b>Ordering</b> reaches the Business Service Offering "
     "<b>eShop Ordering - Production</b> and the Business Service <b>eShop Ordering</b>, and the "
     "technical offering it is chosen over. Runtime CIs in detail: <i>Queue_Runtime_CIs.drawio</i>. "
     "brooks-lab / optimizincdemo1, 2026-12-05.",
     40, 48, 930, 44, size=11)

# ---------------------------------------------------------------------------
# Bands
# ---------------------------------------------------------------------------
band("band_bus", "CSDM — business side", 60, 120, 330, 410, "#534AB7", "#FBFBFE")
band("band_tec", "CSDM — technology side", 620, 120, 340, 410, "#0F6E56", "#FAFDFC")
band("band_ci", "CMDB — configuration items maintained by discovery", 40, 560, 920, 260,
     "#888780", "#FCFCFA")
text("Both CSDM bands are modelled as code, from "
     "<code>specifications/servicenow/regions/brooks-lab/eshop.csdm.yaml</code>.",
     60, 536, 700, 18, size=9)

# ---------------------------------------------------------------------------
# CSDM — business side
# ---------------------------------------------------------------------------
ba = node("ba", "eShop", "cmdb_ci_business_app", 80, 146, 290, 46, "purple", "spec",
          "Business Application")
bs = node("bs", "eShop Ordering", "cmdb_ci_service", 80, 216, 290, 50, "purple", "spec",
          "Business Service")
bso = node("bso", "eShop Ordering - Production", "service_offering · Business Service",
           80, 296, 290, 54, "purple", "spec", "Business Service Offering (BSO)")
si = node("si", "eShop Ordering API", "cmdb_ci_service_by_tags", 80, 386, 290, 62, "purple", "spec",
          "Service instance · tag rule servicenow.com/service-instance = eShop-Ordering-API")

# ---------------------------------------------------------------------------
# CSDM — technology side
# ---------------------------------------------------------------------------
text("RabbitMQ is a shared platform: nothing relates it to the eShop business application.",
     636, 146, 310, 30, size=9, colour="#0F6E56")
tms = node("tms", "RabbitMQ", "cmdb_ci_service_technical", 640, 216, 300, 50, "teal", "spec",
           "Technology Management Service")
tmo = node("tmo", "RabbitMQ - Production", "service_offering · Technical Service",
           640, 296, 300, 54, "teal", "spec", "Technology Management Offering (TMO)")
dcg = node("dcg", "RabbitMQ Queues (brooks-lab)", "cmdb_ci_query_based_service", 640, 386, 300, 62,
           "amber", "spec", "Dynamic CI Group · query discovery_source=RabbitMQ-API")

# ---------------------------------------------------------------------------
# CMDB
# ---------------------------------------------------------------------------
dep = node("dep", "ordering-api", "cmdb_ci_kubernetes_deployment", 80, 600, 280, 54, "gray", "sgc",
           "SGC for Dynatrace SaaS + K8s Visibility Agent")
queue = node("queue", "Ordering", "cmdb_ci_appl_rabbitmq_queue", 440, 600, 240, 54, "gray", "rabbitmq",
             "RabbitMQ-API discovery")
broker = node("broker", "rabbit@rabbitmq", "cmdb_ci_appl_rabbitmq", 710, 716, 240, 48, "gray", "rabbitmq",
              "RabbitMQ-API discovery")
kv = node("kv", "servicenow.com/service-instance = eShop-Ordering-API", "cmdb_key_value",
          60, 716, 320, 48, "gray", "sgc", "Written by the SGC and the K8s Visibility Agent")
pubs = node("pubs", "order-processor · catalog-api · payment-processor",
            "cmdb_ci_kubernetes_deployment (publishers)", 405, 716, 285, 48, "gray", "sgc",
            "Related from Dynatrace producer spans + broker bindings")

# ---------------------------------------------------------------------------
# Edges
# ---------------------------------------------------------------------------
edge(ba, bs, "Contains::Contained by", HILITE, 1.5)
edge(bs, bso, "parent field (not a relationship)", HILITE, 1.5, dashed=True)
edge(bso, si, "Depends on::Used by", HILITE, 2.5)
edge(si, dep, "svc_ci_assoc member (tag rule)", HILITE, 2.5)
edge(dep, queue, "Depends on::Used by (consumer)", HILITE, 2.5, exit_=(1, 0.5), entry=(0, 0.5),
     label_x=-55, label_y=-14)

edge(tms, tmo, "parent field (not a relationship)", "#0F6E56", 1.5, dashed=True)
edge(tmo, dcg, "Contains::Contained by", "#0F6E56", 1.5)
edge(dcg, queue, "svc_ci_assoc member (query)", "#854F0B", 1.5, dashed=True,
     exit_=(0.5, 1), entry=(1, 0.5), label_x=-120, label_y=-12)

edge(broker, queue, "Contains::Contained by", LINE, 1.2, exit_=(0, 0.5), entry=(1, 0.9))
edge(queue, pubs, "Receives data from::Sends data to", LINE, 1.2, dashed=True,
     exit_=(0.25, 1), entry=(0.75, 0))
edge(dep, kv, "key/value on the CI", LINE, 1.0, dashed=True, exit_=(0.25, 1), entry=(0.5, 0))


# ---------------------------------------------------------------------------
# Resolution callout
# ---------------------------------------------------------------------------
band("band_res", "FindService resolution of an alert whose cmdb_ci is the queue", 40, 850, 920, 195,
     "#993C1D", "#FFFDFC")
text("<b>1.</b> findServiceInstance — the queue is a member of no tag-based service instance.<br>"
     "<b>2.</b> findConsumingServiceInstance — one <i>Depends on::Used by</i> hop to its consumer "
     "<b>ordering-api</b>, which <i>is</i> a member of <b>eShop Ordering API</b>. "
     "<i>(the hop added 2026-12-05)</i><br>"
     "<b>3.</b> findServiceOffering — <i>Depends on::Used by</i> from <b>eShop Ordering - Production</b>. "
     "→ <code>incident.service_offering</code><br>"
     "<b>4.</b> findService — the offering's <code>parent</code> field. "
     "→ <code>incident.business_service</code> = <b>eShop Ordering</b><br><br>"
     "The Dynamic CI Group path (<b>RabbitMQ Queues (brooks-lab)</b> → <b>RabbitMQ - Production</b> → "
     "<b>RabbitMQ</b>) stays reachable and is written to the alert's work note, unused: one incident "
     "carries one offering, and the lab takes the business one first.",
     60, 878, 880, 160, size=11, colour="#2C2C2A")

# ---------------------------------------------------------------------------
# Legend
# ---------------------------------------------------------------------------
band("band_leg", "Legend", 40, 1070, 920, 170, "#888780", "#FFFFFF")
for i, (title, sub, ramp, prov) in enumerate([
    ("Business side", "BA · BS · BSO · business service instance", "purple", "spec"),
    ("Technology side", "TMS · TMO", "teal", "spec"),
    ("Dynamic CI Group", "query-based, under a TMO", "amber", "spec"),
    ("Infrastructure CI", "the things that actually run", "gray", "spec"),
]):
    node(cid("lg"), title, sub, 58 + i * 226, 1098, 212, 52, ramp, prov)

text("<b>Border = who maintains the record.</b>&nbsp;&nbsp;"
     "<span style='color:#888780'>▬ thin grey</span> modelled as code (sn-sync, from the CSDM specification) &nbsp;·&nbsp; "
     f"<span style='color:{DT_BLUE}'>▬ thick blue</span> created and annotated by the SGC for Observability - Dynatrace SaaS "
     "(<code>sys_object_source</code> = SGO-Dynatrace SaaS; the K8s Visibility Agent maintains the same rows) &nbsp;·&nbsp; "
     "<span style='color:#FF6600'>▬ thick dashed orange</span> discovered by the lab's RabbitMQ-API playbook, through the broker "
     "management API and the IRE.<br>"
     "<b>Line style.</b> Solid = <code>cmdb_rel_ci</code> relationship. Dashed = not a relationship: a "
     "<code>parent</code> field, a <code>svc_ci_assoc</code> membership row, or a "
     "<code>cmdb_key_value</code> row. Thick purple = the path FindService walks to the offering.",
     58, 1160, 890, 74, size=10)

# ---------------------------------------------------------------------------
# Write
# ---------------------------------------------------------------------------
xml = (
    '<mxfile host="spark-observability" type="device">\n'
    '  <diagram name="eShop queue CI to offering" id="eshop-queue-ci">\n'
    '    <mxGraphModel dx="1600" dy="1200" grid="1" gridSize="10" guides="1" tooltips="1" '
    'connect="1" arrows="1" fold="1" page="1" pageScale="1" pageWidth="1000" pageHeight="1265" '
    'math="0" shadow="0">\n'
    '      <root>\n        <mxCell id="0"/>\n        <mxCell id="1" parent="0"/>\n'
    + "\n".join("        " + c for c in cells)
    + '\n      </root>\n    </mxGraphModel>\n  </diagram>\n</mxfile>\n'
)
OUT.write_text(xml)
print(f"wrote {OUT} ({len(cells)} cells)")
