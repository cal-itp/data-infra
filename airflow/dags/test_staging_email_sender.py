from datetime import datetime

from airflow import DAG
from airflow.operators.python import PythonOperator
from airflow.utils.email import send_email_smtp


def test_email_sender():
    send_email_smtp(
        to="Farhad.Salemi@dot.ca.gov",
        subject="[STAGING] ACS Sender Address Test",
        html_content="Testing an alternative staging sender address.",
        conn_id="smtp_acs",
        from_email="donotreply+staging@notifications.dot.ca.gov",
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
