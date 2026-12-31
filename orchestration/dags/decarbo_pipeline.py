"""Monthly refresh of the public data: ingest, validate, dbt build, export.

The project runs in its own virtual environment (/opt/decarbo/.venv): Airflow only starts
commands, so its dependencies never mix with those of the pipeline.
"""

from __future__ import annotations

from datetime import datetime, timedelta

from airflow.providers.standard.operators.bash import BashOperator
from airflow.sdk import DAG

PROJECT = "/opt/decarbo"
BIN = f"{PROJECT}/.venv/bin"

with DAG(
    dag_id="decarbo_pipeline",
    description="Ingestion, contrôles, dbt build et export des données publiques",
    schedule="@monthly",
    start_date=datetime(2026, 1, 1),
    # The sources publish their current state only: replaying past months would be meaningless.
    catchup=False,
    # DuckDB accepts a single writing process: never two runs at the same time.
    max_active_runs=1,
    default_args={
        "retries": 2,
        "retry_delay": timedelta(minutes=1),
        "execution_timeout": timedelta(hours=1),
        "cwd": PROJECT,
    },
) as dag:
    # Every step replaces its outputs as a whole: a task or a run can be replayed safely.
    ingest = BashOperator(task_id="ingest", bash_command=f"{BIN}/decarbo all --strict")
    # Same data, same answer: retrying a failed check is useless.
    validate = BashOperator(task_id="validate", bash_command=f"{BIN}/decarbo validate", retries=0)
    dbt_build = BashOperator(
        task_id="dbt_build",
        bash_command=(
            f"{BIN}/dbt build --project-dir dbt --profiles-dir dbt "
            "--target-path /tmp/dbt/target --log-path /tmp/dbt/logs"
        ),
    )
    export = BashOperator(task_id="export", bash_command=f"{BIN}/decarbo export")

    ingest >> validate >> dbt_build >> export
