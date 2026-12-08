import logging
import os
from datetime import datetime

from airflow import DAG
from airflow.configuration import conf
from airflow.operators.python import PythonOperator
from airflow.utils.email import send_email_smtp


def test_email_sender():
    sender = "donotreply+staging@notifications.dot.ca.gov"
    config_key = "AIRFLOW__SMTP__SMTP_MAIL_FROM"
    original_env = os.environ.get(config_key)

    try:
        logging.info(
            "Original sender: %s",
            conf.get("smtp", "smtp_mail_from"),
        )

        os.environ[config_key] = sender

        effective_sender = conf.get("smtp", "smtp_mail_from")
        logging.info("Effective sender: %s", effective_sender)

        if effective_sender != sender:
            raise RuntimeError("Sender configuration override failed")

        send_email_smtp(
            to="Farhad.Salemi@dot.ca.gov",
            subject="[STAGING] ACS Sender Address Test - Attempt 3",
            html_content=f"Testing SMTP delivery from {sender}.",
            conn_id="smtp_acs",
            from_email=sender,
        )

        logging.info("Test email submitted successfully.")

    finally:
        if original_env is None:
            os.environ.pop(config_key, None)
        else:
            os.environ[config_key] = original_env

        logging.info(
            "Restored sender: %s",
            conf.get("smtp", "smtp_mail_from"),
        )


with DAG(
    dag_id="test_staging_email_sender",
    start_date=datetime(2026, 1, 1),
    schedule=None,
    catchup=False,
    default_args={
        "retries": 0,
        "email_on_failure": False,
    },
    tags=["test"],
) as dag:
    PythonOperator(
        task_id="test_email_sender",
        python_callable=test_email_sender,
    )
