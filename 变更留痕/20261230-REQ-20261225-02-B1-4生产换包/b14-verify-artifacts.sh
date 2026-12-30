#!/bin/bash
# B1-4 生产三件套准入校验＋与测试机已验包逐字节对照（本地只读＋临时解包）
set -u
R=/d/Freecpu/vscode/utc/utc-admin-web/var/tmp/req20261230-b14-prod-dist
cd "$R"
echo ===SHA_C_OK_COUNT===
(cd dist-c34d51b && sha256sum -c ../SHA256SUMS.txt | grep -c ': OK$')
echo ===SHA_C_FAILED_COUNT===
(cd dist-c34d51b && sha256sum -c ../SHA256SUMS.txt | grep -c 'FAILED' || true)
echo ===CR_IN_SUMS===
tr -cd '\r' < SHA256SUMS.txt | wc -c
echo ===CR_IN_BUILDINFO===
tr -cd '\r' < BUILD-INFO | wc -c
echo ===BACKSLASH_ENTRIES===
grep -c '\\' SHA256SUMS.txt || true
echo ===INDEX_ROOT_AND_RELREF===
test -f dist-c34d51b/index.html && echo INDEX_AT_ROOT
grep -o 'src="[^"]*"\|href="[^"]*"' dist-c34d51b/index.html
echo ===VS_TEST_TAR===
T=/tmp/b14-prod-cmp-$$
mkdir -p "$T"
tar -xzf /d/Freecpu/vscode/runyd-unicard-utc-hub/var/tmp/dist-c34d51b.tar.gz -C "$T"
if diff -r dist-c34d51b "$T"; then echo DIFF_ZERO_67of67; else echo DIFF_FOUND; fi
rm -rf "$T"
echo ===DONE===