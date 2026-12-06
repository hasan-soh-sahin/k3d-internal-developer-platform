#!/bin/sh
# GitHub webhook'lari lokal cluster'a ulasamaz; bunun yerine dakikada bir GitHub'i yoklar:
#  - $JOB_TOPIC topic'li ve deploy/k3d/kustomization.yaml iceren her repo = Python Airflow isi:
#      Argo CD Application'i ($JOB_NAMESPACE, <ad>-image ConfigMap'i), yeni commit'te python-job-build
#      (test -> imaj -> Git'e etiket)
#  - $SPARK_TOPIC topic'li ve deploy/k3d/kustomization.yaml iceren her repo = PySpark Airflow isi: Python isiyle
#      ayni (Argo CD -> $JOB_NAMESPACE, <ad>-image ConfigMap'i), yeni commit'te spark-job-build
#      (imaj -> testler imajin icinde -> Git'e etiket)
#  - $WEB_TOPIC topic'li ve deploy/overlays/k3d/kustomization.yaml iceren her repo = Streamlit web uygulamasi:
#      Argo CD Application'i ($WEB_NAMESPACE, Deployment/Service/Ingress), yeni commit'te streamlit-build-deploy
#  - $DAGS_REPO: yeni commit'te dag-validate baslatir
# Pipeline'in kendi commit'leri ($BOT_NAME) yeni build tetiklemez (dongu olmasin); ama bir repo
# bu cluster'da ilk kez goruluyorsa (state yok) her durumda build edilir (registry bos olabilir).
# Son tetiklenen commit'ler: ci/ci-poller-state ConfigMap'i.
set -eu
API=https://api.github.com
AUTH="Authorization: Bearer $GH_TOKEN"
STATE=ci-poller-state

gh() { curl -sf -m 20 -H "$AUTH" -H 'Accept: application/vnd.github+json' "$API$1"; }

kubectl -n ci get cm "$STATE" >/dev/null 2>&1 || kubectl -n ci create cm "$STATE"
state_json=$(kubectl -n ci get cm "$STATE" -o json)

ensure_application() {  # $1=repo $2=path $3=namespace
  cat <<EOF | kubectl apply -f - >/dev/null
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: $1
  namespace: argocd
  labels: { app.kubernetes.io/managed-by: ci-poller }
spec:
  project: default
  source:
    repoURL: https://github.com/$OWNER/$1.git
    targetRevision: main
    path: $2
  destination:
    server: https://kubernetes.default.svc
    namespace: $3
  syncPolicy:
    automated: { prune: true, selfHeal: true }
    syncOptions: [CreateNamespace=true]
EOF
}

start_run() {  # $1=repo $2=pipeline $3=serviceAccount $4=sha
  extra=""
  [ "$2" != dag-validate ] && extra="    - { name: app-name, value: $1 }"
  cat <<EOF | kubectl create -f - -o name
apiVersion: tekton.dev/v1
kind: PipelineRun
metadata:
  generateName: $2-
  namespace: ci
  labels:
    backstage.io/kubernetes-id: $1
    ci-poller/commit: "$4"
spec:
  pipelineRef: { name: $2 }
  taskRunTemplate: { serviceAccountName: $3 }
  params:
    - { name: repo-url, value: "https://github.com/$OWNER/$1.git" }
$extra
  workspaces:
    - name: shared
      volumeClaimTemplate:
        spec:
          accessModes: [ReadWriteOnce]
          resources: { requests: { storage: 1Gi } }
EOF
}

trigger() {  # $1=repo $2=pipeline $3=serviceAccount: main'de yeni commit varsa pipeline baslat
  commit=$(gh "/repos/$OWNER/$1/commits/main") || { echo "$1: main okunamadi, atlandi"; return 0; }
  sha=$(echo "$commit" | jq -r '.sha[0:7]')
  author=$(echo "$commit" | jq -r '.commit.author.name')
  last=$(echo "$state_json" | jq -r --arg r "$1" '.data[$r] // ""')

  [ "$sha" = "$last" ] && return 0
  if [ -n "$last" ] && [ "$author" = "$BOT_NAME" ]; then
    kubectl -n ci patch cm "$STATE" --type merge -p "{\"data\":{\"$1\":\"$sha\"}}" >/dev/null
    return 0   # pipeline'in kendi etiket commit'i
  fi

  run=$(start_run "$1" "$2" "$3" "$sha")
  kubectl -n ci patch cm "$STATE" --type merge -p "{\"data\":{\"$1\":\"$sha\"}}" >/dev/null
  echo "$1@$sha ($author) -> $run"
}

# $1=topic $2=deploy yolu $3=hedef namespace $4=pipeline. Repolar topic aramasiyla bulunur (RHDH
# sablonlari publish:github'da ekler). Hesaptaki tum repolari taramak dakikada 100+ API cagrisi =
# GitHub saatlik limitini asar; arama tek cagri.
scan() {
  repos=$(gh "/search/repositories?q=user:$OWNER+topic:$1+archived:false&per_page=100" | jq -r '.items[].name') \
    || { echo "GitHub aramasi basarisiz (topic:$1)"; failed=1; return 0; }
  for repo in $repos; do
    if ! gh "/repos/$OWNER/$repo/contents/$2/kustomization.yaml" >/dev/null 2>&1; then
      echo "$repo: '$1' topic'i var ama $2 yok, atlandi"; continue
    fi
    ensure_application "$repo" "$2" "$3"
    trigger "$repo" "$4" deployer
  done
}

failed=0
scan "$JOB_TOPIC" deploy/k3d "$JOB_NAMESPACE" python-job-build
scan "$SPARK_TOPIC" deploy/k3d "$JOB_NAMESPACE" spark-job-build
scan "$WEB_TOPIC" deploy/overlays/k3d "$WEB_NAMESPACE" streamlit-build-deploy
trigger "$DAGS_REPO" dag-validate default
exit $failed
