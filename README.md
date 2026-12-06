# Internal Developer Platform on k3d

**▶ [Interactive walkthrough](https://hasan-soh-sahin.github.io/k3d-internal-developer-platform/walkthrough.html)**: follow one PySpark job from the RHDH form to its log in Airflow, step by step.

**Red Hat Developer Hub (Backstage) + Apache Airflow 3 + Tekton + Argo CD**, running on a laptop.

A local Internal Developer Platform (IDP) that mirrors a typical enterprise OpenShift setup. It is built around two roles:

- **Platform team**: owns RHDH, Airflow, Tekton, Argo CD and the software templates (the "golden paths").
- **Application teams**: fill in one form in RHDH, get a repository, CI, GitOps deployment and a scheduled Airflow job, then just `git push`.

The local stack swaps a few parts of the enterprise one:

| Enterprise | Here |
|---|---|
| OpenShift | k3d (k3s in Docker, on Colima) |
| GitLab webhooks | GitHub, plus a small polling CronJob (`ci-poller`), because webhooks can't reach `localhost` |
| Harbor | local k3d registry |

## What it does

```mermaid
flowchart LR
  dev([Application team]) -->|1. fills template| rhdh[RHDH / Backstage]
  rhdh -->|new repo + topic| app[(job repo<br/>main.py, requirements.txt,<br/>Dockerfile, tests)]
  rhdh -->|PR: dags/job.py| dags[(shared DAG repo)]
  rhdh -->|register| cat[Software Catalog]

  dev -->|2. git push| app
  poller[ci-poller<br/>CronJob] -->|polls by topic| app
  poller -->|creates| argoapp[Argo CD Application]
  poller -->|starts| tekton[Tekton pipeline<br/>pytest → Kaniko → tag commit]
  tekton -->|image| reg[(registry)]
  tekton -->|commit image tag| app
  argo[Argo CD] -->|syncs ConfigMap<br/>job-image| ns[airflow-jobs ns]

  dags -->|git-sync| airflow[Airflow 3]
  airflow -->|reads image from ConfigMap,<br/>KubernetesPodOperator| pod[job pod<br/>own image]
  pod --> ns
```

1. **Self-service templates (RHDH scaffolder).** One form creates:
   - a GitHub repository with code, `requirements.txt`, `Dockerfile`, tests and deploy manifests;
   - a pull request that adds the job's DAG to the shared DAG repository;
   - a catalog entry with Kubernetes, Tekton and Argo CD tabs.
2. **CI (Tekton).** Each push runs these steps:
   - tests;
   - an image build with Kaniko;
   - a commit of the new image tag back to Git.
   
   CI never runs `kubectl apply`.
3. **CD (Argo CD).** Argo CD syncs the job's `<job>-image` ConfigMap into the `airflow-jobs` namespace.
4. **Scheduling (Airflow 3).** The DAG reads the current image from that ConfigMap and runs the job in its own pod with `KubernetesPodOperator`.
   - Each team keeps its own dependencies in its own image.
   - Nothing is installed into Airflow's Python environment.

### Templates

| Template | Repo topic | Pipeline | Runs as |
|---|---|---|---|
| **Python Airflow Job** | `k3d-job` | `python-job-build`: pytest → Kaniko → GitOps update | Airflow DAG → pod |
| **PySpark Airflow Job** | `k3d-spark` | `spark-job-build`: Kaniko → pytest *inside the built image* (needs a JVM) → GitOps update | Airflow DAG → pod, Spark 4 `local[2]`, 2 Gi limit |
| **Streamlit App** | `k3d-app` | `streamlit-build-deploy`: Kaniko → Kustomize overlay update | Argo CD Deployment + Ingress |

The shared DAG repository has its own pipeline, `dag-validate`, which import-tests every DAG on each push.

## Repository layout

This repository is a public snapshot of three repositories that work together:

```
platform/    bootstrap scripts, Helm values, Tekton tasks/pipelines, ci-poller, airflow-jobs namespace (RBAC, quota)
templates/   RHDH software templates: python-airflow-job, pyspark-airflow-job, streamlit-app (+ local render script)
dags-repo/   shared Airflow DAG repository: example DAGs + DAG integrity test
```

To run it yourself, push each folder to its own repository:
- `platform/` → `airflow-demo-platform`
- `templates/` → `backstage-templates`
- `dags-repo/` → `airflow-demo-dags`

Then replace the GitHub owner `hasan-soh-sahin` with yours:

```bash
grep -rl hasan-soh-sahin . | xargs sed -i '' 's/hasan-soh-sahin/<your-github-user>/g'   # macOS sed
```

## Quick start (Apple Silicon Mac, 16 GB RAM)

```bash
cd platform
./setup-mac.sh                       # brew tools + Colima (6 CPU / 10 GB), DNS fix
export GH_TOKEN=<PAT with repo scope> # never commit it
./bootstrap.sh                       # k3d + registry + Tekton + Airflow + Argo CD + RHDH
```

| UI | URL | Login |
|---|---|---|
| RHDH | http://rhdh.localhost:8080 | guest |
| Airflow | http://airflow.localhost:8080 | admin / admin |
| Argo CD | http://argocd.localhost:8080 | admin / admin |
| Tekton Dashboard | http://tekton.localhost:8080 | – |

After bootstrap, create a job from RHDH and merge the DAG pull request. The first image builds automatically in about 1–3 minutes; PySpark takes about 5 minutes because the image is around 1.5 GB.

## Lessons learned

- **RHDH 2.x dynamic plugins.** The guest auth provider and the GitHub scaffolder module are dynamic plugins and are disabled by default. They must be enabled explicitly.
- **RHDH community plugins.** The Tekton and Argo CD plugins come from the community overlay OCI images.
- **RHDH Kubernetes plugin.** It ignores `skipTLSVerify`/`caData`. Set `NODE_EXTRA_CA_CERTS` to the service account CA instead.
- **GitOps discipline.** Only Argo CD applies manifests. With `selfHeal`, any manual `kubectl edit` is reverted within seconds, so all changes go through Git.
- **Argo CD ApplicationSet SCM provider.** It doesn't work for GitHub *user* accounts, only organisations. The poller does topic-based discovery instead (`topic:k3d-job`, one API call).
- **PySpark in a container.** If uid 1001 has no `/etc/passwd` entry, Hadoop's UGI fails with `invalid null input: name`. Add `useradd` to the Dockerfile.
- **Colima DNS.** The VM resolver can stall AAAA queries, which made image pulls slow or fail. Give both the VM and the Docker daemon explicit DNS servers.
- **LocalExecutor + KubernetesPodOperator.** Tasks run in the scheduler pod, so the scheduler's service account needs pod rights in the jobs namespace.

Most inline comments and the per-folder READMEs are in Turkish.

## Not production-ready

This is a demo:
- Fixed secrets and `admin/admin` logins.
- A single guest user.
- No SSO or RBAC yet; GitHub org teams, RHDH RBAC and Airflow/Argo CD roles are the next step.
