#!/usr/bin/env bash
set -euo pipefail
mode=panel
if [[ ${1:-} == local ]]; then
  mode=local
  test -s harmony/entry/libs/arm64-v8a/libfunclash_api.so
  test -s harmony/entry/libs/arm64-v8a/libfunclash.so
  cp harmony/local/{LocalHost,FunClashVpn}.ets harmony/entry/src/main/ets/pages/
  jq '.module.requestPermissions += [{"name":"ohos.permission.GET_NETWORK_INFO"}] |
    .module.extensionAbilities=[{"name":"FunClashVpn","srcEntry":"./ets/pages/FunClashVpn.ets","type":"vpn","exported":false}]' \
    harmony/entry/src/main/module.json5 > "$RUNNER_TEMP/module.json5"
  mv "$RUNNER_TEMP/module.json5" harmony/entry/src/main/module.json5
  cp -r harmony/local/types harmony/entry/
  jq '.dependencies["libfunclash.so"]="file:./types"' harmony/entry/oh-package.json5 > "$RUNNER_TEMP/package.json5"
  mv "$RUNNER_TEMP/package.json5" harmony/entry/oh-package.json5
fi
sed -i '/^[/][/]# sourceMappingURL=flutter[.]js[.]map$/d' harmony/entry/src/main/resources/rawfile/panel/flutter{,_bootstrap}.js
node --experimental-strip-types harmony/paths.test.mjs
node --experimental-strip-types harmony/vpn.test.mjs
node --experimental-strip-types harmony/picker.test.mjs
IFS=+ read -r version code <<< "$(yq -r .version pubspec.yaml)"
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && $code =~ ^[1-9][0-9]*$ ]]
jq --arg version "$version" --argjson code "$code" '.app.versionName=$version | .app.versionCode=$code' \
  harmony/AppScope/app.json5 > "$RUNNER_TEMP/app.json5"
mv "$RUNNER_TEMP/app.json5" harmony/AppScope/app.json5
docker run --rm -v "$PWD/harmony:/workspace" ghcr.io/dalongzhuazi/harmonyos-ci@sha256:07433d62987065c0423025abeeb9ae35eabd21f7394b109ae6c9d74e679c41b1 bash -ec '
  ohpm install --all
  hvigorw assembleApp --mode project -p product=default -p buildMode=release --no-daemon'
python3 harmony/check.py "$mode"
cd dist
test -s "FunClash-$version-harmony-$mode-unsigned.hap"
sha256sum *.hap > SHA256SUMS
sha256sum -c SHA256SUMS
