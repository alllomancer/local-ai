---
name: terraform-terragrunt
description: Write, review and debug Terraform modules and Terragrunt configuration (HCL), including layout, state, dependencies, variables and safe change workflow. Use for any Terraform, OpenTofu or Terragrunt task.
---
# Terraform and Terragrunt

## Ground rules
- **Never plan, apply or destroy from here.** No `terraform apply`, `destroy`, `import`, `state` writes,
  and no `terragrunt plan`/`apply`/`run --all` against real environments. If the user's repo runs
  plans in CI, the plan on the pull request is the real check; say so and stop there. You write and
  review code; the pipeline changes infrastructure.
- Offline checks you may run (each asks first): `terraform fmt -check -recursive <dir>`,
  `terragrunt hcl format --check`, `terragrunt hcl validate` (check `terragrunt --help` for the
  installed version's names), and `terraform validate` only in a scratch copy where
  `terraform init -backend=false` is acceptable.
- Read the existing code first: module layout, naming, how environments are separated, provider
  and Terraform version constraints. Match them; do not introduce a new style.

## Writing Terraform
1. **Module shape:** `main.tf`, `variables.tf`, `outputs.tf`, `versions.tf`. One purpose per module.
   Inputs have `type`, `description`, and `validation` where a bad value is plausible; sensible defaults
   only when safe. Outputs only what callers need; mark secrets `sensitive = true`.
2. **Resources:** `for_each` over a map or set (stable keys) rather than `count` over a list, so removing
   one item does not shift the rest. Use `moved` blocks when renaming resources so state follows.
   `lifecycle { prevent_destroy = true }` on stateful resources (databases, buckets with data, KMS keys).
3. **Versions:** pin providers with `~>` and `required_version`; commit the lock file for root modules.
4. **State:** remote backend with locking and encryption (S3 with a lock table or native lock, or GCS);
   one state per environment and per blast-radius unit, never one giant state. No secrets in code or
   variable files; read them from a secrets manager at runtime.
5. **Dangerous changes:** anything that replaces (`-/+`) a database, disk, load balancer or IAM role,
   changes a name that forces replacement, or removes a resource. Flag these in the review notes and
   say how to avoid replacement (`moved`, `ignore_changes`, a new parallel resource, a manual import).

## Terragrunt
1. **Layout:** a root `root.hcl` (or `terragrunt.hcl`) with `remote_state`, `generate "provider"` and
   common `inputs`; per-environment folders each with an `env.hcl` read via `read_terragrunt_config`;
   leaf folders with a `terragrunt.hcl` that `include`s the root with a **labelled** block, `include "root" { path = find_in_parent_folders("root.hcl") }` (the unlabelled `include { ... }` form is deprecated; never write it) and sets `terraform { source = ... }`
   pinned to a tagged module version, never a branch.
2. **Dependencies:** use `dependency` blocks for outputs and `dependencies` for ordering; give
   `mock_outputs` with `mock_outputs_allowed_terraform_commands = ["validate", "plan"]` so
   validation works before the dependency exists. Avoid cycles; a cycle means the split is wrong.
3. **DRY without magic:** `locals` for derived values, `find_in_parent_folders()` for config lookup,
   `include` with `expose = true` to read parent locals. Keep each leaf small and readable.
4. **Review a change by its blast radius:** which units does it touch (`run --all` over a folder
   touches all below it), is the source version bumped, do inputs change in prod, is the plan
   expected to be a no-op elsewhere.

## Output
For a change: the code, then `Why`, `Risks` (replacements, ordering, state moves) and `How to verify`
(offline checks run, plus "read the plan on the pull request"). For a review: findings with file:line,
most severe first, using the same words ("will replace the database").
