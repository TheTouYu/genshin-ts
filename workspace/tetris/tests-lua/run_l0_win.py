"""tests-lua/run_l0_win.py —— Win11 上的 L0 headless 入口（替代 `lua5.3 tests-lua/run_all.lua`）。

为什么需要它：本机自 2026-11-25 起是 Win11，**没有 lua5.3 可执行文件**（gate.sh 那条命令在
这台机器上跑不了：run_all.lua 用 `io.popen('ls tests-lua/*_test.lua')` 收集文件、再对每个文件
起 `lua5.3` 子进程）。而 L0 是秒级、纯逻辑的判据，不能因为缺解释器整个跳过（跳过 = 假绿）。

做法：用 DSH 运行时的 Python + lupa（内嵌 Lua）**逐文件**跑，语义与 run_all.lua 对齐：
  · 收集 tests-lua/*_test.lua + *_audit.lua，按名字排序；
  · 每个文件一个全新的 LuaRuntime（隔离全局，与「每个文件一个 lua5.3 进程」等价）；
  · 覆盖 os.exit 收集退出码（lupa 里真的 os.exit 会把整个 Python 进程带走）；
  · 退出码 0 = 通过；有失败 ⇒ 打印失败文件与其输出尾部，整体退出码 1。

用法：node scripts/py.mjs workspace/tetris/tests-lua/run_l0_win.py [--only 子串] [--verbose]
已知环境红：tpl_contract_test.lua 的 T2 用 io.popen('ls')——Windows 没有 ls，与本机无关。
"""
import glob
import os
import sys

from lupa import LuaError, LuaRuntime

TAIL = int(os.environ.get('L0_TAIL', '40'))  # 失败时回放多少行日志（调大看早期断言）
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)  # workspace/tetris

GUARD = """
EXIT_CODE = nil
local real_exit = os.exit
os.exit = function(c)
  EXIT_CODE = (c == nil or c == true) and 0 or (c or 0)
  error('__L0_EXIT__', 0)
end
ARG = { [0] = 'x' }
arg = ARG
"""


def run_file(path: str) -> tuple[bool, str]:
    lua = LuaRuntime(unpack_returned_tuples=True)
    out: list[str] = []
    lua.execute(GUARD)
    lua.globals()["L0_PRINT"] = lambda *args: out.append(" ".join(str(a) for a in args))
    # 记录 print 但不刷屏：通过的文件只报 ok，失败的才回放尾部
    lua.execute("local real = print; print = function(...) L0_PRINT(...) end")
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        code = f.read()
    try:
        lua.execute(code)
        return True, ""
    except LuaError as exc:
        code_val = lua.eval("EXIT_CODE")
        text = "\n".join(out[-TAIL:])
        if code_val in (0, None) and "__L0_EXIT__" in str(exc):
            return True, ""
        return False, f"{exc}\n{text}"
    except Exception as exc:  # noqa: BLE001 - 断言失败/语法错都在这里
        return False, f"{exc}\n" + "\n".join(out[-TAIL:])


def main(argv: list[str]) -> int:
    only = None
    if "--only" in argv:
        only = argv[argv.index("--only") + 1]
    os.chdir(ROOT)
    files = sorted(
        glob.glob(os.path.join(HERE, "*_test.lua")) + glob.glob(os.path.join(HERE, "*_audit.lua"))
    )
    if only:
        files = [f for f in files if only in os.path.basename(f)]
    if not files:
        print("no tests found under tests-lua/")
        return 1
    lua_ver = LuaRuntime().eval("_VERSION")
    print(f"lua={lua_ver} (lupa) files={len(files)} root={ROOT}")
    failed: list[str] = []
    for path in files:
        rel = os.path.relpath(path, ROOT).replace(os.sep, "/")
        ok, detail = run_file(path)
        print(f"{rel:<42} {'ok' if ok else 'FAIL'}")
        if not ok:
            failed.append(rel)
            print(detail)
    print(f"\n== headless: {len(files) - len(failed)}/{len(files)} files green ==")
    if failed:
        print("failed: " + ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
