#!/bin/bash
SIG=/workspace/ohos/ext/toolchains/lib/hap-sign-tool.jar
S=/workspace/harmony-qyi/build/sign
OUT=/workspace/harmony-qyi/build/outputs/default
P12=$S/qyi.p12
PWD=123456
echo '=== 重新生成应用证书链 ==='
/opt/jdk/bin/java -jar $SIG generate-app-cert -keyAlias appKey -keyPwd $PWD -issuer 'CN=Qyi Dev Root CA' -issuerKeyAlias caKey -issuerKeyPwd $PWD -subject 'CN=Qyi App' -validity 1095 -signAlg SHA256withECDSA -keystoreFile $P12 -keystorePwd $PWD -outFile $S/app_chain.cer -outForm certChain -rootCaCertFile $S/ca.cer -subCaCertFile $S/ca.cer 2>&1 | tail -2
python3 /workspace/mk_profile.py
echo '=== 重签 profile（内含新的 app 证书）==='
/opt/jdk/bin/java -jar $SIG sign-profile -mode localSign -keyAlias profileKey -keyPwd $PWD -profileCertFile $S/profile_chain.cer -inFile $S/profile.json -signAlg SHA256withECDSA -keystoreFile $P12 -keystorePwd $PWD -outFile $S/profile.p7b 2>&1 | tail -2
echo '=== 签 HAP ==='
/opt/jdk/bin/java -jar $SIG sign-app -mode localSign -keyAlias appKey -keyPwd $PWD -appCertFile $S/app_chain.cer -profileFile $S/profile.p7b -profileSigned 1 -inFile $OUT/entry-default-unsigned.hap -signAlg SHA256withECDSA -keystoreFile $P12 -keystorePwd $PWD -outFile $OUT/entry-default-signed.hap -compatibleVersion 12 -signCode 1 2>&1 | tail -4
ls -la $OUT
echo '=== 验证签名 ==='
/opt/jdk/bin/java -jar $SIG verify-app -inFile $OUT/entry-default-signed.hap -outCertChain $S/verify_chain.cer -outProfile $S/verify_profile.json 2>&1 | tail -6