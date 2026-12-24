#!/usr/bin/env bash
# Puts the translation engine, its models and the page that runs them into one folder.
# Every file is compared with a known checksum.
set -euo pipefail
to="${1:?folder}"
here="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$to"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

check() { echo "$1  $2" | shasum -a 256 -c -; }

curl -sfL https://registry.npmjs.org/@browsermt/bergamot-translator/-/bergamot-translator-0.4.9.tgz | tar -xz -C "$work"
cp "$work"/package/worker/* "$to/"
check 748b2418418a2ffc6e70721aeb10098d8e6fb589ea156b91f4ae8bc3490d8f7a "$to/bergamot-translator-worker.js"
check 95a2b58dd6773bf1b3f345d71f9149928b9f75f4ec9c9064c0b3e42c298671b2 "$to/bergamot-translator-worker.wasm"
check 90257af9ee0758983501bdce77ca7ec168cd7360d4689298c20a81b0251d6b62 "$to/translator-worker.js"
cp "$here/Web/index.html" "$to/"

models=https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data/models
model() { # pair, release, checksums of the word list, the model and the vocabulary
  local name="${1/-/}"
  mkdir -p "$to/$1"
  local sums=("$3" "$4" "$5") index=0
  for file in "lex.50.50.$name.s2t.bin" "model.$name.intgemm.alphas.bin" "vocab.$name.spm"; do
    curl -sfL "$models/$1/$2/exported/$file.gz" | gunzip > "$to/$1/$file"
    check "${sums[$index]}" "$to/$1/$file"
    index=$((index + 1))
  done
}
model ro-en spring-2024_RwH0W_MDRK2BmZA6VzAmBg \
  d242745eadff6f345784fccf1d58046061501b28c8190ba5912a9da5f056cd2f \
  e7542557fc6dbafacddae7b48e67fcdb07bd67b3fb55a76139edf366eca5dbdb \
  2a690fbcd1b79bc9b99c43d582252720e0900245c82ecc813c8eb05cf063fd0c
model en-ro spring-2024_Ov3G4D_DRJa-4qTlILkPhg \
  508bce64a8bc906a99043ad2f4855b4662e06f8827c1c6a75ab83181b4f17f81 \
  aa98c415e5beb1c5ee2f7d2508a3bbba949be223d7d9e5e1788ad0ae8598dda5 \
  d89eedf6cbbcb30d7ed4b0b092189196ac2b010ec0c3ede33a6676b17ea1c95e
model ru-en next26_RSpwfHrcSUC_rKTnhOEXzw \
  c944e753f298bbdf6506388de7257fb48cbd12c83e2807e2c284fc323771895b \
  aa0efa194b3dbd2da129ba0b8db8ef139126cb0914e57072f62061294746f1e2 \
  de8af5f87e231ee4016cec4bb482e6b584cb1ca34dcb624fc7b8398f25bb35df
model en-ru student_base_AYqN3ysXRp2EGkEqeaA5Rg \
  3587f93c10c1d457f874c2ba7ff4d5e2686fdaf7f3fd179cfefeacab3c6990b9 \
  0ef9a209c5edc46692750e7505b3695655b1c7c3ec73058b641201ef18c481ce \
  56ee63e14e8cb926c394242adc3ed7cc602644c3d33058cff2ce2959d52a6258
