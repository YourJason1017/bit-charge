"""Verify the native HarmonyOS Stage project and the resulting unsigned entry HAP."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import zipfile

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / 'entry/src/main'
PACKAGE = 'BitCharge-HarmonyOS-4.6-unsigned.hap'


def require(condition, what):
    if not condition:
        raise ValueError(what)


def read(path):
    return json.loads(path.read_text(encoding='utf-8'))


def project():
    profile = read(ROOT / 'build-profile.json5')
    product = profile['app']['products'][0]
    require(product['runtimeOS'] == 'HarmonyOS', 'unexpected OS')
    require(product['compatibleSdkVersion'] == '5.0.0(12)', 'unexpected compatibility')
    require(not profile['app'].get('signingConfigs'), 'do not check in local signing data')
    app = read(ROOT / 'AppScope/app.json5')['app']
    require(app['bundleName'] == 'cn.campus.bitpower' and app['versionName'] == '4.6.0', 'identity')
    mod = read(SRC / 'module.json5')['module']
    require(mod['type'] == 'entry' and mod['mainElement'] == 'EntryAbility', 'entry point')
    require((SRC / mod['abilities'][0]['srcEntry']).is_file(), 'ability missing')
    require({p['name'] for p in mod['requestPermissions']} == {'ohos.permission.INTERNET'}, 'permissions')
    extension = mod['extensionAbilities'][0]
    require(extension['type'] == 'workScheduler' and not extension['exported'], 'scheduler exposure')
    require((SRC / extension['srcEntry']).is_file(), 'missing worker')
    sites = read(SRC / 'resources/rawfile/stations.json')
    require(len(sites) == 9 and len({s['hash'] for s in sites}) == len(sites), 'station catalog')
    for page in read(SRC / 'resources/base/profile/main_pages.json')['src']:
        require((SRC / 'ets' / (page + '.ets')).is_file(), 'missing page')
    require((ROOT / 'AppScope/resources/base/media/app_icon.png').read_bytes().startswith(b'\x89PNG'), 'icon')
    print('HarmonyOS Stage project OK', app['bundleName'], app['versionName'])
    return app


def inspect(path, expected):
    with zipfile.ZipFile(path) as z:
        require(z.testzip() is None, 'HAP checksum')
        require(len(z.namelist()) == len(set(z.namelist())), 'duplicate HAP files')
        doc = json.loads(z.read('module.json'))
        app = doc['app']
        mod = doc['module']
        for key in ('bundleName', 'versionCode', 'versionName'):
            require(app[key] == expected[key], key)
        require(mod['name'] == 'entry' and mod['type'] == 'entry', 'entry module')
        require('EntryAbility' in [v['name'] for v in mod['abilities']], 'entry ability')
        require({p['name'] for p in mod.get('requestPermissions', [])} == {'ohos.permission.INTERNET'}, 'permissions')
        require(not app.get('debug', False) and app.get('buildMode') == 'release', 'debug build')
        require(app['compileSdkType'] == 'HarmonyOS' and app['minAPIVersion'] == 50000012, 'SDK')
        require(mod['mainElement'] == 'EntryAbility' and mod['deliveryWithInstall'], 'entry lifecycle')
        require(any(e['name'] == 'RefreshAbility' and e['type'] == 'workScheduler'
                    and not e.get('exported') for e in mod['extensionAbilities']), 'scheduler')
        require(json.loads(z.read('resources/rawfile/stations.json')) ==
                read(SRC / 'resources/rawfile/stations.json'), 'embedded catalog')
        require({'phone', 'tablet'}.issubset(mod['deviceTypes']), 'device types')
        abc = z.read('ets/modules.abc')
        require(abc.startswith(b'PANDA\x00\x00\x00') and len(abc) > 1024, 'compiled Ark bytecode')
        require(len(z.read('resources.index')) > 100, 'resource index')
        require(any(n.endswith('app_icon.png') for n in z.namelist()), 'launcher icon')
        require(not any(n.endswith(('.p12', '.p7b', '.cer', '.pem', '.jks', '.keystore', '.apk', '.ipa', '.ets')) for n in z.namelist()), 'unexpected embedded data')
        print('HAP OK', mod['name'], mod['deviceTypes'], len(abc), 'bytes of Ark bytecode')
        print('API', app.get('minAPIVersion'), app.get('targetAPIVersion'), app.get('compileSdkVersion'))


def package(expected):
    matches = list((ROOT / 'entry/build/default/outputs/default').glob('*-unsigned.hap'))
    require(len(matches) == 1, 'expected one unsigned release HAP')
    inspect(matches[0], expected)
    out = ROOT / 'build/output'
    out.mkdir(parents=True, exist_ok=True)
    target = out / PACKAGE
    shutil.copyfile(matches[0], target)
    checksum = hashlib.sha256(target.read_bytes()).hexdigest() + '  ' + PACKAGE + '\n'
    (out / 'SHA256.txt').write_bytes(checksum.encode('ascii'))
    print(checksum.strip())


if __name__ == '__main__':
    args = argparse.ArgumentParser()
    selector = args.add_mutually_exclusive_group(required=True)
    selector.add_argument('--project', action='store_true')
    selector.add_argument('--package', action='store_true')
    selector.add_argument('--hap', type=Path)
    opts = args.parse_args()
    expected = project()
    if opts.package:
        package(expected)
    elif opts.hap:
        inspect(opts.hap, expected)
