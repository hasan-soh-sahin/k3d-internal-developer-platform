#!/usr/bin/env bash
# Sifirdan demo ortami: k3d + Tekton + Airflow
# Onkosul: ./setup-mac.sh  (colima --cpu 6 --memory 10)
# Kullanim: GH_TOKEN=... ./bootstrap.sh        (INSTALL_RHDH=0 ile RHDH atlanir)
set -euo pipefail
cd "$(dirname "$0")"
GH_OWNER="${GH_OWNER:-hasan-soh-sahin}"
DAGS_REPO="${DAGS_REPO:-https://github.com/$GH_OWNER/airflow-demo-dags.git}"
INSTALL_RHDH="${INSTALL_RHDH:-1}"
: "${GH_TOKEN:?GH_TOKEN gerekli (repolar private)}"

k3d registry list | grep -q registry.localhost || k3d registry create registry.localhost --port 5050
k3d cluster list | grep -q airflow-demo || k3d cluster create airflow-demo -p "8080:80@loadbalancer" \
  --registry-use k3d-registry.localhost:5050 --k3s-arg "--disable=metrics-server@server:0" --wait
kubectl config use-context k3d-airflow-demo

# Tekton
kubectl apply -f https://storage.googleapis.com/tekton-releases/pipeline/latest/release.yaml
kubectl wait --for=condition=Available deploy --all -n tekton-pipelines --timeout=300s
kubectl apply -f https://storage.googleapis.com/tekton-releases/dashboard/latest/release.yaml
kubectl apply -f k8s/tekton-dashboard-ingress.yaml
kubectl wait --for=condition=Available deploy --all -n tekton-pipelines --timeout=300s
kubectl apply -f tekton/00-namespace-rbac.yaml -f tekton/tasks/ -f tekton/pipelines/

# Private repolar icin okuma secret'lari (GH_TOKEN ortam degiskeninden)
if [ -n "${GH_TOKEN:-}" ]; then
  kubectl create ns airflow --dry-run=client -o yaml | kubectl apply -f -
  kubectl -n airflow create secret generic git-credentials \
    --from-literal=GITSYNC_USERNAME=x-access-token --from-literal=GITSYNC_PASSWORD="$GH_TOKEN" \
    --from-literal=GIT_SYNC_USERNAME=x-access-token --from-literal=GIT_SYNC_PASSWORD="$GH_TOKEN" \
    --dry-run=client -o yaml | kubectl apply -f -
  kubectl -n ci create secret generic github-basic-auth --type=kubernetes.io/basic-auth \
    --from-literal=username=x-access-token --from-literal=password="$GH_TOKEN" --dry-run=client -o yaml \
    | kubectl annotate --local -f - tekton.dev/git-0=https://github.com -o yaml | kubectl apply -f -
  for sa in default deployer; do kubectl -n ci patch sa $sa -p '{"secrets":[{"name":"github-basic-auth"}]}'; done
fi

# Airflow
helm repo add apache-airflow https://airflow.apache.org >/dev/null 2>&1 || true
helm repo update apache-airflow
EXTRA=()
[ -n "$DAGS_REPO" ] && EXTRA=(-f k8s/airflow-gitsync-values.yaml --set dags.gitSync.repo="$DAGS_REPO")
helm upgrade --install airflow apache-airflow/airflow --version 1.22.0 -n airflow --create-namespace \
  -f k8s/airflow-values.yaml "${EXTRA[@]}" --timeout 15m --wait
# Python Airflow isleri: pod'larin kostugu namespace + Airflow/Tekton yetkileri + kota
kubectl apply -f k8s/airflow-jobs.yaml

# Argo CD (GitOps: Python islerinin imaj ConfigMap'lerini airflow-jobs'a, Streamlit uygulamalarini streamlit-apps'e
# senkronlar; Tekton sadece build + Git'e etiket yazar)
helm repo add argo https://argoproj.github.io/argo-helm >/dev/null 2>&1 || true
helm repo update argo
helm upgrade --install argocd argo/argo-cd --version 10.20.4 -n argocd --create-namespace \
  -f k8s/argocd-values.yaml --timeout 15m --wait
# Private repolar: owner altindaki tum https repolari icin tek kimlik bilgisi sablonu
kubectl -n argocd create secret generic github-repo-creds \
  --from-literal=type=git --from-literal=url="https://github.com/$GH_OWNER" \
  --from-literal=username=x-access-token --from-literal=password="$GH_TOKEN" \
  --dry-run=client -o yaml \
  | kubectl label --local -f - argocd.argoproj.io/secret-type=repo-creds -o yaml | kubectl apply -f -
kubectl apply -f argocd/tekton-rbac.yaml
# ci-poller: dakikada bir GitHub'i yoklar; 'k3d-job' (Python isi) ve 'k3d-app' (Streamlit) topic'li repolar
# icin Argo CD Application olusturur, yeni commit'te python-job-build / streamlit-build-deploy,
# airflow-demo-dags icin dag-validate baslatir (bkz. ci-poller/poll.sh)
kubectl -n ci create cm ci-poller-script --from-file=ci-poller/poll.sh --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f ci-poller/ci-poller.yaml
# RHDH Argo CD plugin'i icin salt-okunur 'rhdh' hesabina API token (argocd-values.yaml: accounts.rhdh)
ARGO=http://argocd.localhost:8080
until ARGO_SESSION=$(curl -sf -m 10 -X POST "$ARGO/api/v1/session" -H 'Content-Type: application/json' \
    -d '{"username":"admin","password":"admin"}' | python3 -c 'import json,sys;print(json.load(sys.stdin)["token"])') \
  && [ -n "$ARGO_SESSION" ]; do sleep 5; done
ARGOCD_AUTH_TOKEN=$(curl -sf -m 10 -X POST "$ARGO/api/v1/account/rhdh/token" -H "Authorization: Bearer $ARGO_SESSION" \
  -H 'Content-Type: application/json' -d "{\"id\":\"rhdh-plugin-$(date +%s)\"}" | python3 -c 'import json,sys;print(json.load(sys.stdin)["token"])')
[ -n "$ARGOCD_AUTH_TOKEN" ] || { echo "Argo CD rhdh token'i uretilemedi"; exit 1; }

# RHDH (Red Hat Developer Hub, community imaj)
if [ "$INSTALL_RHDH" = 1 ]; then
  helm repo add rhdh https://redhat-developer.github.io/rhdh-chart >/dev/null 2>&1 || true
  helm repo update rhdh
  kubectl create ns rhdh --dry-run=client -o yaml | kubectl apply -f -
  # Kubernetes plugin'i icin salt-okunur SA; token'i controller doldurana kadar bekle
  kubectl apply -f k8s/rhdh-k8s-reader.yaml
  until K8S_SA_TOKEN=$(kubectl -n rhdh get secret rhdh-k8s-reader-token -o jsonpath='{.data.token}' | base64 -d) \
    && [ -n "$K8S_SA_TOKEN" ]; do sleep 2; done
  kubectl -n rhdh create secret generic rhdh-secrets --from-literal=GITHUB_TOKEN="$GH_TOKEN" \
    --from-literal=K8S_SA_TOKEN="$K8S_SA_TOKEN" --from-literal=ARGOCD_AUTH_TOKEN="$ARGOCD_AUTH_TOKEN" \
    --dry-run=client -o yaml | kubectl apply -f -
  helm upgrade --install rhdh rhdh/backstage --version 7.0.1 -n rhdh -f k8s/rhdh-values.yaml \
    --set test.enabled=false --timeout 15m --wait
  echo "RHDH    : http://rhdh.localhost:8080  (guest girisi)"
fi

echo "Airflow : http://airflow.localhost:8080  (admin/admin)"
echo "Tekton  : http://tekton.localhost:8080"
echo "Argo CD : http://argocd.localhost:8080  (admin/admin)"
