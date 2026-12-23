# Security policy

## Reporting a vulnerability

git-persona generates SSH keys and rewrites your global git configuration — a
flaw can expose keys or corrupt identity state, so please report
vulnerabilities privately rather than in a public issue.

- Email: contact@balaianu.ro with "git-persona security" in the subject
- Or use GitHub's private vulnerability reporting on the repository if it is
  enabled

Please include the version (`git persona version`), your platform, and a
reproduction in a throwaway HOME if you can. Never include real private keys
or your real gitconfig in a report.

## Scope

What counts as a security issue here: overwrite or deletion of existing SSH
keys or user configuration, injection through profile names, emails or paths,
the tool writing outside its documented files, and identity being silently
misapplied in a way the audit (`git persona check`) cannot detect.

## Update policy

Fixes land in patch releases; the installer always fetches the latest
release. Only the newest release is supported.
