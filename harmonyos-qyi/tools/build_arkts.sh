#!/bin/bash
# ============================================================
# Qyi HarmonyOS (ArkTS) 构建脚本
# 直接调用 OpenHarmony SDK 6.1 工具链，不依赖 DevEco Studio
#   1) module.json5 -> 中间 module.json（FA 风格，顶层 pages）
#   2) restool 编译资源 -> resources.index + resources/
#   3) ets-loader(webpack) 编译 ArkTS -> ets/modules.abc
# ============================================================
set -e

SDK_ROOT=/workspace/ohos/ext
LOADER="$SDK_ROOT/ets/build-tools/ets-loader"
TC="$SDK_ROOT/toolchains"
PROJ=/workspace/harmony-qyi
NODE=node

BUILD="$PROJ/build/default/intermediates"
CACHE="$PROJ/build/default/cache"

BUNDLE=com.qyi.app

rm -rf "$PROJ/build/default/intermediates" "$CACHE"
mkdir -p "$BUILD/ets" "$BUILD/res" "$CACHE"

echo "==> [1/5] 生成中间 module.json"
cd "$LOADER"
$NODE -e "
const fs=require('fs'), j5=require('json5');
const obj=j5.parse(fs.readFileSync('$PROJ/entry/src/main/module.json5','utf8'));
// 展开 \$profile:main_pages -> 页面数组（对应 hvigor ProcessProfile 的产物）
const prof=JSON.parse(fs.readFileSync('$PROJ/entry/src/main/resources/base/profile/main_pages.json','utf8'));
obj.module.pages=prof.src;
const out={ pages: prof.src, module: obj.module };
fs.writeFileSync('$BUILD/module.json', JSON.stringify(out,null,2));
console.log('  pages:', JSON.stringify(prof.src));
"

echo "==> [2/5] 编译资源 (restool)"
"$TC/restool" -i "$PROJ/entry/src/main" -o "$BUILD/res" -p "$BUNDLE" -j "$BUILD/module.json" -r "$BUILD/ResourceTable.js" -f | tail -2

echo "==> [3/5] 编译 ArkTS (ets-loader + es2abc)"
cat > "$BUILD/build.json" <<EOF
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
export cachePath="$CACHE"
export minPlatformVersion=12
export panda=es2abc
export nodeJs="$NODE"
export aceModuleRoot="$PROJ/entry/src/main/ets"
export aceModuleBuild="$BUILD/ets"
export aceManifestPath="$BUILD/module.json"
export aceModuleJsonPath="$BUILD/module.json"
export aceProfilePath="$PROJ/entry/src/main/resources/base/profile"
export aceBuildJson="$BUILD/build.json"
export appResource="$BUILD/res/ResourceTable.txt"
export compilerType=ark
export buildMode=debug

cd "$LOADER"










echo "==> [4/5] 合并 abc -> modules.abc"
cd "$BUILD/ets"
find . -name "*.abc" | head -20
"$LOADER/bin/ark/build/bin/merge_abc" --input . --output modules.abc --outputFilePath . || true
ls -la "$BUILD/ets"

echo "==> [5/5] 产物:"
ls -la "$BUILD/ets" | head -20
