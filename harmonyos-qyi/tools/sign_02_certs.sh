#!/bin/bash
SIG=/workspace/ohos/ext/toolchains/lib/hap-sign-tool.jar
S=/workspace/harmony-qyi/build/sign
OUT=/workspace/harmony-qyi/build/outputs/default
P12=$S/qyi.p12
PWD=123456
echo '=== 4 生成应用证书 ==='
/opt/jdk/bin/java -jar $SIG generate-app-cert -keyAlias appKey -keyPwd $PWD -issuer 'CN=Qyi Dev Root CA' -issuerKeyAlias caKey -issuerKeyPwd $PWD -subject 'CN=Qyi App' -validity 1095 -signAlg SHA256withECDSA -keystoreFile $P12 -keystorePwd $PWD -outFile $S/app.cer -outForm cert 2>&1 | tail -2
echo '=== 5 生成 Profile 证书链 ==='
/opt/jdk/bin/java -jar $SIG generate-profile-cert -keyAlias profileKey -keyPwd $PWD -issuer 'CN=Qyi Dev Root CA' -issuerKeyAlias caKey -issuerKeyPwd $PWD -subject 'CN=Qyi Profile' -validity 1095 -signAlg SHA256withECDSA -keystoreFile $P12 -keystorePwd $PWD -outFile $S/profile_chain.cer -outForm certChain -rootCaCertFile $S/ca.cer -subCaCertFile $S/ca.cer 2>&1 | tail -2
ls -la $S/*.cer