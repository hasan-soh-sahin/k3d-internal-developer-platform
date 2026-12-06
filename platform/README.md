# airflow-demo-platform

k3d uzerinde demo platform: **Airflow 3 + Tekton + Argo CD + RHDH**. Uygulama ekipleri RHDH'deki
"Python Airflow Isi" sablonuyla kendi imaji ve `requirements.txt`'i olan Python isleri olusturur;
isler ortak DAG reposundaki DAG'lerle Airflow'da zamanlanir.

| Bilesen | Adres | Not |
|---|---|---|
| RHDH | http://rhdh.localhost:8080 | guest girisi, sablonlar `backstage-templates` reposundan |
| Airflow | http://airflow.localhost:8080 | admin / admin, LocalExecutor, DAG'ler git-sync ile |
| Tekton Dashboard | http://tekton.localhost:8080 | |
| Argo CD | http://argocd.localhost:8080 | admin / admin |
| Registry | `k3d-registry.localhost:5000` (cluster ici), `localhost:5050` (host) | |

## Kurulum (Apple Silicon Mac, 16GB)
```bash
git clone https://github.com/hasan-soh-sahin/airflow-demo-platform.git && cd airflow-demo-platform
./setup-mac.sh
export GH_TOKEN=<repo scope'lu token>
./bootstrap.sh
```
Mimari ve notlar: [ana README](../README.md)

## Python Airflow isi akisi
```
RHDH "Python Airflow Isi" sablonu
  ├─ yeni repo <ad>: main.py, requirements.txt, Dockerfile, tests/, deploy/k3d/ (topic k3d-job)
  └─ airflow-demo-dags'a PR: dags/<ad>.py   -> merge -> Airflow git-sync (~30 sn)

git push (<ad> reposu) -> ci-poller (~1 dk) -> Tekton python-job-build:
     pytest -> kaniko build (tag = commit) -> deploy/k3d/job-image.yaml'a etiket commit'i
  -> Argo CD: airflow-jobs/<ad>-image ConfigMap'ini senkronlar
  -> DAG her calismada imaji ConfigMap'ten okur, KubernetesPodOperator ile airflow-jobs'ta pod baslatir
```

## Pipeline'lar (namespace: `ci`)
- **python-job-build** (topic `k3d-job`): uygulama reposu -> `python-test` (pytest) -> `kaniko-build` -> `gitops-update`
  (imaji Git'e yazar, Argo CD'nin senkronlamasini bekler).
- **spark-job-build** (topic `k3d-spark`): `kaniko-build` -> `image-test` (pytest **build edilen imajin icinde**:
  Java + PySpark) -> `gitops-update`.
- **dag-validate**: `airflow-demo-dags` reposunu klonlar, `apache/airflow` imajinda tum DAG'leri import testi yapar.

Ikisini de ci-poller push'tan ~1 dk sonra baslatir. Elle:
```bash
kubectl create -f tekton/runs/dag-validate-run.yaml
sed 's/APP_NAME/<ad>/g' tekton/runs/python-job-build-run.yaml | kubectl create -f -
```

## Ilgili repolar
- `airflow-demo-dags` - ortak DAG reposu; Airflow git-sync ile ceker
- `backstage-templates` - RHDH sablonlari (`python-airflow-job`, `pyspark-airflow-job`)
- `<is-adi>` - sablondan uretilen her is icin bir repo (topic `k3d-job` ya da `k3d-spark`)

> Demo icindir: sabit secret'lar ve admin/admin kullanicisi prod'a uygun degildir.
