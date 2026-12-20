#!/usr/bin/env python3
"""Exercise the homepage-only deployment without Docker or production files."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "deploy-site.sh"
MOCK = r'''#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
name, args = Path(sys.argv[0]).name, sys.argv[1:]
with open(os.environ['MOCK_LOG'], 'a') as f:
    f.write(json.dumps([name, *args]) + '\n')
if name == 'curl':
    if args[-1].endswith('/'):
        print('wrong site' if os.environ.get('WRONG_SITE') else '<title>个人工具助手 · Hanxu Song</title>')
    sys.exit(0)
if name == 'docker' and args in (
    ['info'],
    ['image', 'inspect', 'wiseinvest-nginx:local'],
    ['network', 'create', 'app_gateway'],
):
    sys.exit(0)
if name == 'docker' and args == ['network', 'inspect', 'app_gateway']:
    sys.exit(1 if os.environ.get('MISSING_GATEWAY') else 0)
if name == 'docker':
    assert args.pop(0) == 'compose'
if args == ['version']:
    sys.exit(1 if name == 'docker' and os.environ.get('LEGACY') else 0)
assert args[0] == '-f' and args[2] == '--project-directory', args
args = args[4:]
if args == ['run', '--rm', '--no-deps', 'nginx', 'nginx', '-t']:
    sys.exit(1 if os.environ.get('BAD_CONFIG') else 0)
assert args in (['rm', '-s', '-f', 'nginx'], ['up', '-d', '--no-deps', 'nginx'],
    ['up', '-d', '--no-deps', '--force-recreate', 'nginx'], ['logs', '--tail=60', 'nginx']), args
'''


class SiteDeployTests(unittest.TestCase):
    def run_site(self, **flags):
        with tempfile.TemporaryDirectory(prefix='homepage deploy ') as tmp:
            root = Path(tmp)
            (root / 'commands').mkdir()
            (root / 'backend').mkdir()
            (root / 'personal-assistant-demo').mkdir()
            (root / 'ssl').mkdir()
            (root / 'ssl/hanxusong.asia_bundle.pem').touch()
            (root / 'ssl/hanxusong.asia.key').touch()
            (root / 'personal-assistant-demo/index.html').write_text('demo')
            (root / 'backend/.env.production').write_text('KEEP_ME=unchanged\n')
            (root / 'docker-compose.yml').write_text('services: {}\n')
            script = root / 'deploy-site.sh'
            script.write_text(SCRIPT.read_text().replace('/home/ubuntu/ssl', str(root / 'ssl')))
            for command in ('docker', 'docker-compose', 'curl'):
                target = root / 'commands' / command
                target.write_text(MOCK)
                target.chmod(0o755)
            log = root / 'calls.jsonl'
            env = dict(os.environ, PATH=str(root / 'commands') + os.pathsep + os.environ['PATH'], MOCK_LOG=str(log), **flags)
            result = subprocess.run(['bash', str(script)], cwd=root, env=env, capture_output=True, text=True, timeout=10)
            calls = [json.loads(line) for line in log.read_text().splitlines()] if log.exists() else []
            self.assertEqual((root / 'backend/.env.production').read_text(), 'KEEP_ME=unchanged\n')
            return result, calls

    def test_modern_and_legacy_update_only_proxy_and_validate_assets(self):
        for flags in ({}, {'LEGACY': '1'}):
            with self.subTest(flags=flags):
                result, calls = self.run_site(**flags)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn('首页已切换', result.stdout)
                self.assertFalse(any('backend' in call or 'build' in call or 'down' in call or '-v' in call for call in calls))
                check = next(i for i, call in enumerate(calls) if call[-2:] == ['nginx', '-t'])
                update = next(i for i, call in enumerate(calls) if 'up' in call or 'rm' in call)
                self.assertLess(check, update)
                paths = [call[-1] for call in calls if call[0] == 'curl']
                self.assertEqual(paths, ['https://hanxusong.asia/' + path for path in ('', 'styles.css', 'app.js', 'favicon.svg', 'health')])
                self.assertEqual(any('rm' in call for call in calls), bool(flags))

    def test_invalid_nginx_config_preserves_running_proxy(self):
        result, calls = self.run_site(BAD_CONFIG='1')
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(any('up' in call or 'rm' in call for call in calls))

    def test_wrong_homepage_is_not_reported_as_success(self):
        result, _ = self.run_site(WRONG_SITE='1')
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn('首页已切换', result.stdout)

    def test_missing_app_gateway_network_is_created(self):
        result, calls = self.run_site(MISSING_GATEWAY='1')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(['docker', 'network', 'create', 'app_gateway'], calls)


if __name__ == '__main__':
    unittest.main()
