#!/usr/bin/env bash
# Yeni Mac (Apple Silicon, 16GB) icin araclar + Colima VM
set -euo pipefail
command -v brew >/dev/null || { echo "Once Homebrew kur: https://brew.sh"; exit 1; }
brew install colima docker k3d kubectl helm git
# 16GB Mac: VM'e 10GB (Airflow + Tekton + RHDH ayni anda ~7GB kullanir)
# DNS: colima'nin ic resolver'i (192.168.5.1) AAAA sorgularinda SERVFAIL donuyor ya da ~4 sn bekletiyor;
# containerd (k3d node) imaj cekemiyor. Hem VM'e (--dns) hem Docker daemon'ina (docker.dns) 1.1.1.1 ver
colima list 2>/dev/null | grep -q Running || colima start --cpu 6 --memory 10 --disk 60 --dns 1.1.1.1 --dns 8.8.8.8
CFG="$HOME/.colima/default/colima.yaml"
if grep -q '^docker: {}$' "$CFG"; then
  printf '%s\n' '/^docker: {}$/c' 'docker:' '  dns: [1.1.1.1, 8.8.8.8]' '.' 'w' 'q' | ed -s "$CFG"
  colima stop && colima start   # k3d kurulmadan once: IP kaymasi riski yok
fi
docker info --format 'Docker hazir: CPUs={{.NCPU}} Mem={{.MemTotal}} DNS={{.DNS}}' 2>/dev/null \
  || docker info --format 'Docker hazir: CPUs={{.NCPU}} Mem={{.MemTotal}}'
