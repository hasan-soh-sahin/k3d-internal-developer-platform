"""Demo ETL DAG: sahte satis verisini uretir, donusturur ve ozetler."""
import random
from datetime import datetime

from airflow.sdk import dag, task


@dag(
    dag_id="etl_demo",
    schedule="@daily",
    start_date=datetime(2026, 1, 1),
    catchup=False,
    tags=["demo", "etl"],
)
def etl_demo():
    @task
    def extract() -> list[dict]:
        bolgeler = ["Marmara", "Ege", "Ic Anadolu", "Akdeniz"]
        return [
            {"bolge": random.choice(bolgeler), "tutar": round(random.uniform(10, 500), 2)}
            for _ in range(100)
        ]

    @task
    def transform(satirlar: list[dict]) -> dict[str, float]:
        ozet: dict[str, float] = {}
        for s in satirlar:
            ozet[s["bolge"]] = round(ozet.get(s["bolge"], 0) + s["tutar"], 2)
        return ozet

    @task
    def load(ozet: dict[str, float]) -> None:
        for bolge, toplam in sorted(ozet.items(), key=lambda x: -x[1]):
            print(f"{bolge:12s} {toplam:>10.2f} TL")

    load(transform(extract()))


etl_demo()
