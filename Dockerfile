# syntax=docker/dockerfile:1

# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU Affero General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU Affero General Public License for more details.
#
# You should have received a copy of the GNU Affero General Public License
# along with this program.  If not, see <https://www.gnu.org/licenses/>.

# Build-stage images and versions must be declared before the first FROM.
# All other build-time ARGs are declared after FROM (Docker ARG scoping).
#
# The `gh` binary is built from source rather than installed from the Alpine
# `github-cli` package.  The Alpine package and the upstream release binaries
# lag behind security fixes in the Go toolchain and in Go modules that
# cli/cli does not update promptly (golang.org/x/net, golang.org/x/crypto).
# Building from source lets this image pick up those fixes immediately:
#
#   GO_IMAGE            Go toolchain used to compile gh (stdlib CVEs)
#   GH_VERSION          cli/cli release tag to build
#   GH_MODULE_OVERRIDES Go modules raised above cli/cli's go.mod pins;
#                       remove an entry once cli/cli ships that version
#
# Alpine edge is the runtime base: stable releases trail edge on curl/git/
# busybox security fixes.  Remaining unfixable advisories are documented in
# .grype.yaml and SECURITY.md ("Known Unfixable CVEs").
#
# For reproducible production builds, pin to a specific digest:
#   ALPINE_SHA=sha256:<digest> bin/build
ARG ALPINE_IMAGE=alpine:edge
ARG GO_IMAGE=golang:1.27.4-alpine
ARG GH_VERSION=2.104.0
ARG GH_MODULE_OVERRIDES="golang.org/x/net@v0.62.0 golang.org/x/crypto@v0.59.0"

# ── Build stage: compile gh from source ────────────────────────────────────
# hadolint ignore=DL3006
FROM ${GO_IMAGE} AS gh-build

ARG GH_VERSION
ARG GH_MODULE_OVERRIDES

ADD https://github.com/cli/cli.git#v${GH_VERSION} /src
WORKDIR /src

# Raise vulnerable transitive modules, then build a static, stripped binary
# with the release version embedded (matches cli/cli script/build.go).
# DL3062: every GH_MODULE_OVERRIDES entry is pinned as module@version.
# hadolint ignore=DL3062,SC2086
RUN go get ${GH_MODULE_OVERRIDES} && \
    go mod tidy && \
    CGO_ENABLED=0 go build -trimpath \
        -ldflags "-s -w -X github.com/cli/cli/v2/internal/build.Version=${GH_VERSION}" \
        -o /out/gh ./cmd/gh && \
    /out/gh --version

# ── Runtime stage ───────────────────────────────────────────────────────────
# hadolint ignore=DL3006
FROM ${ALPINE_IMAGE}

# Re-declare ALPINE_IMAGE so it is in scope after FROM.
# ALPINE_VERSION is declared separately so APP_ALPINE_VERSION has a clean value.
# Declare remaining build-time defaults here so they are in scope for ENV/LABEL.
ARG ALPINE_IMAGE
ARG ALPINE_VERSION=edge
ARG AUTHORS='Jim Hanlon «jim@hanlonsoftware.com»'
ARG BUILD_DATE=unknown
ARG GIT_COMMIT=unknown
ARG LICENSE=AGPL-3.0-or-later
ARG VERSION=dev

# Embed in env vars for runtime access
ENV \
    APP_ALPINE_IMAGE="${ALPINE_IMAGE}" \
    APP_ALPINE_VERSION="${ALPINE_VERSION}" \
    APP_AUTHORS="${AUTHORS}" \
    APP_BUILD_DATE="${BUILD_DATE}" \
    APP_COMMIT="${GIT_COMMIT}" \
    APP_LICENSE="${LICENSE}" \
    APP_VERSION="${VERSION}"

# OCI standard labels
LABEL org.opencontainers.image.authors="${AUTHORS}"
LABEL org.opencontainers.image.created="${BUILD_DATE}"
LABEL org.opencontainers.image.documentation="https://github.com/1121citrus/github-cli"
LABEL org.opencontainers.image.licenses="${LICENSE}"
LABEL org.opencontainers.image.revision="${GIT_COMMIT}"
LABEL org.opencontainers.image.source="https://github.com/1121citrus/github-cli"
LABEL org.opencontainers.image.title="github Command Line Interface"
LABEL org.opencontainers.image.url="https://hub.docker.com/repository/docker/1121citrus/github-cli"
LABEL org.opencontainers.image.vendor="1121 Citrus, LTD"

# Create a non-privileged user that the app will run under.
# See https://docs.docker.com/go/dockerfile-user-best-practices/
ARG UID=10001

# hadolint ignore=DL3017,DL3018
RUN apk upgrade --no-cache --no-interactive && \
    apk add --no-cache \
        bash \
        git && \
    adduser \
        --disabled-password --gecos "" --shell "/sbin/nologin" \
        --no-create-home --uid "${UID}" \
        github-cli

COPY --from=gh-build /out/gh /usr/local/bin/gh

# Switch to the non-privileged user to run the application.
USER github-cli

WORKDIR /workspace

ENTRYPOINT ["gh"]
CMD ["--help"]
