# Security Policy

## Supported Versions

Only the latest release on `main` receives security fixes and updates.

| Version | Supported |
| ------- | --------- |
| Latest (`main`) | Yes |
| Older releases | No |

## Reporting a Vulnerability

Please **do not** open a public issue for security vulnerabilities.

Instead, report vulnerabilities privately through GitHub's Private Vulnerability Reporting:
https://github.com/otherhours/pica/security/advisories/new

Include as much detail as possible (steps to reproduce, macOS version, Pica version, and impact). We aim to acknowledge reports within 3 business days and coordinate a fix before public disclosure.

## Privacy & Local Processing

Pica processes all CSV files, rules, categorization, and SQLite storage strictly locally on your Mac. The app is built with zero third-party dependencies, enables App Sandbox, and intentionally omits `com.apple.security.network.client` so macOS enforces offline-only execution.
