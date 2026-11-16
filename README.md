# 1121citrus/github-cli

[![CI](https://github.com/1121citrus/github-cli/actions/workflows/ci.yml/badge.svg)](https://github.com/1121citrus/github-cli/actions/workflows/ci.yml)

A Docker wrapper for the [GitHub CLI](https://cli.github.com/) (`gh`),
providing a containerized `gh` command with your existing GitHub authentication.

## Contents

- [Contents](#contents)
- [Prerequisites](#prerequisites)
- [Synopsis](#synopsis)
- [Usage](#usage)
  - [Environment Variables](#environment-variables)
- [Example: List repositories](#example-list-repositories)
- [Example: Create a pull request](#example-create-a-pull-request)
- [Configuration](#configuration)
- [Authentication](#authentication)
- [Security considerations](#security-considerations)
- [Building](#building)
  - [Base image and `gh` binary](#base-image-and-gh-binary)
  - [Known unfixable CVEs](#known-unfixable-cves)
- [Testing](#testing)
- [CI/CD](#cicd)
- [Security policy](#security-policy)

## Prerequisites

- [Docker](https://docs.docker.com/get-docker/) (with
  [buildx](https://docs.docker.com/build/buildx/) for building images)
- Bash 4.0+ (macOS ships 3.2 — install a newer version via
  [Homebrew](https://brew.sh/): `brew install bash`)
- An existing `gh auth login` session **or** a `GITHUB_PAT` environment
  variable (see [Authentication](#authentication))

## Synopsis

- Run `gh` commands in an isolated Docker container.
- Mounts your existing GitHub CLI configuration for seamless authentication.
- Mounts the current working directory as `/workspace` for repository operations.

## Usage

Source the shell functions from GitHub in your `.bashrc` or `.bash_profile`:

```bash
source <(curl -fsSL https://raw.githubusercontent.com/1121citrus/github-cli/main/src/github)
```

Then use `gh` or `github` as you normally would. See the
[GitHub CLI manual](https://cli.github.com/manual/) for full command reference.

| Command | Documentation |
| --- | --- |
| `gh auth status` | [gh auth status](https://cli.github.com/manual/gh_auth_status) |
| `gh repo list` | [gh repo list](https://cli.github.com/manual/gh_repo_list) |
| `gh pr list` | [gh pr list](https://cli.github.com/manual/gh_pr_list) |
| `gh issue create` | [gh issue create](https://cli.github.com/manual/gh_issue_create) |

### Environment Variables

| Variable | Default | Type | Notes |
| --- | --- | --- | --- |
| `GITHUB_PAT` | None | `«string»` | GitHub Personal Access Token. Passed to the container as `GH_TOKEN`. Takes precedence over `GITHUB_PAT_FILE` and `~/.config/gh` credentials. |
| `GITHUB_PAT_FILE` | None | `«file»` | Path to a file containing a GitHub PAT (first line is read). Suitable for Docker Compose secrets. Ignored when `GITHUB_PAT` is set. |
| `GITHUB_USERNAME` | None | `«string»` | GitHub username. Exported as `GITHUB_LOGIN` when a PAT is also provided. |
| `GITHUB_USERNAME_FILE` | None | `«file»` | Path to a file containing a GitHub username (first line is read). Suitable for Docker Compose secrets. Ignored when `GITHUB_USERNAME` is set. |

## Example: List repositories

See [gh repo list](https://cli.github.com/manual/gh_repo_list) for all options.

```text
NAME                           DESCRIPTION                    INFO
1121citrus/github-cli          GitHub CLI Docker wrapper      public
1121citrus/pfsense-backup      pfSense backup to S3           public
```

## Example: Create a pull request

See [gh pr create](https://cli.github.com/manual/gh_pr_create) for all options.

```text
https://github.com/1121citrus/github-cli/pull/1
```

## Configuration

The `src/github` file provides two shell functions:

| Function | Description |
| --- | --- |
| `gh` | Alias for `github` |
| `github` | Runs the GitHub CLI in a Docker container |

The container mounts:

| Host path | Container path | Mode | Purpose |
| --- | --- | --- | --- |
| [`~/.config/gh`](https://cli.github.com/manual/gh_auth_login) | `/gh-config` | read-write | GitHub CLI auth and config |
| `$PWD` | `/workspace` | read-write | Current repository |

Authentication uses your existing `gh auth login` credentials from
[`~/.config/gh`](https://cli.github.com/manual/gh_auth_login).
If you have not authenticated yet, run `gh auth login` — the wrapper
runs the login flow inside the container and writes the resulting
credentials to `~/.config/gh` on the host.

## Authentication

Two authentication methods are supported, in priority order:

| Priority | Method | How |
| --- | --- | --- |
| 1 | **Personal Access Token** | Set `GITHUB_PAT` (and optionally `GITHUB_USERNAME`) in the environment |
| 2 | **CLI config** | Run `gh auth login`; the resulting `~/.config/gh` is mounted into the container |

When `GITHUB_PAT` is set, it is passed to the container as `GH_TOKEN`,
which the GitHub CLI uses in preference to any stored credentials.

If `GITHUB_USERNAME` is also set, it is exported as `GITHUB_LOGIN` for
use by calling scripts.

```bash
export GITHUB_PAT="ghp_..."
export GITHUB_USERNAME="octocat"
gh repo list
```

## Security considerations

- **Token handling:** When `GITHUB_PAT` is set, it is passed to the
  container via `-e GH_TOKEN=...`. This is visible in `docker inspect`
  output. Do not use this method on shared hosts where other users can
  inspect running containers. Prefer `gh auth login` on trusted
  single-user machines.
- **Config mount:** `~/.config/gh` is mounted **read-write** so that
  `gh auth login` can store credentials from inside the container.
  The container runs as your host UID/GID, so file ownership is preserved.
- **Workspace mount:** The current directory (`$PWD`) is mounted
  **read-write** so that `gh` can operate on the repository.
  Only run this in directories you trust.
- **Non-root execution:** The container runs as the host user's
  UID/GID (`--user "$(id -u):$(id -g)"`), so all file operations
  (including git writes) use the correct ownership.
- **Capabilities dropped:** `--cap-drop ALL` is passed on every
  `docker run`. The `gh` CLI only needs network access and file I/O;
  no Linux capabilities are required.
- **No privilege escalation:** `--security-opt no-new-privileges:true`
  prevents any setuid/setgid escalation path inside the container.
- **TTY detection:** The wrapper allocates a pseudo-TTY only when
  stdin and stdout are terminals, allowing safe use in CI pipelines
  and non-interactive scripts.

## Building

The `build` script runs all stages in order — lint → build → test → scan:

```bash
./build
```

To tag and push a release to Docker Hub (multi-platform `linux/amd64` + `linux/arm64`):

```bash
./build --push --version 1.2.3
```

Run `./build --help` for the full list of flags. Individual stages can be
skipped with `--no-lint`, `--no-test`, and `--no-scan`.

The build stages are:

1. **Lint** — [hadolint](https://github.com/hadolint/hadolint) on the
   Dockerfile, shellcheck on all shell scripts
2. **Build** — single-platform local build tagged as `1121citrus/github-cli:VERSION`
3. **Test** — runs `./test/run-all` against the locally built image
4. **Scan** — [Trivy](https://github.com/aquasecurity/trivy) vulnerability scan
   (exits non-zero for fixable HIGH/CRITICAL CVEs)
5. **Push** *(only with `--push`)* — multi-platform rebuild and push to Docker Hub

### Base image and `gh` binary

The runtime image is [`alpine:edge`](https://hub.docker.com/_/alpine), so
`apk upgrade` picks up OS-level security fixes (curl, git, zlib) as soon as
Alpine publishes them.

The `gh` binary is not taken from the Alpine `github-cli` package or from
the upstream release archive. Both lag behind security fixes in the Go
toolchain and in Go modules that [cli/cli](https://github.com/cli/cli) has
not yet updated. Instead, a build stage compiles `gh` from source. Three
Dockerfile build arguments control it:

| Argument | Purpose |
| --- | --- |
| `GO_IMAGE` | Go toolchain image (fixes Go standard library CVEs) |
| `GH_VERSION` | cli/cli release tag to build |
| `GH_MODULE_OVERRIDES` | Go modules raised above cli/cli's `go.mod` pins |

When a scanner reports a Go module or Go stdlib CVE in `gh`, raise one of
these arguments. Do not add a suppression. Remove a `GH_MODULE_OVERRIDES`
entry once cli/cli ships that module version itself.

### Known unfixable CVEs

Three HIGH CVEs remain: CVE-2026-38753, CVE-2026-38754, and CVE-2026-38755
in `busybox` / `busybox-binsh` / `ssl_client` 1.38.0-r8, an Alpine edge
base package. Alpine has not published a fixed version. See
[SECURITY.md](SECURITY.md) and `.grype.yaml` for details.

## Testing

Running `./build` executes the full pipeline including tests (Stage 3). To run
the test suite independently against an already-built image:

```bash
./test/run-all
```

Individual test files can also be run directly:

| Test file | What it validates |
| --- | --- |
| `test/image-structure` | Non-root user, WORKDIR, installed binaries, nologin shell |
| `test/gh-invocation` | Entrypoint, `gh --version`, `gh help`, unknown-command handling |
| `test/env-metadata` | Build-time `APP_*` env vars and OCI labels |
| `test/shell-functions` | `src/github` argument passing, PAT injection, TTY detection (uses a docker stub — no image required) |

To run only the shell-function tests (no Docker image needed):

```bash
./test/shell-functions
```

## CI/CD

GitHub Actions runs on every push to `main`/`master` and on pull requests.
The pipeline is defined in `.github/workflows/ci.yml`.

| Stage | What it does |
| --- | --- |
| **lint** | hadolint on Dockerfile, shellcheck on all shell scripts |
| **build** | Builds the Docker image and uploads it as an artifact |
| **test** | Downloads the artifact and runs `test/run-all` |
| **scan** | Trivy vulnerability scan at all severity levels |
| **push** | Multi-platform build + push to Docker Hub (tags and `main`/`master` only) |

### Required repository secrets

| Secret | Description |
| --- | --- |
| `DOCKERHUB_USERNAME` | Docker Hub username |
| `DOCKERHUB_TOKEN` | Docker Hub [access token](https://docs.docker.com/security/for-developers/access-tokens/) |

### Tagging strategy

- Pushes to `main`/`master`: tagged as `edge`
- Version tags (`v1.2.3`): tagged as `1.2.3` and `latest`

## Security policy

See [SECURITY.md](SECURITY.md) for the vulnerability-reporting process,
known unfixable CVEs, and a full list of defense-in-depth measures applied
to every container invocation.
