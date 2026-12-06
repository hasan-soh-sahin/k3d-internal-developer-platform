"""Tekton pipeline'inda calisir: tum DAG'ler hatasiz import edilmeli."""
import os
import sys

from airflow.models import DagBag

DAGS_DIR = os.path.join(os.path.dirname(__file__), "..", "dags")

bag = DagBag(dag_folder=DAGS_DIR, include_examples=False)

if bag.import_errors:
    for path, err in bag.import_errors.items():
        print(f"HATA {path}:\n{err}")
    sys.exit(1)

if not bag.dags:
    print("HATA: hic DAG bulunamadi")
    sys.exit(1)

for dag_id, d in bag.dags.items():
    if not d.tags:
        print(f"HATA: {dag_id} tag icermiyor")
        sys.exit(1)
    print(f"OK  {dag_id}  ({len(d.tasks)} task)")

print(f"{len(bag.dags)} DAG dogrulandi.")
