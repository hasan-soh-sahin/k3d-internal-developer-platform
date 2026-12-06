#!/usr/bin/env bash
# Colima (Docker) yeniden baslatildiktan sonra k3d cluster'ini onarir:
#  1) k3s node IP kaymasi: registry node'un eski IP'sini kaptiysa k3s
#     "failed to find interface with specified node ip" ile surekli kapanir.
#  2) CoreDNS NodeHosts: k3s yeniden baslayinca k3d'nin ekledigi
#     k3d-registry.localhost kaydi silinir -> kaniko push "no such host".
# Tekrar calistirmak guvenlidir.
set -euo pipefail
NET=k3d-airflow-demo
NODE=k3d-airflow-demo-server-0
LB=k3d-airflow-demo-serverlb
REG=k3d-registry.localhost

ip_of() { docker inspect -f "{{(index .NetworkSettings.Networks \"$NET\").IPAddress}}" "$1"; }

# 1) Node IP
want=$(docker logs "$NODE" 2>&1 | grep -oE -- '--node-ip=[0-9.]+' | head -1 | cut -d= -f2)
have=$(ip_of "$NODE")
if [ -n "$want" ] && [ "$want" != "$have" ]; then
  echo "Node IP kaymis: $have -> $want olarak geri aliniyor"
  docker network disconnect "$NET" "$REG"
  docker stop "$NODE" >/dev/null
  docker network disconnect "$NET" "$NODE"
  docker network connect --ip "$want" --alias "$NODE" "$NET" "$NODE"
  docker network connect --alias "$REG" "$NET" "$REG"
  docker start "$NODE" >/dev/null
  docker restart "$LB" >/dev/null
else
  echo "Node IP dogru: $have"
fi

echo -n "API bekleniyor"
until kubectl get nodes >/dev/null 2>&1; do echo -n .; sleep 3; done; echo

# 2) CoreDNS NodeHosts'a registry kaydi
regip=$(ip_of "$REG")
hosts=$(kubectl -n kube-system get cm coredns -o jsonpath='{.data.NodeHosts}')
if ! grep -q " $REG\$" <<<"$hosts"; then
  echo "NodeHosts'a ekleniyor: $regip $REG"
  hosts=$(printf '%s\n%s %s' "$hosts" "$regip" "$REG")
  kubectl -n kube-system patch cm coredns --type merge \
    -p "$(python3 -c 'import json,sys;print(json.dumps({"data":{"NodeHosts":sys.argv[1]+"\n"}}))' "$hosts")"
else
  echo "NodeHosts'ta registry kaydi var"
fi
kubectl get nodes
