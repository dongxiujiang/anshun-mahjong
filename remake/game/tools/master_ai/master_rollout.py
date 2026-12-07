"""Persistent multi-worker Godot batched rollout pool."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from tempfile import TemporaryDirectory
import json
import os
import subprocess
import threading

GAME_DIR = Path(__file__).resolve().parents[2]


class GodotBatchPool:
    def __init__(self, godot_exe: Path, work_dir: Path, workers: int = 16, low_priority: bool = False) -> None:
        self.godot_exe = str(godot_exe)
        self.work_dir = Path(work_dir)
        self.work_dir.mkdir(parents=True, exist_ok=True)
        self.temp = TemporaryDirectory(dir=self.work_dir, prefix="workers_")
        self.workers = max(1, workers)
        self.low_priority = bool(low_priority)
        self.pool = ThreadPoolExecutor(max_workers=self.workers)
        self.local = threading.local()
        self.procs = []
        self.lock = threading.Lock()

    def _run_chunk(self, job: dict) -> list[dict]:
        proc = getattr(self.local, "proc", None)
        if proc is None or proc.poll() is not None:
            folder = Path(self.temp.name) / str(threading.get_ident())
            folder.mkdir(parents=True, exist_ok=True)
            box = folder / "job.json"
            cmd = [
                self.godot_exe,
                "--headless",
                "--max-threads",
                "1",
                "--path",
                str(GAME_DIR),
                "--log-file",
                str(folder / "engine.log"),
                "--script",
                "res://tools/master_ai/master_worker.gd",
                "--",
                str(box),
                str(os.getpid()),
            ]
            prio_flag = 0x40 if self.low_priority else subprocess.BELOW_NORMAL_PRIORITY_CLASS
            flags = (subprocess.CREATE_NO_WINDOW | prio_flag) if os.name == "nt" else 0
            proc = subprocess.Popen(
                cmd,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                encoding="utf-8",
                errors="replace",
                creationflags=flags,
            )
            self.local.proc = proc
            self.local.box = box
            with self.lock:
                self.procs.append(proc)

        box = self.local.box
        tmp = box.with_suffix(".tmp")
        tmp.write_text(json.dumps(job), encoding="utf-8")
        tmp.replace(box)

        for line in proc.stdout:
            if line.startswith("BATCH "):
                return json.loads(line[6:])["games"]
            if line.strip() == "ERROR: Failed to read the root certificate store.":
                # Offline rollouts do not use TLS.
                continue
            if "ERROR:" in line or "SCRIPT ERROR" in line:
                log_tail = ""
                raise RuntimeError(f"Worker error: {line.strip()} {log_tail}")
        rc = proc.wait()
        raise RuntimeError(f"Godot batch worker exited unexpectedly (rc={rc})")

    def run_deals(
        self,
        deals: list[dict],
        models: dict[str, str],
        collect_samples: bool = False,
        record_roles: list[str] | None = None,
        explore: bool = False,
        explore_roles: list[str] | None = None,
        temperature: float = 1.0,
        chunk_size: int = 12,
        feature_version: int = 1,
        pro_search_roles: list[str] | None = None,
        pro_search_cfg: dict | None = None,
    ) -> list[dict]:
        if not deals:
            return []
        chunks = [deals[i : i + chunk_size] for i in range(0, len(deals), chunk_size)]
        jobs = [
            {
                "deals": ch,
                "models": {k: str(v) for k, v in models.items()},
                "collect_samples": collect_samples,
                "record_roles": record_roles or [],
                "explore": explore,
                "explore_roles": explore_roles or ["master", "pro"],
                "temperature": float(temperature),
                "feature_version": int(feature_version),
                "pro_search_roles": pro_search_roles or [],
                "pro_search_cfg": pro_search_cfg or {},
            }
            for ch in chunks
        ]
        results = []
        for batch_games in self.pool.map(self._run_chunk, jobs):
            results.extend(batch_games)
        return results

    def close(self) -> None:
        self.pool.shutdown(wait=True)
        for p in self.procs:
            try:
                if p.poll() is None:
                    p.terminate()
                    p.wait(timeout=5)
                if p.stdout:
                    p.stdout.close()
            except Exception:
                pass
        self.procs.clear()
        self.temp.cleanup()
