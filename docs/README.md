# Global documentation (`docs/`)

This directory holds **repository-wide** documentation: concepts and runbooks that span **Ansible**, **Spark**, **observability**, **elastic-agent**, and **vars**.

**Module-specific** docs live next to their code:

| Area | Path |
|------|------|
| Observability (Elastic/Grafana stack architecture) | `observability/docs/` |
| Elasticsearch (indices, ILM, API client) | `observability/elasticsearch/docs/` |
| Grafana | `observability/grafana/docs/` |
| Elastic Agent | `specifications/elastic-agent/docs/` |
| Linux client bootstrap | `linux/docs/` |

## Entry points

| Document | Description |
|----------|-------------|
| [architecture-and-resources.md](architecture-and-resources.md) | **Lab1 / Lab2 / Lab3 roles, service placement, resource caps (target).** |
| [PROJECT_OVERVIEW.md](PROJECT_OVERVIEW.md) | Project summary, setup, Spark/Kubernetes playbooks. |
| [File_System_Architecture.md](File_System_Architecture.md) | DevOps vs Ops paths, NFS, Docker/K8s mounts. |
| [Application_Locations.md](Application_Locations.md) | Where tools and UIs live (URLs, venv, CLI). |
| [Modeling_Best_Practices.adoc(https://optimiz-my.sharepoint.com/personal/gbrooks_optimiz_ca/Documents/Documents/Technology/CSDM-CMdb/Modeling_Best_Practices.adoc) | **TPG: modeling services, tags, CSDM and queues across Dynatrace and ServiceNow** (environment-independent; HTML/PDF beside it). |

If a document applies to only one subsystem, prefer adding or linking from the **`*/docs/`** folder for that subsystem so global `docs/` stays navigable.
