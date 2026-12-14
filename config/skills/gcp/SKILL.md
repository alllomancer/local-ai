---
name: gcp
description: Design, review and troubleshoot Google Cloud architecture and configuration: projects and org policy, IAM, VPC, GKE, Cloud Run, storage, databases, logging and cost. Use for any GCP question or Terraform for Google resources.
---
# Google Cloud (GCP)

## Principles
1. **Hierarchy.** Organization, folders, projects. Projects per environment and per team; apply
   **organization policies** (disable service account key creation, restrict public IPs, restrict
   resource locations, require OS Login, uniform bucket-level access) at the folder level.
2. **IAM.** Grant roles to groups, at the lowest scope that works; prefer predefined or custom roles
   over `roles/owner` and `roles/editor`. Service accounts: one per workload, no user-managed keys; use
   **Workload Identity Federation** (for CI and other clouds) and **Workload Identity** on GKE. Review for
   `roles/iam.serviceAccountTokenCreator` and `serviceAccountUser` granted too broadly (privilege
   escalation) and for `allUsers` or `allAuthenticatedUsers` bindings.
3. **Network.** Custom-mode VPC, **Shared VPC** for multi-project, private Google access, Cloud NAT for
   egress, firewall rules by network tag or service account (not wide ranges), VPC Service Controls for
   data-exfiltration boundaries around sensitive services, Private Service Connect for managed services.
4. **Compute.** Cloud Run for stateless services (set ingress and a service identity); GKE Autopilot or
   private standard clusters with Workload Identity, network policy, and Binary Authorization when images
   must be trusted; avoid default compute service account.
5. **Data.** Cloud Storage with uniform access and public access prevention, CMEK where required;
   Cloud SQL with private IP and automated backups; BigQuery with dataset-level IAM and column policy
   tags for sensitive fields; secrets in Secret Manager.
6. **Observability and cost.** Cloud Audit Logs (Data Access logs for sensitive services), Log sinks to a
   central project, Security Command Center, budgets and alerts per project, labels for cost allocation.

## Working rules
- **Read-only CLI only**, and each call asks: `gcloud ... list`, `describe`, `get-iam-policy`,
  `gcloud config list`. Never create, update, delete, set-iam-policy, or deploy. Do not print or
  request credentials or access tokens; ask the user for the project and region.
- Name the service and setting precisely. Use `@web`/`@websearch` for current quotas, prices and
  new features, and mark anything from memory as possibly out of date.
- For Terraform on Google, also follow the `terraform-terragrunt` skill (provider `google` and
  `google-beta`, project and region passed explicitly, `google_project_iam_member` rather than the
  authoritative `_binding`/`_policy` unless you mean to remove everyone else).

## Output
Recommendation, reasoning, then the checklist or config. For a review: findings by risk with the
project or resource, why it matters, and the fix.
