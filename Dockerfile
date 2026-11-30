# Base images are pinned by tag and digest; Renovate bumps both together.
FROM ghcr.io/astral-sh/uv:0.13.10@sha256:a3ea1357342c1a4bf9a0c53a3deb1b55379aefa037338d8113d5771efa01774f AS uv

# --- build: resolve the locked dependencies and install the app into /app/.venv -------------
# Docker Hardened Images (dhi.io, free tier; pulling needs `docker login dhi.io`). The -dev
# variant has a shell and runs as root; the runtime variant below has neither.
FROM dhi.io/python:3.14.10-debian13-dev@sha256:7bf1aa8dfe7e482756010c0eb3c343b51fb0d88492c73019d08ee314ed316f0e AS build
COPY --from=uv /uv /usr/local/bin/uv
ENV UV_COMPILE_BYTECODE=1 \
    UV_LINK_MODE=copy \
    UV_PYTHON_DOWNLOADS=never \
    UV_NO_CACHE=1 \
    UV_PROJECT_ENVIRONMENT=/app/.venv
WORKDIR /src
# Dependencies first, so code changes don't invalidate this layer.
COPY pyproject.toml uv.lock ./
RUN uv sync --locked --no-dev --no-install-project
COPY README.md LICENSE ./
COPY src ./src
RUN uv sync --locked --no-dev --no-editable

# --- test: the same environment plus the dev group; used by CI, never shipped ---------------
FROM build AS test
RUN uv sync --locked --no-editable
COPY tests ./tests
ENTRYPOINT ["/app/.venv/bin/pytest"]
CMD ["-v"]

# --- runtime ---------------------------------------------------------------------------------
# Distroless: no shell, so no RUN steps here. Same Python at the same path as the -dev stage,
# which the venv's interpreter symlink relies on.
FROM dhi.io/python:3.14.10-debian13@sha256:814e5be216d2488f8df21303580f18d05273068841f0de5e1676e215c074ac5d AS runtime
COPY --from=build /app/.venv /app/.venv
ENV PATH=/app/.venv/bin:$PATH \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PROMETHEUS_DISABLE_CREATED_SERIES=True
# Numeric, so Kubernetes can verify runAsNonRoot without a passwd lookup.
USER 10001:10001
EXPOSE 8080 9090
ENTRYPOINT ["cgm-bridge"]
