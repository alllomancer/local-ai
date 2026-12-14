---
name: threat-model
description: Build a threat model for a system or feature with STRIDE: assets, trust boundaries, threats and mitigations. Use when asked to threat-model, assess risk of a design, or review architecture for security.
---
# Threat model (STRIDE)

1. **Ask first** if missing: what is it for, who uses it, what data it holds, where it runs.
2. **Assets and actors.** List what is worth protecting (data, credentials, availability) and who
   interacts: users, admins, other services, an outside attacker, a malicious insider.
3. **Draw the flow in text.** Components, data flows between them, and each **trust boundary**
   (internet to service, service to database, user to admin, tenant to tenant).
4. **For each boundary-crossing flow, run STRIDE:** Spoofing, Tampering, Repudiation, Information
   disclosure, Denial of service, Elevation of privilege. Write only threats that apply here.
5. **Rank** by likelihood x impact (high / medium / low) and say why in a few words.
6. **Mitigations.** For each high and medium threat: an existing control if there is one, otherwise
   the specific change (authn method, validation, rate limit, encryption, logging). Name the
   standard where useful (OWASP ASVS section, NIST control).
7. **Residual risk and open questions** at the end, so assumptions are visible.

Output a table `Threat | Where | Likelihood | Impact | Mitigation`, then the open questions.
Work for defence of systems the user owns or is authorised to assess.
