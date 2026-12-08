import logging
import os
from datetime import datetime
from pathlib import Path

from airflow import DAG
from airflow.configuration import conf
from airflow.operators.python import PythonOperator


def test_email_subject():
    template_path = Path(__file__).parent / "templates" / "staging_email_subject.jinja2"

    if not template_path.is_file():
        raise FileNotFoundError(template_path)

    os.environ["AIRFLOW__EMAIL__SUBJECT_TEMPLATE"] = str(template_path)

    logging.info(
        "Effective subject template: %s",
        conf.get("email", "subject_template"),
    )

    logging.info(
        "Template content: %s",
        template_path.read_text(),
    )

    raise RuntimeError("Intentional failure to test staging email subject")


with DAG(
    dag_id="test_staging_email_sender",
    start_date=datetime(2026, 1, 1),
    schedule=None,
    catchup=False,
    default_args={
        "retries": 0,
        "email": "Farhad.Salemi@dot.ca.gov",
        "email_on_failure": True,
        "email_on_retry": False,
    },
    tags=["test"],
) as dag:
    PythonOperator(
        task_id="test_email_subject",
        python_callable=test_email_subject,
    )
