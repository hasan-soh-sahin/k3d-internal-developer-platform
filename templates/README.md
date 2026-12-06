# backstage-templates (GitHub / k3d demo)

RHDH bu reponun `catalog-info.yaml` dosyasini catalog location olarak okur.

## `python-airflow-job` - "Python Airflow Isi"

Kendi imaji ve `requirements.txt`'i olan, Airflow'da zamanlanan bir Python isi olusturur:

| Adim | Sonuc |
|---|---|
| `publish:github` | Yeni uygulama reposu `<ad>`: `main.py`, `requirements.txt`, `Dockerfile`, `tests/`, `deploy/k3d/` (topic `k3d-job`) |
| `publish:github:pull-request` | Ortak DAG reposuna (`airflow-demo-dags`) PR: `dags/<ad>.py` (KubernetesPodOperator) |
| `catalog:register` | Bileseni RHDH catalog'una kaydeder (CI, Kubernetes, Argo CD sekmeleri) |

Sonrasi otomatik (k3d cluster, `airflow-demo-platform`): ci-poller repoyu bulur -> Argo CD Application +
Tekton `python-job-build` (pytest -> kaniko -> `deploy/k3d/job-image.yaml`'a etiket) -> Argo CD
`airflow-jobs/<ad>-image` ConfigMap'ini senkronlar -> DAG her calismada imaji oradan okur.

Klasorler: `skeleton/` uygulama reposu, `dag/` ortak repoya giden DAG dosyasi.

## `pyspark-airflow-job` - "PySpark Airflow Isi"

Ayni akis, Spark icin: imaj `python:3.12-slim` + Java 21 + `pyspark==4.3.0`; topic `k3d-spark` ->
Tekton `spark-job-build` (build -> testler imajin icinde -> etiket). DAG isi `airflow-jobs`'ta tek pod olarak,
Spark `local[2]` modunda calistirir (500m/1Gi istek, 2Gi limit). Dagitik Spark (ayri executor pod'lari)
gerekirse Spark Operator + `SparkKubernetesOperator` varyanti eklenmeli.

## `streamlit-app` - "Python Streamlit Uygulamasi"

Surekli calisan bir Streamlit web uygulamasi olusturur:

| Adim | Sonuc |
|---|---|
| `publish:github` | Yeni repo `<ad>`: `app.py`, `requirements.txt`, `Dockerfile`, `deploy/base` + `deploy/overlays/{k3d,ocp}` (topic `k3d-app`) |
| `catalog:register` | Bileseni RHDH catalog'una kaydeder (Kubernetes, Tekton, Argo CD sekmeleri) |

Sonrasi otomatik: ci-poller repoyu bulur -> Argo CD Application (`deploy/overlays/k3d` -> `streamlit-apps`) +
Tekton `streamlit-build-deploy` (kaniko -> overlay'e imaj etiketi) -> Argo CD deploy eder ->
http://<ad>.localhost:8080

## Lokal deneme (RHDH olmadan)

Airflow is sablonlari: `python3 scripts/render-local.py <ad> [@daily|manual] [cikti-dizini] [python-airflow-job|pyspark-airflow-job]`
-> `<cikti>/app` (uygulama reposu) ve `<cikti>/dag` (ortak repoya gidecek DAG).

