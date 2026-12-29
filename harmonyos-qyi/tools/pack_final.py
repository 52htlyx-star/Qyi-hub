import json, os, zipfile
BUILD = '/workspace/harmony-qyi/build/default/intermediates'
OUT = '/workspace/harmony-qyi/build/outputs/default'
os.makedirs(OUT, exist_ok=True)
resolved = json.load(open(os.path.join(BUILD, 'res2/module.json')))
app = json.load(open('/workspace/harmony-qyi/AppScope/app.json5'))['app']
table = {}
for line in open(os.path.join(BUILD, 'res2/ResourceTable.txt')):
    parts = line.split()
    if len(parts) == 3:
        table[(parts[0], parts[1])] = int(parts[2], 16)
mod = resolved['module']
app2 = dict(app)
app2['iconId'] = table.get(('media', 'icon'), 0)
app2['labelId'] = table.get(('string', 'app_name'), 0)
app2['debug'] = True
pkg = {'app': app2, 'module': mod}
hap = os.path.join(OUT, 'entry-default-unsigned.hap')
with zipfile.ZipFile(hap, 'w', zipfile.ZIP_DEFLATED) as z:
    z.writestr('module.json', json.dumps(pkg, indent=2))
    z.write(os.path.join(BUILD, 'pack.info'), 'pack.info')
    z.write(os.path.join(BUILD, 'ets/modules.abc'), 'ets/modules.abc')
    z.write(os.path.join(BUILD, 'res2/resources.index'), 'resources.index')
    rdir = os.path.join(BUILD, 'res2/resources')
    for root, dirs, files in os.walk(rdir):
        for f in files:
            p = os.path.join(root, f)
            rel = os.path.relpath(p, rdir).replace(os.sep, '/')
            z.write(p, 'resources/' + rel)
print('hap rebuilt', os.path.getsize(hap))
with zipfile.ZipFile(hap) as z:
    for i in z.infolist(): print('  ', i.file_size, i.filename)