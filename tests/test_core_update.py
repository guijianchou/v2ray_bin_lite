"""Execute the complete updater offline, including its lock and cleanup traps.

Fake router commands operate only on a temporary directory. Download callbacks
can change enable intent to reproduce a real user action while the network waits.
"""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = ROOT / 'shadowsocks/scripts'

DBUS = r'''#!/usr/bin/env python3
import json, os, pathlib, sys
p=pathlib.Path(os.environ['TEST_DB']); d=json.loads(p.read_text()); action, key=sys.argv[1:3]
if action=='get': print(d.get(key,''))
elif action=='set':
    key,value=key.split('=',1)
    if os.environ['SCENARIO']=='cache_failure' and value=='26.6.1': sys.exit(1)
    d[key]=value
elif action=='remove': d.pop(key,None)
else: sys.exit(99)
if action in ('set','remove'): p.write_text(json.dumps(d))
'''
CURL = r'''#!/usr/bin/env python3
import hashlib,json,os,pathlib,sys
scenario=os.environ['SCENARIO']; args=sys.argv[1:]; url=args[-1]
if scenario=='download_failure': sys.exit(22)
if url.endswith('/latest.txt'): print('v26.6.1')
elif url.endswith('/md5sum.txt'): print(hashlib.md5(pathlib.Path(os.environ['DOWNLOAD_BIN']).read_bytes()).hexdigest()+'  xray')
else:
    pathlib.Path(args[args.index('-o')+1]).write_bytes(pathlib.Path(os.environ['DOWNLOAD_BIN']).read_bytes())
    if scenario in ('disable_during_download','enable_during_download'):
        p=pathlib.Path(os.environ['TEST_DB']); d=json.loads(p.read_text()); d['ss_basic_enable']='0' if scenario.startswith('disable') else '1'; p.write_text(json.dumps(d))
        if scenario.startswith('disable'): pathlib.Path(os.environ['RULE_STATE']).write_text('direct\n')
'''
MAIN = r'''#!/bin/bash
printf 'MAIN %s\n' "$1" >> "$TRACE"
# A different open description cannot acquire the parent's lock.
if flock -n "$LOCK_FILE" true; then echo UNLOCKED >> "$TRACE"; exit 97; fi
case "$1" in
    stop)
        [ "$SCENARIO" != stop_failure ] || exit 1
        echo direct > "$RULE_STATE" ;;
    start)
        [ "$(dbus get ss_basic_enable)" = 1 ] || exit 0
        [ "$SS_LIFECYCLE_PRESERVE_ENABLE" = 1 ] || exit 98
        if "$INSTALLED_BIN" -version | grep -q 26.6.1; then
            if [ "$SCENARIO" = restart_failure ]; then echo direct > "$RULE_STATE"; exit 1; fi
            if [ "$SCENARIO" = disable_during_start ]; then dbus set ss_basic_enable=0; echo direct > "$RULE_STATE"; exit 1; fi
        fi
        echo proxy > "$RULE_STATE"
        echo STARTED >> "$TRACE" ;;
    *) exit 99 ;;
esac
'''

class CoreUpdateLifecycleTests(unittest.TestCase):
    def run_update(self, scenario, *, enabled=True):
        with tempfile.TemporaryDirectory() as directory:
            folder=Path(directory); router=folder/'koolshare'; tools=folder/'tools'
            for path in (router/'bin',router/'scripts',router/'ss',tools,folder/'tmp'): path.mkdir(parents=True)
            binary=router/'bin/xray'; binary.write_text('#!/bin/sh\necho "Xray 0.0.1"\n'); binary.chmod(0o755)
            download=folder/'new-core'; download.write_text('#!/bin/sh\necho "Xray '+('' if scenario=='bad_version' else '26.6.1')+'"\n')
            database=folder/'db.json'; database.write_text(json.dumps({'ss_basic_enable':'1' if enabled else '0','ss_binary_update':'2','ss_basic_xray_version':'0.0.1'}))
            rules=folder/'rules'; rules.write_text('proxy\n' if enabled else 'direct\n')
            trace=folder/'trace'; trace.write_text('')
            (router/'scripts/base.sh').write_text('')
            (router/'scripts/ss_socket.sh').write_text('ss_tcp_listening(){ return 1; }\n')
            (router/'scripts/ss_lifecycle.sh').write_text((SCRIPTS/'ss_lifecycle.sh').read_text())
            (router/'ss/ssconfig.sh').write_text(MAIN)
            executables={'dbus':DBUS,'curl':CURL,'sh':'#!/bin/sh\nexec /bin/bash "$@"\n','versioncmp':'#!/bin/sh\necho 1\n', 'pidof':'#!/bin/sh\nexit 1\n',
                'mv':'''#!/bin/bash
printf 'REPLACE\\n' >> "$TRACE"
if [ "$SCENARIO" = replace_failure ] && [ ! -f "$TEST_DIR/mv-failed" ]; then touch "$TEST_DIR/mv-failed"; exit 1; fi
exec /bin/mv "$@"
'''}
            for name,source in executables.items():
                target=tools/name;target.write_text(source);target.chmod(0o755)
            source=(SCRIPTS/'ss_v2ray_xray.sh').read_text().replace('/koolshare/',str(router)+'/').replace('/tmp/ss_core_',str(folder/'tmp/ss_core_'))
            updater=router/'scripts/updater.sh';updater.write_text(source)
            (updater.parent/'ss_compat.sh').write_text((SCRIPTS/'ss_compat.sh').read_text())
            env={**os.environ,'PATH':str(tools)+':'+os.environ['PATH'],'TEST_DB':str(database),'SCENARIO':scenario,
                 'DOWNLOAD_BIN':str(download),'RULE_STATE':str(rules),'TRACE':str(trace),'TEST_DIR':str(folder),
                 'INSTALLED_BIN':str(binary),'LOCK_FILE':str(folder/'lock')}
            result=subprocess.run(['bash','-O','expand_aliases',str(updater)],env=env,text=True,capture_output=True,timeout=20)
            self.assertEqual(result.stderr,'',result.stdout+result.stderr)
            self.assertEqual(result.stdout.count('XU6J03M6'),1)
            self.assertEqual(list((folder/'tmp').iterdir()),[])
            self.assertEqual(list((router/'bin').glob('.*.new.*')),[])
            state=json.loads(database.read_text());self.assertNotIn('ss_binary_update',state)
            return result.returncode,trace.read_text().splitlines(),rules.read_text().strip(),binary.read_text(),state

    def test_success_restarts_under_same_lock_after_atomic_replace(self):
        code,trace,rules,binary,state=self.run_update('success')
        self.assertEqual(code,0);self.assertEqual(trace,['MAIN stop','REPLACE','MAIN start','STARTED'])
        self.assertEqual(rules,'proxy');self.assertIn('26.6.1',binary);self.assertEqual(state['ss_basic_xray_version'],'26.6.1')

    def test_failed_start_rolls_back_old_binary_and_restarts_previous_service(self):
        code,trace,rules,binary,state=self.run_update('restart_failure')
        self.assertEqual(code,1);self.assertEqual(trace,['MAIN stop','REPLACE','MAIN start','MAIN stop','REPLACE','MAIN start','STARTED'])
        self.assertEqual(rules,'proxy');self.assertIn('0.0.1',binary);self.assertEqual(state['ss_basic_enable'],'1');self.assertEqual(state['ss_basic_xray_version'],'0.0.1')

    def test_replace_failure_restores_running_old_program(self):
        code,trace,rules,binary,state=self.run_update('replace_failure')
        self.assertEqual(code,1);self.assertEqual(rules,'proxy');self.assertIn('0.0.1',binary)
        self.assertEqual(state['ss_basic_enable'],'1');self.assertIn('STARTED',trace)

    def test_version_cache_failure_rolls_back_binary_and_cache(self):
        code,trace,rules,binary,state=self.run_update('cache_failure')
        self.assertEqual(code,1);self.assertEqual(rules,'proxy');self.assertIn('0.0.1',binary);self.assertEqual(state['ss_basic_xray_version'],'0.0.1')

    def test_disabled_plugin_is_not_started(self):
        code,trace,rules,binary,state=self.run_update('success',enabled=False)
        self.assertEqual(code,0);self.assertEqual(trace,['REPLACE']);self.assertEqual(rules,'direct');self.assertEqual(state['ss_basic_enable'],'0')

    def test_disable_during_download_prevents_restart(self):
        code,trace,rules,binary,state=self.run_update('disable_during_download')
        self.assertEqual(code,0);self.assertEqual(trace,['REPLACE']);self.assertEqual(rules,'direct');self.assertEqual(state['ss_basic_enable'],'0')

    def test_enable_during_download_is_observed_after_lock(self):
        code,trace,rules,binary,state=self.run_update('enable_during_download',enabled=False)
        self.assertEqual(code,0);self.assertEqual(rules,'proxy');self.assertEqual(state['ss_basic_enable'],'1');self.assertIn('MAIN start',trace)

    def test_disable_during_failed_start_prevents_rollback_restart(self):
        code,trace,rules,binary,state=self.run_update('disable_during_start')
        self.assertEqual(code,1);self.assertEqual(trace.count('MAIN start'),1);self.assertEqual(rules,'direct');self.assertIn('0.0.1',binary);self.assertEqual(state['ss_basic_enable'],'0')

    def test_download_or_version_failure_preserves_running_program(self):
        for scenario in ('download_failure','bad_version'):
            with self.subTest(scenario=scenario):
                code,trace,rules,binary,state=self.run_update(scenario)
                self.assertEqual(code,1);self.assertEqual(trace,[]);self.assertEqual(rules,'proxy');self.assertIn('0.0.1',binary)

    def test_stop_failure_does_not_replace_binary_or_enable(self):
        code,trace,rules,binary,state=self.run_update('stop_failure')
        self.assertEqual(code,1);self.assertEqual(trace,['MAIN stop']);self.assertEqual(rules,'proxy');self.assertIn('0.0.1',binary);self.assertEqual(state['ss_basic_enable'],'1')

if __name__=='__main__': unittest.main()
