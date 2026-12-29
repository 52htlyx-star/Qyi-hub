import json
B = '/workspace/harmony-qyi/build/default/intermediates'
app = json.load(open('/workspace/harmony-qyi/AppScope/app.json5'))['app']
mod = json.load(open(B + '/res2/module.json'))['module']
mod['distro'] = {
  'moduleType': 'entry',
  'moduleName': 'entry',
  'deliveryWithInstall': True,
  'installationFree': False
}
json.dump({'app': app, 'module': mod}, open(B + '/pkg_module.json', 'w'), indent=2)
print('pkg_module.json with distro ok')