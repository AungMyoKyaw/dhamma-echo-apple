# Security Policy

## Supported Versions

| Version | Supported |
| --- | --- |
| `1.0.x` (Apple Platforms) | Yes |

## Security Boundaries

- `Resources/dhamma.db` is opened strictly read-only (`PRAGMA query_only = true`) with parameterized SQL queries only.
- Remote streaming and offline downloads enforce HTTPS upgrade and an explicit host allowlist (`dhammadownload.com`, `www.dhammadownload.com`, `www.abhidhammafoundation.org`), rejecting credentials, explicit ports, and non-HTTP schemes (`file://`, `mms://`).
- Private iCloud sync uses the user's own private Apple CloudKit container (`iCloud.com.aungmyokyaw.dhammaecho`); offline downloaded media files are never uploaded.
- No third-party analytics, ads, crash reporters, or custom backend servers are included.

## Reporting a Vulnerability

Please report security issues privately by emailing `realAungMyoKyaw@duck.com` with the subject line `[Security] Dhamma Echo`. Include reproduction steps, affected platform/OS version, and impact assessment. Do not disclose vulnerabilities publicly until acknowledged and patched.
