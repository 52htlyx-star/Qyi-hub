#!/bin/bash
SIG=/workspace/ohos/ext/toolchains/lib/hap-sign-tool.jar
S=/workspace/harmony-qyi/build/sign
PROJ=/workspace/harmony-qyi
OUT=$PROJ/build/outputs/default
P12=$S/qyi.p12
PWD=123456
echo '=== 重建未签名 HAP ==='
python3 /workspace/pack_final.py | head -2
for V in A B; do
  echo "=== variant $V ==="
  python3 /workspace/mk_profile.py $V
  /opt/jdk/bin/java -jar $SIG sign-profile -mode localSign -keyAlias profileKey -keyPwd $PWD -profileCertFile $S/profile_chain.cer -inFile $S/profile_$V.json -signAlg SHA256withECDSA -keystoreFile $P12 -keystorePwd $PWD -outFile $S/profile_$V.p7b 2>&1 | tail -1
  /opt/jdk/bin/java -jar $SIG sign-app -mode localSign -keyAlias appKey -keyPwd $PWD -appCertFile $S/app_chain.cer -profileFile $S/profile_$V.p7b -profileSigned 1 -inFile $OUT/entry-default-unsigned.hap -signAlg SHA256withECDSA -keystoreFile $P12 -keystorePwd $PWD -outFile $OUT/entry-default-signed-$V.hap -compatibleVersion 12 -signCode 1 2>&1 | tail -1
  /opt/jdk/bin/java -jar $SIG verify-app -inFile $OUT/entry-default-signed-$V.hap -outCertChain $S/vc_$V.cer -outProfile $S/vp_$V.p7b 2>&1 | tail -1
done
ls -la $OUT