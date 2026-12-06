#!/usr/bin/env python3
"""
安顺捉鸡麻将（东秀麻将）Android 真机全流程真人模拟测试与逐步截图脚本。

功能：
1. 模拟全新玩家首次安装（卸载旧包 -> 安装 APK / 清理应用数据 -> 首次冷启动）。
2. 按真人游玩顺序遍历全部核心功能：
   - 首次建档（角色选择 / 昵称输入 / 进入大厅）
   - 大厅各入口（个人资料 / 牌友战绩与成就图鉴 / 检查更新 / 加入房间）
   - 设置三页签（对局主题牌背 / 声音语音包 / 显示与关怀：经典·清晰·色弱牌面、柔光·精致画质、关怀缩放）
   - 新手教学（关卡地图 / 第1关牌型示例与出牌 / 第3关碰杠响应 / 第7关安顺捉鸡）
   - 单机完整对局（发牌 / 选牌听牌提示 / 手动出牌 / AI 教打 / 排序 / AI 代打打完一局 / 翻鸡 / 结算 / 看牌桌 / 大师复盘 / 离开）
   - 联机房间大厅座位页
3. 每执行一次操作自动通过 ADB 截取 1 张 PNG，统一按顺序编号保存到同一个目录，并生成：
   - steps.json（每步时间、动作、坐标、截图文件名）
   - logcat.txt（全程 Godot / Android 错误日志抓取）
   - index.html（离线画廊总览页，双击即可按时间轴点击放大核查全部截图）

用法示例：
  python remake/tools/e2e_player_walkthrough.py ^
      --apk build\\oppo-before-after-1bb4eb1\\apk\\dongxiu-mahjong-2.4.16-b26-arm64-v8a.apk ^
      --out build\\e2e-walkthrough-run1

  # 手机已装好 APK，仅清数据模拟首次启动：
  python remake/tools/e2e_player_walkthrough.py --clean-data --out build\\e2e-walkthrough-run1

  # 只跑部分阶段（可用阶段：install,profile,lobby,settings,tutorial,solo,online）：
  python remake/tools/e2e_player_walkthrough.py --keep-data --stages lobby,settings,solo
"""

from __future__ import annotations

import argparse
import datetime as dt
import html
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path
from typing import Dict, List, Optional, Tuple

DEFAULT_PACKAGE = "com.anshun.mahjong.remake.qa"
KNOWN_ADB_PATHS = [
    r"C:\Users\xiu\Desktop\vlc\.tools\android-sdk\platform-tools\adb.exe",
]

# ---------------------------------------------------------------------------
# 归一化坐标表 (rx, ry) —— 以 2400×1080 横屏为基准，自动按当前真机分辨率缩放。
# 可通过 --coords custom_coords.json 覆盖任意按键点位。
# ---------------------------------------------------------------------------
DEFAULT_COORDS: Dict[str, Tuple[float, float]] = {
    # 首次建档 / 个人资料页
    "profile_avatar_next": (0.64, 0.44),
    "profile_avatar_prev": (0.36, 0.44),
    "profile_nickname_input": (0.50, 0.67),
    "profile_confirm": (0.50, 0.80),
    "profile_close": (0.82, 0.17),
    # 大厅主按钮
    "lobby_solo_start": (0.31, 0.56),
    "lobby_online_create": (0.52, 0.56),
    "lobby_online_join": (0.70, 0.56),
    "lobby_tutorial": (0.50, 0.74),
    "lobby_career": (0.24, 0.84),
    "lobby_profile": (0.14, 0.14),
    "lobby_settings": (0.86, 0.14),
    "lobby_update": (0.76, 0.14),
    # 通用弹窗关闭 / 取消 / 返回
    "modal_close_top_right": (0.82, 0.18),
    "modal_cancel": (0.42, 0.76),
    "modal_confirm": (0.58, 0.76),
    "career_back": (0.80, 0.24),
    # 设置弹窗（3个页签 + 关键控件）
    "settings_tab_match": (0.23, 0.24),
    "settings_tab_sound": (0.29, 0.24),
    "settings_tab_display": (0.36, 0.24),
    "settings_check_update": (0.72, 0.16),
    "settings_profile_btn": (0.80, 0.16),
    "settings_theme_dropdown": (0.36, 0.38),
    "settings_back_dropdown": (0.36, 0.46),
    "settings_reset_default": (0.76, 0.80),
    "settings_cancel": (0.71, 0.90),
    "settings_save": (0.79, 0.90),
    # 设置 -> 声音页签
    "settings_voice_pack": (0.38, 0.42),
    "settings_bgm_slider_mid": (0.55, 0.52),
    "settings_sfx_slider_mid": (0.55, 0.62),
    # 设置 -> 显示与关怀页签
    "settings_skin_dropdown": (0.38, 0.38),
    "settings_quality_dropdown": (0.38, 0.47),
    "settings_scale_dropdown": (0.38, 0.56),
    "settings_care_toggle": (0.38, 0.66),
    # 通用下拉选项（展开后第 1/2/3 项）
    "dropdown_item_1": (0.38, 0.44),
    "dropdown_item_2": (0.38, 0.51),
    "dropdown_item_3": (0.38, 0.58),
    # 牌桌顶部栏（单机 / 教学 / 联机）
    "table_leave": (0.045, 0.10),
    "table_settings": (0.105, 0.10),
    "table_autoplay": (0.175, 0.10),
    "table_teaching": (0.245, 0.10),
    "table_sort": (0.935, 0.85),
    # 手牌交互（底部手牌区）
    "hand_tile_rightmost": (0.77, 0.89),
    "hand_tile_mid": (0.50, 0.89),
    "hand_tile_left": (0.28, 0.89),
    # 响应按钮区（胡/杠/碰/过）
    "resp_win": (0.53, 0.76),
    "resp_kong": (0.61, 0.76),
    "resp_pong": (0.68, 0.76),
    "resp_pass": (0.77, 0.76),
    # 新手教学地图与顶部栏
    "tutorial_stage_1": (0.26, 0.36),
    "tutorial_stage_3": (0.56, 0.36),
    "tutorial_stage_7": (0.56, 0.60),
    "tutorial_map_back": (0.86, 0.14),
    "tutorial_bar_examples": (0.68, 0.17),
    "tutorial_bar_replay": (0.74, 0.17),
    "tutorial_bar_stages": (0.79, 0.17),
    "tutorial_examples_close": (0.77, 0.24),
    # 结算页与大师复盘
    "settlement_peek_table": (0.34, 0.84),
    "settlement_peek_return": (0.50, 0.88),
    "settlement_master_review": (0.50, 0.84),
    "settlement_next_round": (0.66, 0.84),
    "review_close": (0.79, 0.18),
    # 离开确认弹窗
    "leave_confirm_ok": (0.57, 0.62),
    "leave_confirm_cancel": (0.43, 0.62),
}


def find_adb(explicit: Optional[str]) -> str:
    if explicit:
        p = Path(explicit)
        if p.is_file():
            return str(p)
        raise FileNotFoundError(f"指定的 adb 不存在: {explicit}")
    which = shutil.which("adb")
    if which:
        return which
    for cand in KNOWN_ADB_PATHS:
        if Path(cand).is_file():
            return cand
    raise FileNotFoundError("未找到 adb，请通过 --adb 指定 adb.exe 路径或加入 PATH。")


class AdbDriver:
    def __init__(self, adb_bin: str, serial: Optional[str], package: str, out_dir: Path, dry_run: bool = False):
        self.adb_bin = adb_bin
        self.serial = serial
        self.package = package
        self.out_dir = out_dir
        self.dry_run = dry_run
        self.width = 2400
        self.height = 1080
        self.step_no = 0
        self.steps: List[Dict[str, object]] = []
        self.coords: Dict[str, Tuple[float, float]] = dict(DEFAULT_COORDS)
        self._logcat_proc: Optional[subprocess.Popen] = None
        self._logcat_file = None

    def _base_cmd(self) -> List[str]:
        cmd = [self.adb_bin]
        if self.serial:
            cmd += ["-s", self.serial]
        return cmd

    def run(self, args: List[str], check: bool = True, capture: bool = True, timeout: int = 120) -> subprocess.CompletedProcess:
        cmd = self._base_cmd() + args
        if self.dry_run:
            print("[DRY-RUN]", " ".join(cmd))
            return subprocess.CompletedProcess(cmd, 0, b"", b"")
        return subprocess.run(cmd, check=check, capture_output=capture, timeout=timeout)

    def detect_device_and_size(self) -> None:
        if self.dry_run:
            return
        res = self.run(["devices"])
        lines = [ln.strip() for ln in res.stdout.decode("utf-8", errors="ignore").splitlines()[1:] if ln.strip()]
        online = [ln.split()[0] for ln in lines if "\tdevice" in ln]
        if not online:
            raise RuntimeError("未检测到已连接且已授权的 Android 设备，请检查 USB 调试连接。")
        if not self.serial:
            self.serial = online[0]
        size_res = self.run(["shell", "wm", "size"])
        m = re.search(r"(\d+)x(\d+)", size_res.stdout.decode("utf-8", errors="ignore"))
        if m:
            a, b = int(m.group(1)), int(m.group(2))
            # 游戏固定横屏：宽取较大值，高取较小值
            self.width, self.height = max(a, b), min(a, b)
        print(f"[INFO] 设备: {self.serial} | 横屏分辨率: {self.width}x{self.height}")

    def start_logcat(self) -> None:
        if self.dry_run:
            return
        self.run(["logcat", "-c"], check=False)
        log_path = self.out_dir / "logcat.txt"
        self._logcat_file = open(log_path, "wb")
        cmd = self._base_cmd() + ["logcat", "-v", "time", "godot:I", "AndroidRuntime:E", "*:S"]
        self._logcat_proc = subprocess.Popen(cmd, stdout=self._logcat_file, stderr=subprocess.STDOUT)

    def stop_logcat(self) -> None:
        if self._logcat_proc is not None:
            try:
                self._logcat_proc.terminate()
                self._logcat_proc.wait(timeout=5)
            except Exception:
                self._logcat_proc.kill()
            self._logcat_proc = None
        if self._logcat_file is not None:
            self._logcat_file.close()
            self._logcat_file = None

    def to_px(self, key_or_xy: str | Tuple[float, float]) -> Tuple[int, int]:
        rx, ry = self.coords[key_or_xy] if isinstance(key_or_xy, str) else key_or_xy
        return int(round(rx * self.width)), int(round(ry * self.height))

    def screenshot(self, stage: str, slug: str, note: str, action_desc: str = "") -> str:
        self.step_no += 1
        safe_slug = re.sub(r"[^a-zA-Z0-9_\-]+", "_", slug).strip("_")
        filename = f"{self.step_no:03d}_{stage}_{safe_slug}.png"
        target = self.out_dir / filename
        if not self.dry_run:
            saved = False
            last_err: Optional[Exception] = None
            for attempt in range(1, 4):
                try:
                    res = self.run(["exec-out", "screencap", "-p"], check=False, timeout=30)
                    if res.returncode == 0 and res.stdout.startswith(b"\x89PNG"):
                        target.write_bytes(res.stdout)
                        saved = True
                        break
                    # 偶发 exec-out 失败（如 OPPO 切屏/锁屏瞬断）时唤醒并用文件拉取兜底
                    self.run(["shell", "input", "keyevent", "KEYCODE_WAKEUP"], check=False, timeout=10)
                    time.sleep(0.5)
                    cap = self.run(["shell", "screencap", "-p", "/sdcard/_e2e_tmp.png"], check=False, timeout=30)
                    if cap.returncode == 0:
                        pull = self.run(["pull", "/sdcard/_e2e_tmp.png", str(target)], check=False, timeout=30)
                        if pull.returncode == 0 and target.is_file() and target.read_bytes().startswith(b"\x89PNG"):
                            saved = True
                            break
                except Exception as exc:
                    last_err = exc
                time.sleep(0.7 * attempt)
            if not saved:
                print(f"[WARN] 第 {self.step_no:03d} 步截图重试 3 次仍失败，已跳过本张继续执行 ({last_err or 'screencap failed'})")
        record = {
            "step": self.step_no,
            "time": dt.datetime.now().isoformat(timespec="seconds"),
            "stage": stage,
            "slug": safe_slug,
            "file": filename,
            "action": action_desc,
            "note": note,
        }
        self.steps.append(record)
        print(f"[{self.step_no:03d}] {stage} | {note} -> {filename}")
        return filename

    def tap(self, stage: str, slug: str, key_or_xy: str | Tuple[float, float], note: str, wait: float = 1.2) -> None:
        x, y = self.to_px(key_or_xy)
        self.run(["shell", "input", "tap", str(x), str(y)])
        if not self.dry_run and wait > 0:
            time.sleep(wait)
        self.screenshot(stage, slug, note, action_desc=f"tap({x}, {y})")

    def swipe(
        self,
        stage: str,
        slug: str,
        start: str | Tuple[float, float],
        end: str | Tuple[float, float],
        note: str,
        duration_ms: int = 320,
        wait: float = 1.2,
    ) -> None:
        x1, y1 = self.to_px(start)
        x2, y2 = self.to_px(end)
        self.run(["shell", "input", "swipe", str(x1), str(y1), str(x2), str(y2), str(duration_ms)])
        if not self.dry_run and wait > 0:
            time.sleep(wait)
        self.screenshot(stage, slug, note, action_desc=f"swipe({x1},{y1}->{x2},{y2})")

    def input_text(self, stage: str, slug: str, text: str, note: str, wait: float = 0.8) -> None:
        escaped = text.replace(" ", "%s")
        self.run(["shell", "input", "text", escaped])
        if not self.dry_run and wait > 0:
            time.sleep(wait)
        self.screenshot(stage, slug, note, action_desc=f"text({text})")

    def keyevent(self, stage: str, slug: str, keycode: str, note: str, wait: float = 0.8) -> None:
        self.run(["shell", "input", "keyevent", keycode])
        if not self.dry_run and wait > 0:
            time.sleep(wait)
        self.screenshot(stage, slug, note, action_desc=f"keyevent({keycode})")

    def wait_and_shot(self, stage: str, slug: str, seconds: float, note: str) -> None:
        if not self.dry_run and seconds > 0:
            time.sleep(seconds)
        self.screenshot(stage, slug, note, action_desc=f"wait({seconds}s)")


# ---------------------------------------------------------------------------
# 各游玩阶段定义
# ---------------------------------------------------------------------------

def stage_install(drv: AdbDriver, apk: Optional[str], clean_data: bool) -> None:
    st = "01_install"
    if apk:
        apk_path = Path(apk).resolve()
        if not apk_path.is_file():
            raise FileNotFoundError(f"APK 文件不存在: {apk_path}")
        drv.run(["uninstall", drv.package], check=False)
        drv.run(["install", "--no-streaming", str(apk_path)], timeout=180)
    elif clean_data:
        drv.run(["shell", "pm", "clear", drv.package], check=False)

    # 唤醒屏幕并冷启动游戏
    drv.run(["shell", "input", "keyevent", "KEYCODE_WAKEUP"], check=False)
    drv.run(["shell", "monkey", "-p", drv.package, "-c", "android.intent.category.LAUNCHER", "1"])
    drv.wait_and_shot(st, "cold_launch_loading", 2.0, "首次冷启动加载画面")
    drv.wait_and_shot(st, "cold_launch_ready", 5.5, "首屏加载完成（首次建档或大厅）")


def stage_profile(drv: AdbDriver, nickname: str) -> None:
    st = "02_profile"
    drv.tap(st, "avatar_next", "profile_avatar_next", "首次建档：向右切换角色头像", wait=1.0)
    drv.tap(st, "avatar_next_2", "profile_avatar_next", "首次建档：继续浏览角色头像", wait=1.0)
    drv.tap(st, "nickname_focus", "profile_nickname_input", "点击昵称输入框", wait=1.0)
    drv.input_text(st, "nickname_typed", nickname, f"输入新玩家昵称：{nickname}", wait=0.8)
    drv.keyevent(st, "keyboard_hide", "KEYCODE_BACK", "收起软键盘", wait=0.8)
    drv.tap(st, "confirm_enter_lobby", "profile_confirm", "确认建档进入游戏大厅", wait=2.2)


def stage_lobby(drv: AdbDriver) -> None:
    st = "03_lobby"
    drv.wait_and_shot(st, "home", 1.0, "大厅首页总览")
    # 1. 个人资料
    drv.tap(st, "open_profile", "lobby_profile", "打开个人资料面板", wait=1.5)
    drv.tap(st, "profile_browse", "profile_avatar_next", "个人资料页切换头像预览", wait=1.0)
    drv.tap(st, "close_profile", "profile_close", "关闭个人资料返回大厅", wait=1.2)
    # 2. 生涯战绩与成就图鉴
    drv.tap(st, "open_career", "lobby_career", "打开牌友战绩与成就图鉴", wait=1.5)
    drv.tap(st, "close_career", "career_back", "关闭成就图鉴返回大厅", wait=1.2)
    # 3. 检查更新
    drv.tap(st, "open_update", "lobby_update", "打开检查更新弹窗", wait=1.8)
    drv.tap(st, "close_update", "modal_close_top_right", "关闭检查更新弹窗", wait=1.0)
    # 4. 加入房间弹窗
    drv.tap(st, "open_join_room", "lobby_online_join", "打开加入房间弹窗", wait=1.3)
    drv.tap(st, "close_join_room", "modal_cancel", "取消加入房间返回大厅", wait=1.0)


def stage_settings(drv: AdbDriver) -> None:
    st = "04_settings"
    drv.tap(st, "open_settings", "lobby_settings", "打开设置面板（默认对局页签）", wait=1.4)
    # 对局页签：切换牌桌主题与月白青瓷牌背
    drv.tap(st, "theme_open", "settings_theme_dropdown", "展开牌桌主题下拉", wait=0.8)
    drv.tap(st, "theme_pick", "dropdown_item_2", "切换第二个牌桌主题", wait=0.9)
    drv.tap(st, "back_open", "settings_back_dropdown", "展开牌背样式下拉", wait=0.8)
    drv.tap(st, "back_pick", "dropdown_item_2", "切换牌背样式", wait=0.9)
    # 声音页签
    drv.tap(st, "tab_sound", "settings_tab_sound", "切换到声音页签", wait=1.0)
    drv.tap(st, "voice_open", "settings_voice_pack", "展开方言语音包选项", wait=0.8)
    drv.tap(st, "voice_pick", "dropdown_item_2", "切换方言语音包", wait=0.8)
    drv.tap(st, "bgm_adjust", "settings_bgm_slider_mid", "拖动调整背景音乐音量", wait=0.7)
    # 显示与关怀页签：体验清晰牌面、色弱牌面、精致画质、关怀模式
    drv.tap(st, "tab_display", "settings_tab_display", "切换到显示与关怀页签", wait=1.0)
    drv.tap(st, "skin_open", "settings_skin_dropdown", "展开牌面风格下拉", wait=0.8)
    drv.tap(st, "skin_clear", "dropdown_item_2", "切换清晰大字牌面", wait=0.9)
    drv.tap(st, "quality_open", "settings_quality_dropdown", "展开画质下拉", wait=0.8)
    drv.tap(st, "quality_detail", "dropdown_item_2", "切换精致画质", wait=0.9)
    drv.tap(st, "care_on", "settings_care_toggle", "开启关怀模式", wait=1.0)
    drv.tap(st, "care_off", "settings_care_toggle", "关闭关怀模式恢复默认", wait=0.9)
    # 重置默认并保存
    drv.tap(st, "tab_match_back", "settings_tab_match", "切回对局页签", wait=0.8)
    drv.tap(st, "reset_default", "settings_reset_default", "点击全部重置默认", wait=1.0)
    drv.tap(st, "save_and_close", "settings_save", "保存设置并返回大厅", wait=1.4)


def stage_tutorial(drv: AdbDriver) -> None:
    st = "05_tutorial"
    drv.tap(st, "open_map", "lobby_tutorial", "进入新手教学关卡地图", wait=1.6)
    # 第 1 关：摸牌出牌 + 牌型示例
    drv.tap(st, "enter_stage_1", "tutorial_stage_1", "进入教学第 1 关（摸牌与出牌）", wait=3.0)
    drv.tap(st, "open_examples", "tutorial_bar_examples", "打开牌型示例图解弹窗", wait=1.3)
    drv.tap(st, "close_examples", "tutorial_examples_close", "关闭牌型示例继续练习", wait=1.0)
    drv.tap(st, "stage1_select_tile", "hand_tile_rightmost", "点击选中手牌", wait=0.8)
    drv.tap(st, "stage1_back_map", "tutorial_bar_stages", "点击顶部关卡按钮返回地图", wait=1.5)
    # 第 3 关：明杠/暗杠响应按钮
    drv.tap(st, "enter_stage_3", "tutorial_stage_3", "进入教学第 3 关（明杠与响应按钮）", wait=3.2)
    drv.tap(st, "stage3_tap_kong", "resp_kong", "点击杠按钮体验响应操作", wait=1.8)
    drv.tap(st, "stage3_back_map", "tutorial_bar_stages", "返回教学关卡地图", wait=1.5)
    # 第 7 关：安顺捉鸡（冲锋鸡与金鸡）
    drv.tap(st, "enter_stage_7", "tutorial_stage_7", "进入教学第 7 关（安顺捉鸡）", wait=3.2)
    drv.tap(st, "stage7_leave", "table_leave", "退出教学回到大厅", wait=1.2)
    drv.tap(st, "stage7_leave_confirm", "leave_confirm_ok", "确认离开教学", wait=1.6)


def stage_solo_full_round(drv: AdbDriver, autoplay_wait_seconds: int) -> None:
    st = "06_solo"
    drv.tap(st, "start_solo", "lobby_solo_start", "开始单机牌局", wait=3.5)
    drv.wait_and_shot(st, "dealt_hand", 2.0, "发牌与掷骰完成，查看起手手牌")
    # 1. 手动选牌 + 上滑/双击出牌
    drv.tap(st, "select_tile", "hand_tile_rightmost", "单击选中最右侧手牌（查看听牌/理牌提示）", wait=1.2)
    drv.swipe(st, "swipe_discard", "hand_tile_rightmost", (0.77, 0.62), "上滑打出选中手牌", wait=2.2)
    # 2. 开启 AI 教打 + 点击排序
    drv.tap(st, "enable_teaching", "table_teaching", "开启 AI 教打实时推荐面板", wait=2.5)
    drv.tap(st, "tap_sort", "table_sort", "点击手牌排序按钮", wait=1.2)
    # 3. 开启 AI 代打跑完一整局，期间定时抓拍中盘/翻鸡/结算
    drv.tap(st, "enable_autoplay", "table_autoplay", "开启 AI 代打自动推进整局", wait=2.0)
    interval = 8
    elapsed = 0
    snap_idx = 0
    while elapsed < autoplay_wait_seconds:
        step_sleep = min(interval, autoplay_wait_seconds - elapsed)
        snap_idx += 1
        drv.wait_and_shot(st, f"round_progress_{snap_idx:02d}", step_sleep, f"对局推进抓拍（已等待 {elapsed + step_sleep}s）")
        elapsed += step_sleep
    # 4. 结算页 -> 看牌桌 -> 返回结算 -> 大师复盘 -> 关闭复盘 -> 离开
    drv.tap(st, "peek_table", "settlement_peek_table", "结算页点击看牌桌", wait=1.5)
    drv.tap(st, "peek_return", "settlement_peek_return", "从看牌桌返回结算页", wait=1.3)
    drv.tap(st, "open_master_review", "settlement_master_review", "打开大师复盘关键手分析", wait=2.2)
    drv.swipe(st, "review_scroll_down", (0.50, 0.72), (0.50, 0.30), "大师复盘向下滚动查看更多细节", wait=1.2)
    drv.tap(st, "close_master_review", "review_close", "关闭大师复盘返回结算页", wait=1.2)
    drv.tap(st, "leave_after_settlement", "table_leave", "结算后离开牌桌返回大厅", wait=1.8)


def stage_online(drv: AdbDriver) -> None:
    st = "07_online"
    drv.tap(st, "create_online_room", "lobby_online_create", "点击创建联机房间进入座位大厅", wait=3.0)
    drv.tap(st, "leave_online_room", "table_leave", "离开联机房间", wait=1.4)
    drv.tap(st, "leave_online_confirm", "leave_confirm_ok", "确认离开联机房间返回大厅", wait=1.6)


def generate_html_report(out_dir: Path, steps: List[Dict[str, object]], log_errors: List[str]) -> None:
    cards: List[str] = []
    for item in steps:
        fn = html.escape(str(item["file"]))
        note = html.escape(str(item["note"]))
        stage = html.escape(str(item["stage"]))
        action = html.escape(str(item["action"]))
        ts = html.escape(str(item["time"]))
        step = int(item["step"])
        cards.append(
            f'<div class="card" data-stage="{stage}">'
            f'<div class="meta"><b>#{step:03d}</b> · <span class="tag">{stage}</span> · {ts}</div>'
            f'<div class="note">{note}</div>'
            f'<div class="act">{action}</div>'
            f'<img src="{fn}" loading="lazy" onclick="openViewer(this.src, \'{note}\')" alt="{fn}" />'
            f"</div>"
        )
    err_html = (
        "<p class='ok'>未在 logcat 中检测到 Godot SCRIPT ERROR / AndroidRuntime 崩溃。</p>"
        if not log_errors
        else "<pre class='err'>" + html.escape("\n".join(log_errors[:80])) + "</pre>"
    )
    doc = f"""<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8" />
<title>安顺麻将真人全流程测试截图总览</title>
<style>
  body {{ font-family: -apple-system, BlinkMacSystemFont, "Microsoft YaHei", sans-serif; background:#0d1f1a; color:#edf5f0; margin:0; padding:20px; }}
  h1 {{ margin:0 0 8px; color:#f3d98e; font-size:22px; }}
  .summary {{ color:#9ec2b5; margin-bottom:16px; font-size:14px; }}
  .grid {{ display:grid; grid-template-columns:repeat(auto-fill, minmax(360px, 1fr)); gap:14px; }}
  .card {{ background:#132e26; border:1px solid #2b5446; border-radius:10px; padding:10px; }}
  .meta {{ font-size:12px; color:#9ec2b5; margin-bottom:4px; }}
  .tag {{ background:#1d4a3d; color:#f3d98e; padding:1px 6px; border-radius:4px; }}
  .note {{ font-size:14px; font-weight:600; margin-bottom:2px; }}
  .act {{ font-size:12px; color:#7ea698; font-family:monospace; margin-bottom:8px; }}
  img {{ width:100%; border-radius:6px; cursor:zoom-in; border:1px solid #264a3e; }}
  .ok {{ color:#89f0bd; font-size:13px; }}
  .err {{ background:#2d1414; color:#ffb4a8; padding:10px; border-radius:8px; overflow:auto; max-height:220px; font-size:12px; }}
  #viewer {{ position:fixed; inset:0; background:rgba(0,0,0,.92); display:none; align-items:center; justify-content:center; flex-direction:column; z-index:99; padding:20px; }}
  #viewer img {{ max-width:96vw; max-height:88vh; width:auto; cursor:zoom-out; }}
  #vcap {{ color:#f3d98e; margin-top:10px; font-size:15px; }}
</style>
</head>
<body>
  <h1>安顺捉鸡麻将 · 真人首次安装全流程测试总览</h1>
  <div class="summary">共采集 <b>{len(steps)}</b> 张操作截图 · 目录：{html.escape(str(out_dir))}</div>
  {err_html}
  <div class="grid">{''.join(cards)}</div>
  <div id="viewer" onclick="this.style.display='none'">
    <img id="vimg" src="" />
    <div id="vcap"></div>
  </div>
  <script>
    function openViewer(src, cap) {{
      document.getElementById('vimg').src = src;
      document.getElementById('vcap').textContent = cap;
      document.getElementById('viewer').style.display = 'flex';
    }}
  </script>
</body>
</html>"""
    (out_dir / "index.html").write_text(doc, encoding="utf-8")


def scan_logcat_errors(out_dir: Path) -> List[str]:
    log_path = out_dir / "logcat.txt"
    if not log_path.is_file():
        return []
    hits: List[str] = []
    for line in log_path.read_text(encoding="utf-8", errors="ignore").splitlines():
        if any(k in line for k in ("SCRIPT ERROR", "FATAL EXCEPTION", "AndroidRuntime", "USER ERROR")):
            hits.append(line)
    return hits


def _apk_sort_key(path: Path) -> Tuple[Tuple[int, ...], int, float]:
    m = re.search(r"(\d+)\.(\d+)\.(\d+)(?:-b(\d+))?", path.name)
    ver = (int(m.group(1)), int(m.group(2)), int(m.group(3))) if m else (0, 0, 0)
    build = int(m.group(4)) if (m and m.group(4)) else 0
    return (ver, build, path.stat().st_mtime)


def find_latest_apk(repo_root: Path) -> Optional[Path]:
    build_dir = repo_root / "build"
    if not build_dir.is_dir():
        return None
    apks = sorted(build_dir.rglob("*.apk"), key=_apk_sort_key, reverse=True)
    return apks[0] if apks else None


def prompt_interactive_menu(args: argparse.Namespace) -> bool:
    repo_root = Path.cwd()
    print("========================================================")
    print("  安顺捉鸡麻将 - Android 真机全流程真人模拟测试工具")
    print("========================================================")
    print()
    print("  [1] 全新卸载重装 APK + 跑完全部 7 个阶段（模拟首次安装）")
    print("  [2] 不重装 APK，清空应用数据模拟首次启动 + 跑完全部 7 个阶段")
    print("  [3] 保留现有数据，只跑指定阶段（默认 settings,tutorial,solo）")
    print("  [0] 退出")
    print()
    choice = input("请输入选项 (1/2/3/0) 并回车: ").strip()
    if choice == "0":
        return False
    if choice not in ("1", "2", "3"):
        print(f"[错误] 无效选项：{choice}")
        return False

    ts = dt.datetime.now().strftime("%Y%m%d-%H%M%S")
    default_out = (repo_root / "build" / f"e2e-walkthrough-{ts}").resolve()
    custom_out = input(f"\n截图输出目录（直接回车使用默认 {default_out}）: ").strip().strip('"')
    args.out = custom_out if custom_out else str(default_out)

    if choice == "1":
        latest = find_latest_apk(repo_root)
        if latest:
            print(f"\n已自动找到最新 APK：{latest}")
            inp = input("直接回车使用该 APK，或拖入其他 APK 路径后回车: ").strip().strip('"')
            args.apk = inp if inp else str(latest)
        else:
            args.apk = input("\n请拖入 APK 文件路径后回车: ").strip().strip('"')
        args.clean_data = False
        args.keep_data = False
        args.stages = "all"
    elif choice == "2":
        args.apk = None
        args.clean_data = True
        args.keep_data = False
        args.stages = "all"
    elif choice == "3":
        args.apk = None
        args.clean_data = False
        args.keep_data = True
        print("\n可选阶段：install,profile,lobby,settings,tutorial,solo,online")
        st_inp = input("输入要跑的阶段（逗号分隔，直接回车默认 settings,tutorial,solo）: ").strip()
        args.stages = st_inp if st_inp else "settings,tutorial,solo"
    return True


def main() -> int:
    parser = argparse.ArgumentParser(description="安顺麻将 Android 真机全流程真人模拟与逐步截图脚本")
    parser.add_argument("--menu", action="store_true", help="进入交互式中文菜单（供 bat 双击启动）")
    parser.add_argument("--apk", help="APK 路径；指定后将先卸载旧包再全新安装")
    parser.add_argument("--clean-data", action="store_true", help="不重装 APK，仅 pm clear 清空数据模拟首次启动")
    parser.add_argument("--keep-data", action="store_true", help="保留现有数据直接继续测试")
    parser.add_argument("--package", default=DEFAULT_PACKAGE, help=f"Android 包名（默认 {DEFAULT_PACKAGE}）")
    parser.add_argument("--serial", help="指定 ADB 设备序列号（多设备时必填）")
    parser.add_argument("--adb", help="手动指定 adb.exe 路径")
    parser.add_argument("--out", help="截图与报告统一输出目录")
    parser.add_argument("--coords", help="自定义归一化坐标 JSON 文件（可只覆盖部分按键）")
    parser.add_argument("--nickname", default="AnshunQA", help="首次建档输入的测试昵称（ASCII 更稳定）")
    parser.add_argument("--stages", default="all", help="要运行的阶段，逗号分隔：install,profile,lobby,settings,tutorial,solo,online")
    parser.add_argument("--autoplay-seconds", type=int, default=56, help="单机 AI 代打推进等待总秒数（默认 56s）")
    parser.add_argument("--dry-run", action="store_true", help="仅演练输出 ADB 命令，不实际操作手机")
    args = parser.parse_args()

    if args.menu and not prompt_interactive_menu(args):
        return 0

    ts = dt.datetime.now().strftime("%Y%m%d-%H%M%S")
    out_dir = Path(args.out).resolve() if args.out else (Path("build") / f"e2e-walkthrough-{ts}").resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    adb_bin = find_adb(args.adb)
    drv = AdbDriver(adb_bin, args.serial, args.package, out_dir, dry_run=args.dry_run)
    if args.coords:
        custom = json.loads(Path(args.coords).read_text(encoding="utf-8"))
        for k, v in custom.items():
            drv.coords[k] = (float(v[0]), float(v[1]))

    all_stages = ["install", "profile", "lobby", "settings", "tutorial", "solo", "online"]
    selected = all_stages if args.stages.strip().lower() == "all" else [s.strip() for s in args.stages.split(",") if s.strip()]

    drv.detect_device_and_size()
    drv.run(["shell", "svc", "power", "stayon", "usb"], check=False)
    drv.start_logcat()
    try:
        if "install" in selected:
            stage_install(drv, args.apk, clean_data=args.clean_data or (not args.keep_data and not args.apk))
        if "profile" in selected:
            stage_profile(drv, args.nickname)
        if "lobby" in selected:
            stage_lobby(drv)
        if "settings" in selected:
            stage_settings(drv)
        if "tutorial" in selected:
            stage_tutorial(drv)
        if "solo" in selected:
            stage_solo_full_round(drv, args.autoplay_seconds)
        if "online" in selected:
            stage_online(drv)
    finally:
        drv.stop_logcat()
        (out_dir / "steps.json").write_text(json.dumps(drv.steps, ensure_ascii=False, indent=2), encoding="utf-8")
        errors = scan_logcat_errors(out_dir)
        generate_html_report(out_dir, drv.steps, errors)
        report_path = out_dir / "index.html"
        print(f"\n[DONE] 共保存 {len(drv.steps)} 张操作截图 -> {out_dir}")
        print(f"[DONE] 双击查看总览报告: {report_path}")
        if errors:
            print(f"[WARN] logcat 捕获到 {len(errors)} 条错误日志，请查看 {out_dir / 'logcat.txt'}")
        if args.menu and report_path.is_file() and hasattr(os, "startfile"):
            try:
                os.startfile(str(report_path))
            except Exception:
                pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
