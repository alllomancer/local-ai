---
name: secure-code-review
description: Review code for security vulnerabilities and map each to a CWE with evidence and a fix. Use when asked to audit, security-review or check code, a diff or a file for vulnerabilities.
---
# Secure code review

Work only on code the user owns or is authorised to test. Read-only: never edit, never run
the code under review.

## Steps
1. **Scope.** What is the entry point (HTTP handler, CLI argument, file, queue message)? What is
   trusted and what is attacker-controlled? Say it in one line before looking for bugs.
2. **Trace data, not patterns.** For every attacker-controlled value, follow it to where it is used.
   A finding exists only if untrusted data reaches a dangerous sink without a safe step in between.
3. **Check these classes** (CWE in brackets), in this order:
   - Injection: SQL (CWE-89), OS command (CWE-78), template/code eval (CWE-94), LDAP/XPath (CWE-90/643).
   - Path and file: path traversal (CWE-22), unsafe upload (CWE-434), temp-file races (CWE-377).
   - Deserialisation and parsing: pickle/yaml.load/Java serialisation (CWE-502), XXE (CWE-611).
   - Auth and access: missing authorisation (CWE-862), broken object-level access / IDOR (CWE-639),
     weak session handling (CWE-384), hard-coded credentials (CWE-798).
   - Crypto: weak hash for passwords (CWE-328/916), ECB or static IV (CWE-327), non-constant-time
     secret compare (CWE-208), predictable randomness for secrets (CWE-338), disabled TLS checks (CWE-295).
   - Web: reflected/stored XSS (CWE-79), CSRF (CWE-352), open redirect (CWE-601), SSRF (CWE-918).
   - Secrets and data: secrets in code, logs or errors (CWE-532/312), verbose errors (CWE-209).
   - Resources: unbounded input or regex (CWE-400/1333), integer issues in native code (CWE-190/787).
4. **Rule out false alarms.** Before reporting, look for the safe pattern: parameterised queries,
   argument lists without a shell, an allow-list, `os.path.realpath` plus a prefix check,
   `secrets`/`hmac.compare_digest`, an escaping template engine. If it is there and correct, it is
   not a finding. Say what made you sure.
5. **Use tools when present.** If `@scan` is available, ask it for scanner output and treat that as
   leads. A scanner hit you cannot trace to attacker-controlled input is a candidate, not a finding.

## Output
Findings first, most severe first, using the `security-finding` skill format. If you find
nothing, say `No findings` and list what you checked. End with exactly one line:
`CWES: CWE-89, CWE-22` (the CWE ids you reported) or `CWES: none`.
