# Airflow 3.4.1 and, in a separate virtual environment, the pipeline with its locked versions.
FROM apache/airflow:slim-3.4.1-python3.12@sha256:905da62be50f8121ff4ee61efd567bf196ac575dd86f5fce487fdb53ef06f4f8

COPY --from=ghcr.io/astral-sh/uv:0.13.13 /uv /usr/local/bin/uv

USER root
RUN install -d -o airflow -g root /opt/decarbo /opt/decarbo/data
USER airflow
WORKDIR /opt/decarbo

ENV UV_PROJECT_ENVIRONMENT=/opt/decarbo/.venv UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=never

COPY --chown=airflow:root pyproject.toml uv.lock ./
RUN uv sync --frozen --no-dev --group dbt --no-install-project --no-cache
COPY --chown=airflow:root README.md ./
COPY --chown=airflow:root ingest ingest
COPY --chown=airflow:root referentiels referentiels
COPY --chown=airflow:root dbt dbt
# Editable: the package looks for referentiels/ next to its own source folder.
RUN uv sync --frozen --no-dev --group dbt --no-cache

ENV DECARBO_DATA_DIR=/opt/decarbo/data
WORKDIR /opt/airflow
