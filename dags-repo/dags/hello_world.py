"""Basit demo DAG: 3 adimli zincir."""
from datetime import datetime

from airflow.sdk import dag, task


@dag(
    dag_id="hello_world",
    schedule="@hourly",
    start_date=datetime(2026, 1, 1),
    catchup=False,
    tags=["demo"],
)
def hello_world():
    @task
    def selamla() -> str:
        return "Merhaba Airflow!"

    @task
    def buyut(mesaj: str) -> str:
        return mesaj.upper()

    @task
    def yazdir(mesaj: str) -> None:
        print(mesaj)

    yazdir(buyut(selamla()))


hello_world()
