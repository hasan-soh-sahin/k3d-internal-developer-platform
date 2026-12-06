# airflow-demo-dags

k3d uzerindeki demo Airflow'un DAG reposu. Airflow bu repoyu **git-sync** ile `main` branch'inden ~30 sn'de bir ceker.

| DAG | Aciklama |
|---|---|
| `hello_world` | 3 adimli basit TaskFlow zinciri |
| `etl_demo` | Sahte satis verisi -> bolge bazli ozet |

## CI (Tekton)
`airflow-demo-platform` reposundaki `dag-validate` pipeline'i `tests/test_dag_integrity.py` ile tum DAG'lerin import edilebildigini dogrular.
`main`'e her push'tan sonra ~1 dk icinde otomatik calisir (cluster'daki `ci-poller`); sonuclar RHDH'de bu bilesenin Tekton sekmesinde.

Yeni DAG eklemek: `dags/` altina dosya ekle -> push -> Airflow UI'da ~30 sn icinde gorunur.

## Python Airflow isleri (ortak repo)
RHDH'deki **"Python Airflow Isi"** sablonu her yeni is icin bu repoya `dags/<is_adi>.py` ekleyen bir PR acar.
Isin kodu, `requirements.txt`'i ve imaji kendi reposundadir (`hasan-soh-sahin/<is-adi>`); buradaki DAG yalnizca
zamanlamayi tanimlar ve o imaji `airflow-jobs` namespace'inde **KubernetesPodOperator** ile calistirir:

- `imaj_bul`: Argo CD'nin senkronladigi `airflow-jobs/<is-adi>-image` ConfigMap'inden guncel imaji okur
- `calistir`: imaji pod olarak calistirir, loglari Airflow task loguna aktarir

Kurallar: her DAG'de `tags` zorunlu (test kontrol eder); is kutuphaneleri buraya degil isin `requirements.txt`'ine eklenir.
Siklik/retry gibi zamanlama ayarlari icin ilgili `dags/<is_adi>.py` dosyasini degistirin.
