#!/bin/bash
# ===================================================================
# 用你自己的（华为开发者 / 任意 CA）profile 与证书，重新签 Qyi HAP
#
# 用法：
#   bash tools/reshare.sh <profile.p7b> <app_cert_chain.cer> <keystore.p12> \
#        <keyAlias> <keyPwd> <keystorePwd> [in.hap] [out.hap]
#
# 例：
#   bash tools/reshare.sh my.p7b my_chain.cer my.p12 ohos-app1-key-v1 \
#        123456 123456 entry-default-unsigned.hap Qyi_signed.hap
#
# 需要的工具：OpenHarmony SDK 的 toolchains/lib/hap-sign-tool.jar
# ===================================================================
set -e
PROFILE=$1
CERT=$2
P12=$3
ALIAS=$4
KEYPWD=$5
STOREPWD=$6
IN=${7:-entry-default-unsigned.hap}
OUT=${8:-Qyi_signed.hap}
SIG=${HAP_SIGN_TOOL:-/workspace/ohos/ext/toolchains/lib/hap-sign-tool.jar}
JAVA=${JAVA:-/opt/jdk/bin/java}
if [ ! -f "$SIG" ]; then
  echo "找不到 hap-sign-tool.jar，请设置 HAP_SIGN_TOOL 环境变量指向 SDK 的 toolchains/lib/hap-sign-tool.jar"
  exit 1
fi
$JAVA -jar "$SIG" sign-app -mode localSign \
  -keyAlias "$ALIAS" -keyPwd "$KEYPWD" \
  -appCertFile "$CERT" \
  -profileFile "$PROFILE" -profileSigned 1 \
  -inFile "$IN" -signAlg SHA256withECDSA \
  -keystoreFile "$P12" -keystorePwd "$STOREPWD" \
  -outFile "$OUT" -compatibleVersion 12 -signCode 1
echo "已生成：$OUT"
"$JAVA" -jar "$SIG" verify-app -inFile "$OUT" -outCertChain ./verify_chain.cer -outProfile ./verify_profile.p7b | tail -2