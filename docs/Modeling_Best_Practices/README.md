# Observability Modeling Best Practices — moved

The TPG, its diagrams and its figures now live in SharePoint, under
**Technology / CSDM-CMdb**:

<https://optimiz-my.sharepoint.com/personal/gbrooks_optimiz_ca/Documents/Documents/Technology/CSDM-CMdb>

| Moved | What it is |
|---|---|
| `Modeling_Best_Practices.adoc` | The TPG source |
| `Modeling_Best_Practices.pdf` | Rendered PDF; `.html` is no longer maintained |
| `Queue_CSDM_Model.drawio` | A RabbitMQ queue CI's path to its Business Service Offering |
| `Queue_Runtime_CIs.drawio` | The same queue's runtime CIs, with CSDM records removed |
| `images/` | Figures rendered from the `[graphviz]` blocks in the TPG |
| `tools/` | The generators for the two draw.io diagrams |

Statements in this repository cite the TPG by number — "Statement 4.3.1",
"Commentary 5.3.1" — and those numbers refer to the SharePoint copy.

Two things to know before editing it there:

- Render with `~/repos/myenv/utils/render_adoc.sh`, which supplies
  `asciidoctor-diagram` for the `[graphviz]` blocks and the shared PDF theme.
  The `docinfo` symlink that used to sit here pointed at
  `specifications/servicenow/docs/Log_to_Incident/docinfo/`, which is still in
  this repository and still used by the Log_to_Incident document.
- `tools/*.py` are generators, not documents. They are no longer version
  controlled; a change to a diagram is no longer reviewable in a diff.
