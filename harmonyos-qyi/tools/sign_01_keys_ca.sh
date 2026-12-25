#!/bin/bash
SIG=/workspace/ohos/ext/toolchains/lib/hap-sign-tool.jar
S=/workspace/harmony-qyi/build/sign
OUT=/workspace/harmony-qyi/build/outputs/default
P12=$S/qyi.p12
PWD=123456
rm -f $P12 $S/*.cer $S/*.p7b
echo '=== 1 生成应用密钥对 ==='
/opt/jdk/bin/java -jar $SIG generate-keypair -keyAlias appKey -keyPwd $PWD -keyAlg ECC -keySize NIST-P-256 -keystoreFile $P12 -keystorePwd $PWD 2>&1 | tail -2
echo '=== 2 生成 Profile 密钥对 ==='
/opt/jdk/bin/java -jar $SIG generate-keypair -keyAlias profileKey -keyPwd $PWD -keyAlg ECC -keySize NIST-P-256 -keystoreFile $P12 -keystorePwd $PWD 2>&1 | tail -2
echo '=== 3 生成根 CA ==='
/opt/jdk/bin/java -jar $SIG generate-ca -keyAlias caKey -keyPwd $PWD -keyAlg ECC -keySize NIST-P-256 -signAlg SHA256withECDSA -subject 'CN=Qyi Dev Root CA' -validity 3650 -keystoreFile $P12 -keystorePwd $PWD -outFile $S/ca.cer 2>&1 | tail -3
ls -la $S/ca.cer 2>/dev/null || echo CA_FAIL