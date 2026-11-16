# Security Policy

## Reporting a Vulnerability

Please report security vulnerabilities through the [GitHub Security tab](https://github.com/1121citrus/github-cli/security).
Do not open a public GitHub issue for security vulnerabilities.

---

## Supported Versions

| Tag | Status |
| --- | --- |
| `latest` | Supported (current stable release) |
| `edge` | Best-effort (tracks `main` branch) |
| Older tags | Not supported — upgrade to `latest` |

---

## Known Unfixable CVEs

Three CVEs are present in every published image. All are in an Alpine edge
base package that cannot be removed at the image level, and Alpine has not
published a fixed version. They are suppressed in `.grype.yaml`, which is the
authoritative, exhaustive list of every suppressed ID.

| Severity | CVE | Package | Version | Fixed in |
| --- | --- | --- | --- | --- |
| HIGH | CVE-2026-38753, CVE-2026-38754, CVE-2026-38755 | `busybox` / `busybox-binsh` / `ssl_client` (apk, Alpine base) | 1.38.0-r8 | No fix available |

Confirmed 2026-11-15 that `busybox` in Alpine edge is still `1.38.0-r8`
(`pkgs.alpinelinux.org/package/edge/main/x86_64/busybox`).

### Go module and Go stdlib CVEs in `gh`

None are suppressed. Since 2026-11-15 the `gh` binary is compiled from
source in a Dockerfile build stage instead of being installed from the
Alpine `github-cli` package, which lagged behind upstream fixes. Fix any new
Go finding by raising `GO_IMAGE`, `GH_VERSION`, or `GH_MODULE_OVERRIDES` in
the `Dockerfile`. This change removed the forty-one Go module/stdlib
suppressions and the `python` (CVE-2026-6100) and `busybox` 1.37
(CVE-2025-60876) suppressions that earlier releases carried.

Docker Scout (advisory only, non-gating) still reports HIGH CVE-2025-15558
against `github.com/docker/cli` 29.7.2+incompatible with "Fixed version: not
fixed". Grype and Trivy treat 29.2.0 and later as fixed and report nothing.
The Scout match is against the whole `+incompatible` range and no newer
version would clear it (checked 2026-11-15).

---

## Defense-in-Depth Measures

Even with the unfixable CVEs above, the image applies multiple hardening layers:

| Measure | How |
| --- | --- |
| Non-root user | Container runs as UID 10001 (`github-cli`); no login shell, no home dir |
| No privilege escalation | `--security-opt no-new-privileges:true` on every `docker run` |
| All capabilities dropped | `--cap-drop ALL` on every `docker run`; `gh` requires no Linux capabilities |
| Minimal package surface | Only `bash` and `git` installed; `gh` is a static binary built from source; base image upgraded at build time |
| Host UID/GID preserved | `--user $(id -u):$(id -g)` prevents container-to-host ownership mismatch |
| Alpine edge + `apk upgrade` | Resolves all OS-level CVEs present in the base layer |
| Pinned action versions | CI actions pinned to version tags (not `@master`) to reduce supply-chain risk |
| SBOM + provenance | Multi-platform push includes `--sbom=true --provenance=mode=max` |
| Digest pinning (optional) | `ALPINE_SHA=sha256:<digest> bin/build` pins the base image to an immutable layer |

---

## Token Handling

When `GITHUB_PAT` is set, it is passed to the container via `-e GH_TOKEN=...`.
The token is therefore visible in `docker inspect` output on the host while the
container is running.

- **Prefer `gh auth login`** on trusted single-user machines; credentials are
  stored in `~/.config/gh` and mounted into the container.
- **Use `GITHUB_PAT_FILE`** (Docker Compose secrets) when running in automated
  environments where the plain env-var approach is unacceptable.
- **Avoid `GITHUB_PAT`** on shared hosts where other local users can call
  `docker inspect`.
