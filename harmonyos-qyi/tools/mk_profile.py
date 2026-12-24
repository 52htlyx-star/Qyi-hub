import json, os, sys, time, uuid
S = '/workspace/harmony-qyi/build/sign'
variant = sys.argv[1] if len(sys.argv) > 1 else 'A'
tpl = json.load(open('/workspace/ohos/ext/toolchains/lib/UnsgnedDebugProfileTemplate.json'))
cert = open(os.path.join(S, 'app.cer')).read()
tpl['bundle-info']['bundle-name'] = 'com.qyi.app'
now = int(time.time())
tpl['validity'] = {'not-before': now - 86400, 'not-after': now + 3650 * 86400}
tpl['uuid'] = str(uuid.uuid4())
tpl['version-code'] = 11
tpl['version-name'] = '1.1.5-レイム'
tpl['bundle-info']['development-certificate'] = cert
ids = tpl.get('debug-info', {}).get('device-ids', [])
if not ids:
    ids = ['69C7505BE341BDA5948C3C0CB44ABCD530296054159EFE0BD16A16CD0129CC42']
udid_file = '/workspace/ohos_udid.txt'
if os.path.exists(udid_file):
    extra = [l.strip() for l in open(udid_file) if l.strip()]
    if extra:
        ids = extra
tpl.setdefault('debug-info', {})['device-ids'] = ids
if variant == 'B':
    tpl['bundle-info']['developer-id'] = 'Qyi Dev Root CA'
    tpl['acls'] = {'allowed-acls': []}
    tpl['permissions'] = {'restricted-permissions': []}
out = os.path.join(S, 'profile_' + variant + '.json')
json.dump(tpl, open(out, 'w'), indent=2, ensure_ascii=False)
print(out)
print('  uuid       =', tpl['uuid'])
print('  developer  =', tpl['bundle-info']['developer-id'])
print('  acls       =', tpl['acls'])
print('  version    =', tpl['version-code'], tpl['version-name'])
print('  device-ids =', len(ids))