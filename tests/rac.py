"""Проверка административных операций только на ИБ, созданной tests/stack.sh."""
import runpy

gui = runpy.run_path("/opt/rac-gui.py")
endpoint = "127.0.0.1:1545"
args, run, rows = (gui[k] for k in ("arguments", "run", "records"))
cluster = next(rows(run(args("cluster list", endpoint, "", {}, {}, False))))["cluster"]
bases = rows(run(args("infobase summary list", endpoint, cluster, {}, {}, False)))
demo = next(row["infobase"] for row in bases if row["name"] == "demo")
settings = {"infobase": demo, "scheduled-jobs-deny": "on"}
try:
    args("infobase update", endpoint, cluster, settings, {}, False)
except ValueError:
    pass
else:
    raise AssertionError("Монитор разрешил изменение базы")
for flag in ("on", "off"):
    settings["scheduled-jobs-deny"] = flag
    run(args("infobase update", endpoint, cluster, settings, {}, True))
    info = run(args("infobase info", endpoint, cluster, {"infobase": demo}, {}, False))
    assert next(rows(info))["scheduled-jobs-deny"] == flag, "Состояние задания не изменилось"
print("RAC GUI: запрет и разрешение регламентных заданий проверены")
