#!/usr/bin/env python3
"""Exercise unified ops/deploy.sh and ops/backup.sh workflow aligned with Wayfinder & StudyPal."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


REPO_ROOT = Path(__file__).resolve().parents[1]
MOCK = r'''#!/usr/bin/env python3
import json, os, shutil, sys, time
from pathlib import Path
name, args = Path(sys.argv[0]).name, sys.argv[1:]
with open(os.environ["MOCK_LOG"], "a") as f:
    f.write(json.dumps([name, *args]) + "\n")
if name == "sudo":
    os.environ["MOCK_SUDO"] = "1"
    os.execv(shutil.which(args[0]), args)
if name == "sleep":
    time.sleep(0.05)
    sys.exit(0)
if name == "apt-get":
    if "install" in args and "docker-compose-plugin" in args:
        Path(os.environ["MOCK_LOG"] + ".compose_installed").touch()
    sys.exit(0)
if name == "curl":
    assert "-fsS" in args, "HTTP failures must be rejected"
    url = args[-1]
    if url in ("http://127.0.0.1:8787/health", "http://127.0.0.1:8788/health"):
        sys.exit(0 if os.environ.get("MOCK_SIBLINGS_UP") else 7)
    if os.environ.get("MOCK_UNHEALTHY"):
        sys.exit(22)
    if url.endswith("hanxusong.asia/"):
        print("<title>个人工具助手 · Hanxu Song</title>")
    sys.exit(0)
if name == "docker" and args == ["info"]:
    sys.exit(1 if os.environ.get("MOCK_NEED_SUDO") and not os.environ.get("MOCK_SUDO") else 0)
if name == "docker" and args[:2] == ["network", "inspect"]:
    sys.exit(1 if os.environ.get("MOCK_MISSING_GATEWAY") else 0)
if name == "docker" and args[:2] == ["network", "create"]:
    sys.exit(0)
if name == "docker" and args == ["image", "inspect", "wiseinvest-nginx:local"]:
    sys.exit(0)
if name == "docker" and args[:1] == ["inspect"]:
    target = args[-1]
    if target == "wiseinvest-nginx":
        if os.environ.get("MOCK_WAYFINDER_OVERRIDE"):
            print("/etc/nginx/lushu-site.inc")
        sys.exit(0)
    if target == "wiseinvest-db":
        print("false" if os.environ.get("MOCK_FRESH_DB") else "true")
        sys.exit(0)
    print("true")
    sys.exit(0)
if name == "docker" and args[:2] == ["exec", "wiseinvest-db"]:
    print("-- PostgreSQL dump\nSELECT 1;")
    sys.exit(0)
if name == "docker":
    assert args.pop(0) == "compose", args
if args == ["version"]:
    if os.environ.get("MOCK_AUTO_INSTALL_COMPOSE") and not Path(os.environ["MOCK_LOG"] + ".compose_installed").exists():
        sys.exit(1)
    sys.exit(0)
assert args[0] == "-f" and args[2] == "--project-directory", args
args = args[4:]
assert args in (
    ["config", "--quiet"],
    ["build", "backend"],
    ["build", "nginx"],
    ["up", "-d", "postgres", "redis"],
    ["up", "-d", "--no-deps", "--force-recreate", "backend"],
    ["run", "--rm", "--no-deps", "nginx", "nginx", "-t"],
    ["up", "-d", "--no-deps", "--force-recreate", "nginx"],
    ["logs", "--tail=80", "backend", "nginx"],
    ["logs", "--tail=60", "nginx"],
    ["ps"],
), args
'''


class OpsDeployTests(unittest.TestCase):
    def run_ops_deploy(self, *, env_content="JWT_SECRET=change-me-in-production\nALLOW_MOCK_AUTH=false\nOPENAI_API_KEY=secret-do-not-leak\n", extra_args=(), **flags):
        with tempfile.TemporaryDirectory(prefix="wiseinvest ops deploy ") as tmp:
            root = Path(tmp)
            project, commands, ssl_dir = root / "WiseInvest", root / "commands", root / "ssl"
            (project / "ops").mkdir(parents=True)
            (project / "backend").mkdir()
            (project / "personal-assistant-demo").mkdir()
            commands.mkdir()
            ssl_dir.mkdir()
            (ssl_dir / "hanxusong.asia_bundle.pem").write_text("cert")
            (ssl_dir / "hanxusong.asia.key").write_text("key")
            (project / "personal-assistant-demo/index.html").write_text("demo")
            (project / "docker-compose.yml").write_text("services: {}\n")
            if env_content is not None:
                (project / "backend/.env.production").write_text(env_content)
            shutil.copyfile(REPO_ROOT / "ops/deploy.sh", project / "ops/deploy.sh")
            shutil.copyfile(REPO_ROOT / "ops/backup.sh", project / "ops/backup.sh")
            shutil.copyfile(REPO_ROOT / "deploy-site.sh", project / "deploy-site.sh")
            for cmd in ("docker", "sudo", "curl", "sleep", "apt-get"):
                target = commands / cmd
                target.write_text(MOCK)
                target.chmod(0o755)
            log = root / "calls.jsonl"
            env = dict(
                os.environ,
                PATH=str(commands) + os.pathsep + os.environ["PATH"],
                MOCK_LOG=str(log),
                DEPLOY_HEALTH_TIMEOUT="1",
                WISEINVEST_SSL_DIR=str(ssl_dir),
                **flags,
            )
            result = subprocess.run(
                ["bash", str(project / "ops/deploy.sh"), *extra_args],
                cwd=project,
                env=env,
                text=True,
                capture_output=True,
                timeout=15,
            )
            calls = [json.loads(line) for line in log.read_text().splitlines()] if log.exists() else []
            self.assertNotIn("secret-do-not-leak", result.stdout + result.stderr)
            updated_env = (project / "backend/.env.production").read_text() if (project / "backend/.env.production").exists() else ""
            backups = list((project / "backups/postgres").glob("*.sql.gz"))
            return result, calls, updated_env, backups

    def test_full_deploy_creates_gateway_backs_up_db_rotates_placeholder_jwt_and_checks_siblings(self):
        result, calls, updated_env, backups = self.run_ops_deploy(
            MOCK_MISSING_GATEWAY="1",
            MOCK_SIBLINGS_UP="1",
            MOCK_WAYFINDER_OVERRIDE="1",
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("慧投部署成功", result.stdout)
        self.assertIn("Wayfinder 反代连通", result.stdout)
        self.assertIn("StudyPal 反代连通", result.stdout)
        self.assertIn("ops/gateway.sh apply", result.stdout)
        self.assertNotIn("JWT_SECRET=change-me-in-production", updated_env)
        self.assertEqual(len(backups), 1)
        self.assertIn(["docker", "network", "create", "app_gateway"], calls)

    def test_auto_installs_compose_v2_plugin_when_missing(self):
        result, calls, _, backups = self.run_ops_deploy(
            MOCK_AUTO_INSTALL_COMPOSE="1",
            MOCK_FRESH_DB="1",
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(backups), 0)
        self.assertTrue(any(c[0] == "apt-get" and "docker-compose-plugin" in c for c in calls))

    def test_rejects_mock_auth_in_production(self):
        result, calls, _, _ = self.run_ops_deploy(
            env_content="JWT_SECRET=0123456789abcdef0123456789abcdef\nALLOW_MOCK_AUTH=true\n"
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("ALLOW_MOCK_AUTH", result.stderr)
        self.assertEqual(calls, [])

    def test_site_only_flag_delegates_to_nginx_only_update(self):
        result, calls, _, _ = self.run_ops_deploy(
            extra_args=("--site-only",),
            MOCK_MISSING_GATEWAY="1",
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("首页已切换", result.stdout)
        self.assertIn(["docker", "network", "create", "app_gateway"], calls)
        self.assertFalse(any("backend" in c or "build" in c for c in calls))


if __name__ == "__main__":
    unittest.main()
