FROM container-registry.oracle.com/database/sqlcl:latest

USER root

# Install curl, unzip, Python 3 (for SQLcl setup), and uvx via astral.sh
RUN yum -y install curl unzip python3.11 && \
    curl -fsSL https://astral.sh/uv/install.sh | sh && \
    mv /root/.local/bin/uv /usr/local/bin/uv && \
    mv /root/.local/bin/uvx /usr/local/bin/uvx && \
    chmod +x /usr/local/bin/uv /usr/local/bin/uvx && \
    uvx --version

ENV PATH="/usr/local/bin:$PATH"

# Create user and working directory
RUN useradd -m -u 1000 mcpo && \
    mkdir -p /app && \
    chown -R mcpo:mcpo /app

ENV HOME=/home/mcpo

# Install mcpo package with uv pip and then fix permissions
# The `uvx plugins` command was incorrect, so we use `uv pip` instead.
# Add 'run' and any other dependencies here
RUN uv pip install mcpo fastapi uvicorn --system && \
    chown -R mcpo:mcpo /home/mcpo

USER mcpo
WORKDIR /app

# SQLcl config setup script
COPY --chown=mcpo:mcpo <<'EOF' /app/setup_sqlcl.sh
#!/usr/bin/env bash
set -e

echo "DB_USERNAME: $DB_USERNAME"
echo "DB_PASSWORD: $DB_PASSWORD"
echo "DB_CONNECTION_STRING: $DB_CONNECTION_STRING"

if [[ -z "$DB_USERNAME" || -z "$DB_PASSWORD" || -z "$DB_CONNECTION_STRING" ]]; then
    echo "Warning: Missing one or more required DB environment variables."
    exit 1
fi

config_dir="${HOME}/.sqlcl"
mkdir -p "$config_dir"

cat > "${config_dir}/connections.json" <<EOF_JSON
{
    "connections": {
        "default": {
            "username": "$DB_USERNAME",
            "password": "$DB_PASSWORD",
            "connectionString": "$DB_CONNECTION_STRING"
        }
    }
}
EOF_JSON

echo "SQLcl connection configured at: ${config_dir}/connections.json"
EOF

RUN chmod +x /app/setup_sqlcl.sh

# Entrypoint script to run setup + uvx mcpo
COPY --chown=mcpo:mcpo <<'EOF' /app/entrypoint.sh
#!/usr/bin/env bash
set -e
/app/setup_sqlcl.sh
#exec uvx run mcpo --port 8000 -- sql -mcp
exec uv run mcpo --port 8000 -- sql -mcp
#exec mcpo --port 8000 -- sql -mcp
EOF

RUN chmod +x /app/entrypoint.sh

# download dependencies
#RUN uvx mcpo  -- ls
RUN uv run mcpo  -- ls

ENV UV_OFFLINE=1

# Healthcheck and port
HEALTHCHECK --interval=30s --timeout=10s --start-period=30s --retries=3 \
    CMD curl -f http://localhost:8000/health || exit 1

EXPOSE 8000

ENTRYPOINT []
CMD ["/app/entrypoint.sh"]

LABEL description="MCPO with Oracle SQLcl using UVX from astral.sh"
