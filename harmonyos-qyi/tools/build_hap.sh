#!/bin/bash
# Qyi HarmonyOS HAP 全流程构建：ArkTS 编译 -> modules.abc -> 打包 -> 签名
set -e
PROJ=/workspace/harmony-qyi
SDK=/workspace/ohos/ext
LOADER=$SDK/ets/build-tools/ets-loader
TC=$SDK/toolchains
ES2ABC=$LOADER/bin/ark/build/bin/es2abc
JAVA=/opt/jdk/bin/java
NODE=node
BUILD=$PROJ/build/default/intermediates
OUT=$PROJ/build/outputs/default
CACHE=$PROJ/build/default/cache
BUNDLE=com.qyi.app

rm -rf $PROJ/build/default/intermediates $CACHE $OUT
mkdir -p $BUILD/ets $BUILD/res $OUT $CACHE

echo '== [1/6] 生成 module.json 与 loader 用中间文件 =='
cd $LOADER
$NODE -e "
const fs=require('fs'), j5=require('json5');
const obj=j5.parse(fs.readFileSync('$PROJ/entry/src/main/module.json5','utf8'));
const prof=JSON.parse(fs.readFileSync('$PROJ/entry/src/main/resources/base/profile/main_pages.json','utf8'));
obj.module.pages=prof.src;
fs.writeFileSync('$BUILD/module.json', JSON.stringify(obj,null,2));
// loader 入口文件：只保留 ability 一个入口（页面由 ability 静态引入，保证单 bundle）
const loaderJson={ pages: [], module: obj.module };
fs.writeFileSync('$BUILD/loader_module.json', JSON.stringify(loaderJson,null,2));
console.log('  pages:', JSON.stringify(prof.src));
"

echo '== [2/6] restool 编译资源 =='
"$TC/restool" -i "$PROJ/entry/src/main" -o "$BUILD/res" -p $BUNDLE -j "$BUILD/module.json" -r "$BUILD/ResourceTable.js" -f | tail -2

echo '== [3/6] 编译 ArkTS =='
cat > $BUILD/build.json <<EOF
{
  "compileMode": "jsbundle",
  "projectRootPath": "$PROJ",
  "modulePathMap": { "entry": "$PROJ/entry" },
  "moduleName": "entry",
  "isOhosTest": false,
  "pandaMode": "es2abc",
  "packageManagerType": "ohpm",
  "workers": [],
  "compileEntry": [],
  "otherCompileFiles": [],
  "oh-exports": [],
  "buildArkMode": "debug",
  "anBuildMode": "noAOT"
}
EOF

export compileMode=jsbundle
export compileTool=webpack
export abilityType=page
export aceCompileMode=module
export watchMode=false
export isFaMode=false
export cachePath=$CACHE
export minPlatformVersion=12
export panda=es2abc
export nodeJs=$NODE
export aceModuleRoot=$PROJ/entry/src/main/ets
export aceModuleBuild=$BUILD/ets
export aceManifestPath=$BUILD/loader_module.json
export aceModuleJsonPath=$BUILD/loader_module.json
export aceProfilePath=$PROJ/entry/src/main/resources/base/profile
export aceBuildJson=$BUILD/build.json
export appResource=$BUILD/res/ResourceTable.txt
export compilerType=ark
export buildMode=debug

cd $LOADER
$NODE --max-old-space-size=8192 node_modules/webpack/bin/webpack.js --config webpack.config.js --env aceModuleRoot=$PROJ/entry/src/main/ets --env aceModuleBuild=$BUILD/ets --env aceManifestPath=$BUILD/loader_module.json --env aceModuleJsonPath=$BUILD/loader_module.json --env aceProfilePath=$PROJ/entry/src/main/resources/base/profile --env aceBuildJson=$BUILD/build.json --env compilerType=ark --env buildMode=debug --env sourceMap=none > $BUILD/arkts.log 2>&1 || true
grep -E 'COMPILE RESULT' $BUILD/arkts.log | tail -2 || true
find $BUILD/ets -name '*.abc' | head

echo '== [4/6] 汇总 modules.abc =='
cd $BUILD/ets
mkdir -p abc_out
for f in $(find . -name '*.abc' ! -name 'modules.abc'); do cp $f abc_out/; done
ls -la abc_out
if [ -f abc_out/EntryAbility.abc ]; then cp abc_out/EntryAbility.abc modules.abc; fi
ls -la modules.abc

echo '== [5/6] 生成 pack.info =='
cat > $BUILD/pack.info <<EOF
{
  "summary": {
    "app": {
      "bundleName": "$BUNDLE",
      "version": { "code": 11, "name": "1.1.5-raymu" },
      "icon": "\$media:icon",
      "label": "\$string:app_name"
    },
    "modules": [ {
      "mainAbility": "EntryAbility",
      "deviceType": [ "phone", "tablet" ],
      "distro": {
        "deliveryWithInstall": true,
        "installationFree": false,
        "moduleName": "entry",
        "moduleType": "entry"
      },
      "abilities": [ {
        "name": "EntryAbility",
        "srcEntry": "./ets/entryability/EntryAbility.ets",
        "description": "\$string:EntryAbility_desc",
        "icon": "\$media:icon",
        "label": "\$string:EntryAbility_label",
        "startWindowIcon": "\$media:icon",
        "startWindowBackground": "\$color:start_window_background",
        "exported": true,
        "skills": [ { "entities": [ "entity.system.home" ], "actions": [ "action.system.home" ] } ]
      } ]
    } ]
  },
  "packages": [ {
    "deviceType": [ "phone", "tablet" ],
    "moduleType": "entry",
    "deliveryWithInstall": true,
    "name": "$BUNDLE"
  } ]
}
EOF

echo '== [6/6] 打包 HAP =='
cd $BUILD
$JAVA -jar $TC/lib/app_packing_tool.jar --mode hap --hap-path $OUT/entry-default-unsigned.hap --pack-info-path $BUILD/pack.info --resources-path $BUILD/res/resources --index-path $BUILD/res/resources.index --ets-path $BUILD/ets --json-path $BUILD/module.json --bundle-name $BUNDLE --min-api-version 12 --api-release-type Release --device-types phone,tablet --build-version 1.1.5 2>&1 | tail -6 || true
ls -la $OUT