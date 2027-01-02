"""Run with: python3 scripts/test_auto_update.py

Tests what deploy/corsair/auto_update.sh decides, with real Git and a made-up Docker.
test_deploy_corsair.sh runs it against the real one."""

import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
SERVICES = ("caddy", "corsair_server", "windows_app")
DOCKER = r'''
import json, os, pathlib, subprocess, sys
path = pathlib.Path(os.environ["FAKE"]); s = json.loads(path.read_text()); a = sys.argv[1:]; line = " ".join(a)
cards = pathlib.Path("branding/cards.json")
def end(code=0):
    path.write_text(json.dumps(s)); sys.exit(code)
if "psql" in a:
    answers = s["activity"]
    print(answers.pop(0) if len(answers) > 1 else answers[0]); end(s["sql_fails"])
elif "netstat" in a:
    for i in range(s["connected"]): print(f"tcp 0 0 172.18.0.2:443 198.51.100.7:{5000 + i} ESTABLISHED")
    print("tcp 0 0 172.18.0.2:5001 172.18.0.3:8080 ESTABLISHED")
elif a[:4] == ["compose", "ps", "--all", "--quiet"]: print(a[4])
elif a[:3] == ["compose", "ps", "--quiet"]: print(a[3])
elif "/windows_app_newest" in a:
    print(s["made"][s["running"]["caddy"]])
elif a[0] == "inspect": print(f"corsair-{a[3]}" if "Config" in a[2] else s["running"][a[3]])
elif a[:2] == ["image", "inspect"]: print(s["tags"][a[4]])
elif a[0] == "tag":
    s["tags"][a[2]] = s["tags"].get(a[1], a[1])
elif a[:2] == ["compose", "build"]:
    s["log"].append("build")
    s["builds"] += 1
    if s["build_fails"]:
        s["tags"]["corsair-corsair_server"] = f"new{s['builds']}"; end(1)
    s["made"][f"new{s['builds']}"] = subprocess.run(["git", "log", "-1", "--date=format-local:%Y%m%d%H%M%S", "--format=%cd"],
        env={**os.environ, "TZ": "UTC"}, capture_output=True, text=True).stdout.strip()
    for name in s["running"]: s["tags"][f"corsair-{name}"] = f"new{s['builds']}"
elif "backup" in a:
    s["log"].append("backup"); end(s["backup_fails"])
elif a[:2] == ["compose", "up"]:
    s["log"].append("up --force-recreate" if "--force-recreate" in a else "up")
    if s["cut_off"]:
        s["cut_off"] -= 1; path.write_text(json.dumps(s)); os.kill(os.getppid(), 9); sys.exit()
    for name in s["running"]: s["running"][name] = s["tags"][f"corsair-{name}"]
    bad = s["running"]["caddy"] in s["bad_images"] or (cards.exists() and cards.read_text() == "bad")
    end(1 if bad else 0)
end()
'''
CRONTAB = r'''
import os, pathlib, sys
path = pathlib.Path(os.environ["FAKE"] + ".cron")
if sys.argv[1] == "-l": sys.stdout.write(path.read_text() if path.exists() else ""); sys.exit(0 if path.exists() else 1)
path.write_text(sys.stdin.read())
'''


class AutoUpdate(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.tmp = pathlib.Path(folder.name)
        tools = self.tmp / "tools"
        tools.mkdir()
        for name, text in (("docker", DOCKER), ("crontab", CRONTAB)):
            (tools / name).write_text(f"#!{sys.executable} -IS\n{text}")
            (tools / name).chmod(0o755)
        self.env = {
            **{k: v for k, v in os.environ.items() if not k.startswith("GIT_")},
            "PATH": f"{tools}:{os.environ['PATH']}", "FAKE": str(self.tmp / "fake.json"), "GIT_CONFIG_GLOBAL": os.devnull,
        }
        self.commits = 0
        self.source = self.tmp / "source"
        self.server = self.source / "deploy/corsair"
        self.server.mkdir(parents=True)
        shutil.copy(ROOT / "deploy/corsair/auto_update.sh", self.server)
        shutil.copy(ROOT / ".gitignore", self.source)
        self.git(self.source, "init", "-q", "-b", "develop")
        self.merge("packages/corsair_core/lib/a.dart")
        self.clone = self.tmp / "clone"
        self.git(self.tmp, "clone", "-q", str(self.source), str(self.clone))
        self.server = self.clone / "deploy/corsair"
        (self.server / "branding").mkdir()
        self.cards = self.server / "branding/cards.json"
        self.cards.write_text("old")
        self.set(
            running=dict.fromkeys(SERVICES, "old"), tags={f"corsair-{name}": "old" for name in SERVICES},
            activity=["0|7"], connected=0, builds=0, bad_images=[], log=[],
            made={"old": "20270101000001"}, cut_off=0, build_fails=False, backup_fails=False, sql_fails=False,
        )

    def git(self, where, *args):
        flags = ("-c", "user.name=a", "-c", "user.email=a@example.com", "-c", "commit.gpgsign=false", "-c", "core.hooksPath=")
        done = subprocess.run(["git", *flags, *args], cwd=where, env=self.env, check=True, capture_output=True, text=True)
        return done.stdout.strip()

    def merge(self, path):
        """A change of `path` gets into develop."""
        file = self.source / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(str(time.time_ns()))
        self.git(self.source, "add", "-A")
        self.commits += 1
        self.env["GIT_COMMITTER_DATE"] = f"2027-01-01T00:{self.commits // 60:02}:{self.commits % 60:02}Z"
        self.git(self.source, "commit", "-qm", "a")

    @property
    def fake(self):
        return json.loads(pathlib.Path(self.env["FAKE"]).read_text())

    def set(self, **values):
        path = pathlib.Path(self.env["FAKE"])
        path.write_text(json.dumps({**(json.loads(path.read_text()) if path.exists() else {}), **values}))

    def stage_cards(self, text, age=120):
        new = self.cards.with_name("cards.json.new")
        new.write_text(text)
        os.utime(new, (time.time() - age,) * 2)

    def run_it(self, what="run", later=True):
        """Later: after the 5 minutes in which it does not ask GitHub again."""
        if later:
            (self.server / ".auto_update/looked").unlink(missing_ok=True)
        done = subprocess.run(["sh", str(self.server / "auto_update.sh"), what], env=self.env, capture_output=True, text=True)
        return done.returncode, done.stdout + done.stderr

    def live(self):
        return set(self.fake["running"].values())

    def test_a_merged_change_goes_live_when_nobody_is_there(self):
        self.merge("packages/corsair_core/lib/a.dart")
        code, said = self.run_it()
        self.assertEqual(code, 0, said)
        self.assertIn("LIVE", said)
        self.assertEqual(self.fake["log"], ["build", "backup", "up --force-recreate"])
        self.assertEqual(self.live(), {"new1"})
        self.assertEqual(self.fake["tags"]["corsair-caddy:before"], "old")
        self.assertEqual(self.git(self.clone, "rev-parse", "HEAD"), self.git(self.source, "rev-parse", "HEAD"))
        self.assertEqual(self.run_it(), (0, ""))  # And then it is done.
        self.assertEqual(self.fake["log"], ["build", "backup", "up --force-recreate"])

    def test_nothing_restarts_for_a_change_of_another_app(self):
        self.merge("apps/tavern_server/lib/a.dart")
        self.assertEqual(self.run_it(), (0, ""))
        self.assertEqual(self.fake["log"], [])

    def test_waits_as_long_as_somebody_is_there(self):
        self.merge("apps/corsair/lib/a.dart")
        for activity, connected in (("1|99", 0), ("0|4", 0), ("0|29", 1)):
            self.set(activity=[activity], connected=connected)
            self.assertEqual(self.run_it()[0], 0)
            self.assertEqual(self.live(), {"old"}, (activity, connected))
        self.assertEqual(self.fake["log"], ["build"])  # Once.
        self.set(activity=["0|30"])
        self.run_it()
        self.assertEqual(self.live(), {"new1"})

    def test_waits_if_nobody_knows_who_is_there(self):
        self.merge("apps/corsair/lib/a.dart")
        for values in ({"sql_fails": True}, {"sql_fails": False, "activity": [""]}):
            self.set(**values)
            self.assertEqual(self.run_it()[0], 1)
            self.assertEqual(self.run_it("now")[0], 1)
        self.assertEqual(self.live(), {"old"})

    def test_waits_if_a_match_begins_during_the_backup(self):
        self.merge("apps/corsair/lib/a.dart")
        self.set(activity=["0|7", "1|0"])
        self.assertIn("The update waits", self.run_it()[1])
        self.assertEqual(self.live(), {"old"})

    def test_no_update_without_a_backup(self):
        self.merge("apps/corsair/lib/a.dart")
        self.set(backup_fails=True)
        self.assertEqual(self.run_it()[0], 1)
        self.assertEqual(self.live(), {"old"})

    def test_now_goes_live_while_it_is_open_but_not_during_a_match(self):
        self.merge("apps/corsair/lib/a.dart")
        self.set(activity=["1|0"], connected=3)
        self.assertEqual(self.run_it("now")[0], 1)
        self.assertEqual(self.live(), {"old"})
        self.set(activity=["0|0"])
        self.assertEqual(self.run_it("now")[0], 0)
        self.assertEqual(self.live(), {"new1"})

    def test_a_change_of_the_database_waits_for_somebody_also_after_later_changes(self):
        self.merge("apps/corsair_server/migrations/0099_a.sql")
        self.assertIn("WAITS FOR YOU", self.run_it()[1])
        self.merge("apps/corsair/lib/a.dart")
        self.assertIn("WAITS FOR YOU", self.run_it()[1])
        self.assertEqual(self.live(), {"old"})
        self.run_it("now")
        self.assertEqual(self.live(), {"new2"})
        self.merge("apps/corsair/lib/a.dart")
        self.run_it()
        self.assertEqual(self.live(), {"new3"})

    def test_goes_back_if_the_new_version_does_not_start(self):
        self.merge("apps/corsair/lib/a.dart")
        self.set(bad_images=["new1"])
        self.stage_cards("new")
        code, said = self.run_it()
        self.assertEqual(code, 1)
        self.assertIn("the version from before is back", said)
        self.assertEqual(self.live(), {"old"})
        self.assertEqual(self.cards.read_text(), "old")
        self.assertEqual(self.run_it(), (0, ""))  # It is not tried again.
        self.merge("apps/corsair/lib/a.dart")
        self.run_it()
        self.assertEqual(self.live(), {"new2"})

    def test_refused_cards_do_not_bring_back_an_older_version(self):
        self.merge("apps/corsair/lib/a.dart")
        self.run_it()
        self.stage_cards("bad")
        self.assertEqual(self.run_it()[0], 1)
        self.assertEqual((self.live(), self.cards.read_text()), ({"new1"}, "old"))
        self.stage_cards("good", age=0)
        self.run_it()
        self.assertEqual(self.cards.read_text(), "old")  # It may still be on its way.
        self.stage_cards("good")
        self.run_it()
        self.assertEqual(self.cards.read_text(), "good")

    def test_a_build_that_failed_is_not_repeated_until_the_next_change(self):
        self.merge("apps/corsair/lib/a.dart")
        self.set(build_fails=True)
        self.assertEqual(self.run_it()[0], 1)
        self.assertEqual(self.run_it()[0], 0)
        self.assertEqual(self.fake["log"], ["build"])
        self.set(build_fails=False)
        self.merge("apps/corsair/lib/a.dart")
        self.run_it()
        self.assertEqual(self.live(), {"new2"})

    def test_new_cards_go_live_after_a_build_that_failed_but_nothing_of_it(self):
        self.merge("apps/corsair/lib/a.dart")
        self.set(build_fails=True)
        self.run_it()
        self.stage_cards("new")
        runs = self.git(self.clone, "log", "-1", "--abbrev=12", "--format=%h", "HEAD^")
        self.assertRegex(self.run_it()[1], f"LIVE: {runs}.*with new cards")
        self.assertEqual((self.live(), self.cards.read_text()), ({"old"}, "new"))
        self.set(build_fails=False)
        self.run_it("now")
        self.assertEqual(self.live(), {"new2"})

    def test_new_cards_wait_after_a_build_that_failed_if_compose_changed(self):
        self.merge("deploy/corsair/compose.yaml")
        self.set(build_fails=True)
        self.run_it()
        self.stage_cards("new")
        self.assertIn("WAITS FOR YOU", self.run_it()[1])
        self.assertEqual(self.cards.read_text(), "old")

    def test_a_build_that_was_cut_off_is_repeated(self):
        self.merge("apps/corsair/lib/a.dart")
        self.set(build_fails=True)
        self.run_it()
        (self.server / ".auto_update/failed").unlink()  # As if it had been cut off.
        self.set(build_fails=False)
        self.run_it()
        self.assertEqual(self.live(), {"new2"})

    def test_a_restart_that_was_cut_off_goes_on(self):
        self.merge("apps/corsair/lib/a.dart")
        self.stage_cards("new")
        self.set(cut_off=1)
        self.run_it()
        self.assertEqual(self.live(), {"old"})
        self.set(activity=["1|0"])  # It is down, so whoever plays there waits for it.
        self.assertIn("LIVE", self.run_it()[1])
        self.assertEqual((self.live(), self.cards.read_text()), ({"new1"}, "new"))

    def test_begins_again_if_a_power_failure_damaged_what_was_going_on(self):
        self.merge("apps/corsair/lib/a.dart")
        self.set(cut_off=1)
        self.run_it()
        (self.server / ".auto_update/going").write_text("")
        self.assertIn("LIVE", self.run_it()[1])
        self.assertEqual(self.live(), {"new1"})

    def test_new_cards_wait_after_going_back_by_hand_from_a_changed_database(self):
        self.merge("apps/corsair_server/migrations/0099_a.sql")
        self.run_it()
        self.set(tags={f"corsair-{name}": "old" for name in SERVICES})
        self.stage_cards("new")
        self.run_it()
        self.assertEqual((self.fake["log"], self.cards.read_text()), (["build"], "old"))

    def test_going_back_goes_on_if_it_was_cut_off(self):
        self.merge("apps/corsair/lib/a.dart")
        self.stage_cards("new")
        self.set(bad_images=["new1", "old"])
        self.assertIn("neither does the version before", self.run_it()[1])
        self.assertEqual(self.run_it(), (1, ""))  # Not said again every minute.
        # What does run, for example in a match, stays.
        self.assertEqual(self.fake["log"][-3:], ["up --force-recreate", "up --force-recreate", "up"])
        self.set(bad_images=["new1"])
        self.stage_cards("newer")
        self.assertIn("the version from before is back", self.run_it()[1])
        self.assertEqual((self.live(), self.cards.read_text()), ({"old"}, "old"))
        self.assertEqual(self.cards.with_name("cards.json.refused").read_text(), "new")

    def test_waits_for_somebody_if_nobody_knows_what_runs(self):
        self.set(made={"old": "20200101000000"})
        self.merge("apps/corsair/lib/a.dart")
        self.assertIn("WAITS FOR YOU", self.run_it()[1])
        self.assertEqual(self.live(), {"old"})

    def test_a_merge_that_git_refuses_is_tried_again(self):
        self.merge("deploy/corsair/new.txt")
        (self.server / "new.txt").write_text("in the way")
        self.assertIn("Git could not change this clone", self.run_it()[1])
        self.assertEqual(self.fake["log"], [])
        (self.server / "new.txt").unlink()
        self.run_it()
        self.assertEqual(self.live(), {"new1"})

    def test_leaves_a_clone_alone_that_somebody_changed(self):
        self.merge("apps/corsair/lib/a.dart")
        (self.clone / "packages/corsair_core/lib/a.dart").write_text("mine")
        self.assertEqual(self.run_it()[0], 1)
        self.assertEqual(self.fake["log"], [])
        self.git(self.clone, "commit", "-qam", "mine")
        self.assertIn("commits of its own", self.run_it()[1])

    def test_on_and_off_keep_other_entries_of_cron(self):
        cron = pathlib.Path(self.env["FAKE"] + ".cron")
        cron.write_text("0 4 * * * other\n")
        self.assertIn("Off.", self.run_it("status")[1])
        self.assertEqual(self.run_it("on")[0], 0)
        self.assertEqual(self.run_it("on")[0], 0)
        self.assertEqual(len(cron.read_text().splitlines()), 2)
        self.assertIn("On: ", self.run_it("status")[1])
        self.assertEqual(self.run_it("off")[0], 0)
        self.assertEqual(cron.read_text(), "0 4 * * * other\n")
        self.assertEqual(self.fake["log"], [])


if __name__ == "__main__":
    unittest.main()
