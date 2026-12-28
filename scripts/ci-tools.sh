#!/usr/bin/env bash
# Інструменти для GitHub Actions: фіксовані версії, кожен архів звіряється з sha256, записаним тут.
set -euo pipefail
BIN="${BIN:-$HOME/.local/bin}"; mkdir -p "$BIN"
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
get() { # ім'я url sha256 [шлях у архіві]
  local name=$1 url=$2 sum=$3 member=${4:-$1}
  curl -sSfL "$url" -o "$work/$name.tgz"
  echo "$sum  $work/$name.tgz" | sha256sum -c --quiet
  tar -xzf "$work/$name.tgz" -C "$work" "$member"
  install -m 0755 "$work/$member" "$BIN/$name"
}
for t in "$@"; do
  case $t in
    crane) get crane https://github.com/google/go-containerregistry/releases/download/v0.22.1/go-containerregistry_Linux_x86_64.tar.gz 0ab7a1d6932a213aed964ce97666c3077fe691c8606413674a8b3e0b9ec4cda0 ;;
    trivy) get trivy https://github.com/aquasecurity/trivy/releases/download/v0.77.0/trivy_0.77.0_Linux-64bit.tar.gz c9504e6ff8184b91e8e7266c84ad8538f76347f1e5488e07cb083855883cd9a6 ;;
    syft) get syft https://github.com/anchore/syft/releases/download/v1.58.0/syft_1.58.0_linux_amd64.tar.gz 8bf6b1b9f1cd0b9eaca595f8f4b45f5d2815850a5b0f78d31fac0023772d24e8 ;;
    gitleaks) get gitleaks https://github.com/gitleaks/gitleaks/releases/download/v8.30.1/gitleaks_8.30.1_linux_x64.tar.gz 551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb ;;
    kubeconform) get kubeconform https://github.com/yannh/kubeconform/releases/download/v0.8.0/kubeconform-linux-amd64.tar.gz 9bc2bffbf71f261128533edaf912153948b7ff238f9a531ae6d34466ec287883 ;;
    kube-linter) get kube-linter https://github.com/stackrox/kube-linter/releases/download/v0.8.3/kube-linter-linux.tar.gz 1a6d8419b11971372971fdbc22682b684ebfb7cf1c39591662d1b6ca736c41df ;;
    *) echo "невідомий інструмент $t" >&2; exit 1 ;;
  esac
done
echo "$BIN" >> "${GITHUB_PATH:-/dev/null}"
