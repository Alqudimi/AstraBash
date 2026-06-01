# Getting Support

This document explains how to get help with AstraBash and where different types of questions should go.

---

## Before Asking for Help

Please check these resources first — your question may already be answered:

1. **[FAQ](FAQ.md)** — answers to the most common questions
2. **[Troubleshooting Guide](TROUBLESHOOTING.md)** — systematic diagnostics for common issues
3. **[Documentation](docs/)** — complete user and developer documentation
4. **[Existing Issues](https://github.com/Alqudimi/AstraBash/issues)** — search for similar reports
5. **[Discussions](https://github.com/Alqudimi/AstraBash/discussions)** — community Q&A

### Quick Self-Diagnosis

```bash
# Runtime health check
ab doctor

# Version info
ab version
ab info

# Module registry check
ab::registry::list_modules | wc -w  # should be ≥ 20

# Full health gate
bash tests/integration/test_health_check.sh
```

---

## Support Channels

### 🐛 Bug Reports

For reproducible bugs in AstraBash itself:

→ **[Open a Bug Report](https://github.com/Alqudimi/AstraBash/issues/new?template=bug_report.md)**

Include:
- AstraBash version (`ab version`)
- Shell version (`bash --version` or `zsh --version`)
- OS and version
- Minimal reproduction case
- Expected behavior vs actual behavior

### 💬 General Questions & Help

For usage questions, "how do I..." questions, or general discussion:

→ **[GitHub Discussions — Q&A](https://github.com/Alqudimi/AstraBash/discussions/categories/q-a)**

### 💡 Feature Requests

For ideas, proposals, and feature suggestions:

→ **[GitHub Discussions — Ideas](https://github.com/Alqudimi/AstraBash/discussions/categories/ideas)**
→ **[Feature Request Issue](https://github.com/Alqudimi/AstraBash/issues/new?template=feature_request.md)**

### 🔒 Security Issues

For security vulnerabilities — **do not use public channels**:

→ See **[SECURITY.md](SECURITY.md)** for the private reporting procedure.

---

## Community Guidelines

When asking for help:

- **Be specific.** "It doesn't work" is harder to debug than "ab::task::wait hangs when run inside a subshell with AB_PLUGINS_ENABLED=1 on Bash 5.2".
- **Show your code.** Include the relevant script snippet and the exact error output.
- **Show what you've tried.** Helps avoid duplicate advice.
- **Follow up.** If you find a solution, share it — future users will thank you.

Be kind to others. We all started as beginners.

---

## Response Expectations

| Channel | Expected Response Time |
|---|---|
| Security vulnerabilities | Within 48 hours |
| Bug reports (critical) | Within 5 business days |
| Bug reports (other) | Within 2 weeks |
| Questions (Discussions) | Community-driven; typically 1–7 days |
| Feature requests | Reviewed at next milestone planning |

AstraBash is maintained by [Abdulaziz Alqudimi](https://github.com/Alqudimi) as an open-source project. Response times are best-effort.

---

## Enterprise Support

For enterprise deployments requiring guaranteed SLAs, priority support, or custom development, contact the maintainer directly through [GitHub](https://github.com/Alqudimi).
