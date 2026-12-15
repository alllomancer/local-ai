---
name: aws
description: Design, review and troubleshoot AWS architecture and configuration: IAM, VPC and networking, compute, storage, databases, logging, cost and security. Use for any AWS question, Terraform for AWS resources, or IAM policy review.
---
# AWS

## Principles
1. **Account and identity first.** Separate accounts per environment (AWS Organizations), SSO or
   short-lived roles for humans, roles (not users with keys) for workloads. No long-lived access keys.
2. **IAM least privilege.** Specific actions and resource ARNs, conditions (`aws:SourceVpce`,
   `aws:PrincipalOrgID`, `aws:RequestTag`), and no `"Action": "*"` with `"Resource": "*"`. Read
   policy JSON for: wildcards, `iam:PassRole` without a resource limit, `sts:AssumeRole` trust that is too
   broad (a whole account instead of a named role), and `NotAction`.
3. **Network.** Ports 80 and 443 open to `0.0.0.0/0` on an internet-facing load balancer
   (ALB/NLB) are expected, not a finding; the finding is when the application or database behind it
   is open to the world instead of to the load balancer's security group, or when an admin or
   database port (22, 3389, 5432, 3306, 6379...) is open to `0.0.0.0/0`. Private subnets for workloads, public only for load balancers and NAT. Security groups
   reference other groups, not wide CIDRs; no `0.0.0.0/0` on admin ports; use VPC endpoints for
   S3, DynamoDB and other services to keep traffic off the internet.
4. **Data.** S3: block public access at the account level, default encryption with KMS, versioning
   and lifecycle rules, bucket policies that require TLS. RDS/Aurora: encrypted, private, backups, deletion protection,
   multi-AZ when availability matters. Secrets in Secrets Manager or SSM Parameter Store, never in
   environment variables baked into images.
5. **Observability.** CloudTrail (organisation trail, log file validation), Config, GuardDuty, VPC flow logs
   where needed, CloudWatch alarms on what matters; log retention set on purpose.
6. **Reliability and cost.** Multi-AZ by default for production, tested backups, quotas known, tags for cost
   allocation, and a note on what is the biggest cost driver (NAT data, cross-AZ traffic, idle resources).

## Working rules
- **Read-only CLI only**, and each call asks: `aws sts get-caller-identity`, `describe-*`, `list-*`,
  `get-*`. Never create, modify, delete, attach, put, or run anything that changes an account.
  Do not request or print credentials; if a command needs a profile or region, ask the user.
- Cite the service and the setting by name so the user can verify it in the console or docs. Use
  `@web`/`@websearch` for current limits, prices and new features, and mark anything from memory as
  possibly out of date (AWS changes fast).
- For Terraform on AWS, also follow the `terraform-terragrunt` skill.

## Output
Recommendation first, then the reasoning in a few lines, then a checklist or the config. For a
review: findings ordered by risk with the resource, why it matters, and the fix.
