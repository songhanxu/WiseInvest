#!/usr/bin/env python3
"""Exercise legacy deploy.sh and deploy-update.sh flows with fake commands; never contact Docker or a server."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "deploy-update.sh"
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
    time.sleep(0.01)
    sys.exit(0)
if name in ("apt", "ufw", "systemctl", "mkdir"):
    sys.exit(0)
if name == "tee":
    sys.stdin.read()
    sys.exit(0)
if name == "grep":
    if args[-1] == "/etc/docker/daemon.json":
        sys.exit(0)
    os.execv("/usr/bin/grep", ["grep", *args])
if name == "curl":
    if args[-1] == "https://api.ipify.org":
        print("127.0.0.1")
        sys.exit(0)
    assert "-fsS" in args, "HTTP failures must be rejected"
    log = Path(os.environ["MOCK_LOG"]).read_text()
    calls = sum(json.loads(line)[0] == "curl" for line in log.splitlines())
    url = args[-1]
    proxy_failed = os.environ.get("MOCK_PROXY_FAILURE") and url in ("http://127.0.0.1/health", "https://hanxusong.asia/health")
    if os.environ.get("MOCK_UNHEALTHY") or proxy_failed or (os.environ.get("MOCK_RETRY") and calls == 1):
        sys.exit(22)
    if url.endswith("hanxusong.asia/"):
        print("<title>个人工具助手 · Hanxu Song</title>")
    sys.exit(0)
if name == "docker" and args == ["info"]:
    sys.exit(1 if os.environ.get("MOCK_NEED_SUDO") and not os.environ.get("MOCK_SUDO") else 0)
if name == "docker" and args == ["--version"]:
    print("Docker version test")
    sys.exit(0)
if name == "docker" and args[:2] == ["network", "inspect"]:
    sys.exit(1 if os.environ.get("MOCK_MISSING_GATEWAY") else 0)
if name == "docker" and args[:2] == ["network", "create"]:
    sys.exit(0)
if name == "docker" and args[:1] == ["inspect"]:
    if args[-3:] == ["wiseinvest-db", "wiseinvest-redis", "wiseinvest-nginx"]:
        print("false\nfalse\nfalse" if os.environ.get("MOCK_INITIAL_DEPLOY") else "true\ntrue\ntrue")
        sys.exit(0)
    print("false" if args[-1] == os.environ.get("MOCK_STOPPED") else "true")
    sys.exit(0)
if name == "docker":
    assert args.pop(0) == "compose", args
if args == ["version"]:
    sys.exit(1 if name == "docker" and os.environ.get("MOCK_V1") else 0)
assert args[0] == "-f" and args[2] == "--project-directory", args
assert Path(args[1]).is_file() and Path(args[3]).is_dir(), args
args = args[4:]
if args[:2] == ["ps", "-q"]:
    print("container-" + args[-1])
elif args in (["build", "backend"], ["build", "nginx"], ["build", "backend", "nginx"]):
    sys.exit(2 if os.environ.get("MOCK_BUILD_FAILURE") else 0)
elif args in (
    ["up", "-d", "--no-deps", "--force-recreate", "backend"],
    ["up", "-d", "--no-deps", "--force-recreate", "nginx"],
    ["up", "-d", "--no-deps", "nginx"],
    ["up", "-d", "--no-recreate"],
    ["up", "-d"],
):
    target = args[-1] if args[-1] in ("backend", "nginx") else "backend"
    marker = Path(os.environ["MOCK_LOG"] + f".removed.{target}")
    if os.environ.get("MOCK_LEGACY_BUG") and not marker.exists():
        print("KeyError: 'ContainerConfig'", file=sys.stderr)
        sys.exit(1)
elif args in (["rm", "-s", "-f", "backend"], ["rm", "-s", "-f", "nginx"]):
    Path(os.environ["MOCK_LOG"] + f".removed.{args[-1]}").touch()
elif args in (["run", "--rm", "--no-deps", "nginx", "nginx", "-t"], ["exec", "-T", "nginx", "nginx", "-t"]):
    if os.environ.get("MOCK_NGINX_FAILURE"):
        sys.exit(1)
elif args in (["logs", "--tail=80", "backend", "nginx"], ["ps", "backend", "nginx"]):
    pass
else:
    raise AssertionError(args)
'''


class DeployUpdateTests(unittest.TestCase):
    def run_deploy(self, *, missing_env=False, entrypoint="deploy-update.sh", **flags):
        with tempfile.TemporaryDirectory(prefix="wiseinvest deploy test ") as tmp:
            root = Path(tmp)
            project, commands, ssl_dir = root / "project with spaces", root / "commands", root / "ssl"
            project.mkdir()
            commands.mkdir()
            ssl_dir.mkdir()
            (ssl_dir / "hanxusong.asia_bundle.pem").write_text("cert")
            (ssl_dir / "hanxusong.asia.key").write_text("key")
            (project / "backend").mkdir()
            (project / "docker-compose.yml").write_text("services: {}\n")
            production = project / "backend/.env.production"
            secret = "FMP_API_KEY=must-not-print-this-value\n"
            if not missing_env:
                production.write_text(secret)
            for source in (SCRIPT, SCRIPT.parent / "deploy.sh"):
                shutil.copyfile(source, project / source.name)
            for name in ("docker", "docker-compose", "sudo", "curl", "sleep", "apt", "ufw", "systemctl", "mkdir", "tee", "grep"):
                path = commands / name
                path.write_text(MOCK)
                path.chmod(0o755)
            log = root / "commands.jsonl"
            env = dict(
                os.environ,
                PATH=str(commands) + os.pathsep + os.environ["PATH"],
                MOCK_LOG=str(log),
                DEPLOY_HEALTH_TIMEOUT="1",
                WISEINVEST_SSL_DIR=str(ssl_dir),
                **flags,
            )
            result = subprocess.run(
                ["bash", str(project / entrypoint)],
                cwd=root,
                env=env,
                text=True,
                capture_output=True,
                timeout=15,
            )
            calls = [json.loads(line) for line in log.read_text().splitlines()] if log.exists() else []
            if not missing_env:
                self.assertEqual(production.read_text(), secret)
            self.assertNotIn("must-not-print-this-value", result.stdout + result.stderr)
            return result, calls

    def test_success_v2_v1_and_sudo_with_app_gateway(self):
        for flags in ({}, {"MOCK_V1": "1"}, {"MOCK_NEED_SUDO": "1"}, {"MOCK_MISSING_GATEWAY": "1"}):
            with self.subTest(flags=flags):
                result, calls = self.run_deploy(**flags)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn("部署成功", result.stdout)
                if flags.get("MOCK_MISSING_GATEWAY"):
                    self.assertTrue(any(c[-3:] == ["network", "create", "app_gateway"] for c in calls))
                build = next(i for i, c in enumerate(calls) if c[-2:] == ["build", "backend"])
                up_backend = next(i for i, c in enumerate(calls) if c[-2:] == ["--force-recreate", "backend"])
                nginx_check = next(i for i, c in enumerate(calls) if c[-2:] == ["nginx", "-t"])
                health = [i for i, c in enumerate(calls) if c[0] == "curl"]
                self.assertLess(build, up_backend)
                self.assertLess(up_backend, health[0])
                self.assertLess(health[0], nginx_check)
                self.assertLess(nginx_check, health[-1])

    def test_missing_configuration_stops_before_docker(self):
        result, calls = self.run_deploy(missing_env=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(calls, [])

    def test_stopped_dependency_stops_before_build(self):
        result, calls = self.run_deploy(MOCK_STOPPED="container-postgres")
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(any("build" in c for c in calls))

    def test_build_failure_preserves_running_backend(self):
        for flags in ({}, {"MOCK_V1": "1", "MOCK_LEGACY_BUG": "1"}):
            with self.subTest(flags=flags):
                result, calls = self.run_deploy(MOCK_BUILD_FAILURE="1", **flags)
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(any("up" in c or "rm" in c for c in calls))
                self.assertTrue(any("logs" in c for c in calls))

    def test_legacy_containerconfig_failure_avoided_after_build(self):
        result, calls = self.run_deploy(MOCK_V1="1", MOCK_LEGACY_BUG="1")
        self.assertEqual(result.returncode, 0, result.stderr)
        build = next(i for i, c in enumerate(calls) if c[-2:] == ["build", "backend"])
        remove = next(i for i, c in enumerate(calls) if c[-4:] == ["rm", "-s", "-f", "backend"])
        up = next(i for i, c in enumerate(calls) if c[-2:] == ["--force-recreate", "backend"])
        self.assertLess(build, remove)
        self.assertLess(remove, up)
        self.assertFalse(any("-v" in c or "down" in c for c in calls))

    def test_modern_compose_keeps_normal_recreation(self):
        result, calls = self.run_deploy()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(any("rm" in c for c in calls))

    def test_unhealthy_backend_does_not_recreate_nginx(self):
        result, calls = self.run_deploy(MOCK_UNHEALTHY="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("部署成功", result.stdout)
        self.assertFalse(any(c[-2:] == ["nginx", "-t"] for c in calls))
        self.assertTrue(any("logs" in c for c in calls))

    def test_transient_health_failure_is_retried(self):
        result, calls = self.run_deploy(MOCK_RETRY="1")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(sum(c[0] == "curl" for c in calls), 5)

    def test_nginx_and_proxy_failures_are_not_success(self):
        for flag in ("MOCK_NGINX_FAILURE", "MOCK_PROXY_FAILURE"):
            with self.subTest(flag=flag):
                result, calls = self.run_deploy(**{flag: "1"})
                self.assertNotEqual(result.returncode, 0)
                self.assertNotIn("部署成功", result.stdout)
                self.assertTrue(any("logs" in c for c in calls))

    def test_deploy_entrypoint_reuses_update_without_system_changes(self):
        for flags in ({}, {"MOCK_V1": "1", "MOCK_LEGACY_BUG": "1"}):
            with self.subTest(flags=flags):
                result, calls = self.run_deploy(entrypoint="deploy.sh", **flags)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn("切换到后端更新流程", result.stdout)
                self.assertFalse(any(c[0] in ("apt", "ufw", "systemctl", "tee", "mkdir") for c in calls))

    def test_initial_deploy_handles_both_compose_versions(self):
        for flags in ({}, {"MOCK_V1": "1", "MOCK_LEGACY_BUG": "1"}):
            with self.subTest(flags=flags):
                result, calls = self.run_deploy(entrypoint="deploy.sh", MOCK_INITIAL_DEPLOY="1", **flags)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn("部署成功", result.stdout)
                self.assertTrue(any(c[0] == "apt" for c in calls))
                self.assertFalse(any("-v" in c or "down" in c for c in calls))
                if flags:
                    build = next(i for i, c in enumerate(calls) if c[-3:] == ["build", "backend", "nginx"])
                    remove = next(i for i, c in enumerate(calls) if c[-4:] == ["rm", "-s", "-f", "backend"])
                    up = next(i for i, c in enumerate(calls) if c[-3:] == ["up", "-d", "--no-recreate"])
                    self.assertLess(build, remove)
                    self.assertLess(remove, up)

    def test_initial_deploy_rejects_http_failure(self):
        result, calls = self.run_deploy(entrypoint="deploy.sh", MOCK_INITIAL_DEPLOY="1", MOCK_UNHEALTHY="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("部署成功", result.stdout)
        self.assertTrue(any("logs" in c for c in calls))


if __name__ == "__main__":
    unittest.main()
