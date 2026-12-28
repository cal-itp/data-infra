import gzip
import json
import os
from datetime import datetime, timezone

import pytest
from dateutil.relativedelta import relativedelta
from operators.soda_to_gcs_operator import SODAToGCSOperator

from airflow.models.dag import DAG
from airflow.models.taskinstance import TaskInstance
from airflow.providers.google.cloud.hooks.gcs import GCSHook


class TestSODAToGCSOperator:
    @pytest.fixture
    def execution_date(self) -> datetime:
        return datetime.fromisoformat("2025-06-01").replace(tzinfo=timezone.utc)

    @pytest.fixture
    def gcs_hook(self) -> GCSHook:
        return GCSHook()

    @pytest.fixture
    def test_dag(self, execution_date: datetime) -> DAG:
        return DAG(
            "test_dag",
            default_args={
                "owner": "airflow",
                "start_date": execution_date,
                "end_date": execution_date + relativedelta(months=+1),
            },
            schedule=relativedelta(months=+1),
        )

    @pytest.fixture
    def operator(self, test_dag: DAG) -> SODAToGCSOperator:
        return SODAToGCSOperator(
            task_id="soda_to_gcs",
            http_conn_id="http_ntd",
            gcp_conn_id="google_cloud_default",
            bucket_name=os.environ.get("CALITP_BUCKET__NTD_API_DATA_PRODUCTS"),
            object_path="operating_expenses_by_type_and_agency/multi_year/dt=2025-06-01/execution_ts=2025-06-01T00:00:00+00:00",
            resource="i4ua-cjx4",
            dag=test_dag,
        )

    @pytest.mark.vcr
    def test_execute(
        self,
        test_dag: DAG,
        operator: SODAToGCSOperator,
        execution_date: datetime,
        gcs_hook: GCSHook,
    ):
        operator.run(
            start_date=execution_date,
            end_date=execution_date
            + relativedelta(months=+1)
            - relativedelta(seconds=-1),
            ignore_first_depends_on_past=True,
        )

        task = test_dag.get_task("soda_to_gcs")
        task_instance = TaskInstance(task, execution_date=execution_date)
        xcom_value = task_instance.xcom_pull()

        total_pages = operator.soda_hook().total_pages(operator.resource)

        expected_paths = [
            os.path.join(
                operator.bucket_name,
                operator.object_path,
                f"page-{page:04}.jsonl.gz",
            )
            for page in range(1, total_pages + 1)
        ]

        assert xcom_value == expected_paths

        assert (
            os.path.join(
                os.environ.get("CALITP_BUCKET__NTD_API_DATA_PRODUCTS"),
                "operating_expenses_by_type_and_agency",
                "multi_year",
                "dt=2025-06-01",
                "execution_ts=2025-06-01T00:00:00+00:00",
                "page-0001.jsonl.gz",
            )
            in xcom_value
        )

        compressed_result = gcs_hook.download(
            bucket_name=os.environ.get("CALITP_BUCKET__NTD_API_DATA_PRODUCTS").replace(
                "gs://", ""
            ),
            object_name="operating_expenses_by_type_and_agency/multi_year/dt=2025-06-01/execution_ts=2025-06-01T00:00:00+00:00/page-0001.jsonl.gz",
        )
        decompressed_result = gzip.decompress(compressed_result)
        result = [json.loads(x) for x in decompressed_result.splitlines()]
        assert result[0] == result[0] | {
            "ntd_id": "00001",
            "max_agency": "King County, dba: King County Metro",
            "max_city": "Seattle",
            "max_state": "WA",
        }

    @pytest.mark.vcr
    def test_execute_with_exclude_columns(
        self,
        operator: SODAToGCSOperator,
        gcs_hook: GCSHook,
    ):
        operator.exclude_columns = ["max_city", "max_state"]
        operator.object_path = f"{operator.object_path}/exclude_columns_test"

        assert operator.bucket_name == "gs://calitp-staging-pytest"

        paths = operator.execute(context={})

        assert paths

        compressed_result = gcs_hook.download(
            bucket_name=operator.bucket_name.replace("gs://", ""),
            object_name=f"{operator.object_path}/page-0001.jsonl.gz",
        )

        result = [
            json.loads(x) for x in gzip.decompress(compressed_result).splitlines()
        ]

        assert result

        for record in result:
            assert "max_city" not in record
            assert "max_state" not in record

        assert result[0]["ntd_id"] == "00001"
        assert "max_agency" in result[0]
