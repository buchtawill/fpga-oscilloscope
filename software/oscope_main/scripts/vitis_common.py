"""Shared paths and helpers for the oscope_main Vitis scripts (run under `vitis -s`).

Layout:
  software/oscope_main/apps/<app>/src/   app sources (+ optional lscript.ld); the Vitis
                                         empty_application template supplies CMake files
  software/oscope_main/workspace/        generated Vitis workspace (never committed)
Hardware handoff: fpga/oscope_main/oscope_main_proj/oscope_main_proj.xsa (make bitstream).
"""

import os
import re
import shutil
import signal
import sys

import vitis  # type: ignore

PROJECT_NAME = "oscope_main"
PLATFORM_NAME = f"{PROJECT_NAME}_platform"
CPU = "microblaze_0"                      # MicroBlaze V instance name in design_1
DOMAIN = f"standalone_{CPU}"

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT_DIR = os.path.abspath(os.path.join(SCRIPT_DIR, ".."))
APPS_DIR = os.path.join(ROOT_DIR, "apps")
WORKSPACE = os.path.join(ROOT_DIR, "workspace")
XSA_PATH = os.path.abspath(os.path.join(
    ROOT_DIR, "../../fpga/oscope_main/oscope_main_proj/oscope_main_proj.xsa"))
PLATFORM_XPFM = os.path.join(
    WORKSPACE, PLATFORM_NAME, "export", PLATFORM_NAME, f"{PLATFORM_NAME}.xpfm")

# Template files the app's own src/ may replace (lscript.ld) or must keep (CMake).
TEMPLATE_KEEP = {"CMakeLists.txt", "UserConfig.cmake", "Empty_applicationExample.cmake"}

REPO_ROOT = os.path.abspath(os.path.join(ROOT_DIR, "../.."))

# Per-app build options, applied after the template is created and apps/<app>/src is copied
# into the component (the template's CMake collects src/*.c and src/*.h, not subdirectories).
#   extra_files: (repo-relative path, how to generate it) copied into the component src/:
#                generated headers stay build products, never hand-copied into apps/.
#                NOTE: the Makefile does not track them; rebuild the app after regenerating.
#   opt_level:   USER_COMPILE_OPTIMIZATION_LEVEL in UserConfig.cmake (template default -O0)
#   stack_size:  default _STACK_SIZE in the component's lscript.ld (template default 0x400)
#   heap_size:   default _HEAP_SIZE in the component's lscript.ld (template default 0x800)
#   all_in_lmb:  every `> mig_0` output section goes to lmb_bram_0 (the 64 KB LMB at 0x0): the app has
#                no DDR sections at all (bootloader: runs from the BRAM init, DDR may not be ready)
APP_BUILD_OPTIONS = {
    "oscope_main_app": {
        "extra_files": [
            ("fpga/shared_ip/ad9215_capture/rdl/out/ad9215_capture_regs.h",
             "make -C fpga/shared_ip/ad9215_capture regs"),
            ("fpga/shared_ip/dac_awg/rdl/out/dac_awg_regs.h",    # dac_seq.c (real mode AOUT)
             "make -C fpga/shared_ip/dac_awg regs"),
        ],
        "opt_level": "-O2",
        "stack_size": 0x4000,
        # The CPU's own hot data must not live in DDR next to the VDMA scan-out (HW-proven
        # 2026-12-05): .lmb_bss section always present, stack in the 64 KB LMB BRAM.
        "lmb_bss": True,
        "stack_in_lmb": True,
    },
    "qspi_boot": {                # first-stage bootloader: register-level drivers, all in the LMB
        "opt_level": "-Os",
        "stack_size": 0x800,
        "heap_size": 0,
        "all_in_lmb": True,
    },
    "awg_zero_output": {          # same register header / -O2 as dac_awg_demo
        "extra_files": [
            ("fpga/shared_ip/dac_awg/rdl/out/dac_awg_regs.h",
             "make -C fpga/shared_ip/dac_awg regs"),
        ],
        "opt_level": "-O2",
    },
    "dac_awg_demo": {
        "extra_files": [
            ("fpga/shared_ip/dac_awg/rdl/out/dac_awg_regs.h",
             "make -C fpga/shared_ip/dac_awg regs"),
        ],
        "opt_level": "-O2",
    },
}


# Added to the component's lscript.ld by variants that define APP_HOT_IN_LMB=1: a bss-style output
# section in the 64 KB LMB BRAM (lmb_bram_0 at 0x0) for statics tagged section(".bss.lmb")
# (SCOPE_HOT_DATA). It must come before .bss, whose *(.bss.*) would otherwise take them. The first
# 0x100 bytes stay unused (no object at address 0 = NULL). crt0 does not zero it: main does.
LMB_BSS_SECTION = """.lmb_bss (NOLOAD) : {
   . = 0x100;
   __lmb_bss_start = .;
   *(.bss.lmb)
   . = ALIGN(4);
   __lmb_bss_end = .;
} > lmb_bram_0

"""


def log(tag, func, msg, level="INFO"):
    print(f"{level} [{tag}::{func}] {msg}", flush=True)


def die(tag, func, msg):
    log(tag, func, msg, "ERROR")
    try:
        vitis.dispose()
    except Exception as e:  # noqa: BLE001
        log(tag, func, f"vitis.dispose() failed: {e}", "ERROR")
    sys.exit(1)


def install_sigint(tag):
    def handler(_sig, _frame):
        log(tag, "signal_handler", "Caught Ctrl+C, disposing vitis")
        try:
            vitis.dispose()
        finally:
            sys.exit(130)
    signal.signal(signal.SIGINT, handler)


VARIANTS_FILE = os.path.join(APPS_DIR, "variants.txt")


def load_variants():
    """apps/variants.txt: {variant: (source_app, [defines])}. Also read by the Makefile."""
    variants = {}
    if os.path.exists(VARIANTS_FILE):
        with open(VARIANTS_FILE) as f:
            for line in f:
                fields = line.split("#", 1)[0].split()
                if len(fields) >= 2:
                    variants[fields[0]] = (fields[1], fields[2:])
    return variants


def app_src_dir(app):
    """Source dir of an app or of a variant's source app."""
    src_app = load_variants().get(app, (app, []))[0]
    return os.path.join(APPS_DIR, src_app, "src")


def all_apps():
    return sorted([d for d in os.listdir(APPS_DIR)
                   if os.path.isdir(os.path.join(APPS_DIR, d, "src"))] + list(load_variants()))


def resolve_apps(tag, argv):
    """App names from the command line, or every app under apps/ (+ variants) when none given."""
    apps = argv or all_apps()
    for a in apps:
        if not os.path.isdir(app_src_dir(a)):
            die(tag, "resolve_apps", f"No sources at {app_src_dir(a)}")
    if not apps:
        die(tag, "resolve_apps", f"No apps found under {APPS_DIR}")
    return apps


def create_client(tag):
    log(tag, "create_client", f"Creating vitis client, workspace {WORKSPACE}")
    client = vitis.create_client()
    client.set_workspace(path=WORKSPACE)
    return client


def create_and_build_app(tag, client, app):
    """(Re)create one application component from apps/<app>/src and build it."""
    app_dir = os.path.join(WORKSPACE, app)
    if os.path.exists(app_dir):
        log(tag, "create_and_build_app", f"Removing old component {app_dir}")
        shutil.rmtree(app_dir)

    log(tag, "create_and_build_app", f"Creating application component {app}")
    comp = client.create_app_component(
        name=app, platform=PLATFORM_XPFM, domain=DOMAIN, template="empty_application")

    src = app_src_dir(app)
    dst = os.path.join(app_dir, "src")
    for f in os.listdir(src):
        if f in TEMPLATE_KEEP:
            die(tag, "create_and_build_app",
                f"{app}/src/{f} would replace the Vitis template CMake file; remove it")
    shutil.copytree(src, dst, dirs_exist_ok=True)
    note = " (custom lscript.ld)" if os.path.exists(os.path.join(src, "lscript.ld")) else ""
    log(tag, "create_and_build_app", f"Imported sources from {src}{note}")
    apply_build_options(tag, app, dst)

    log(tag, "create_and_build_app", f"Building {app}")
    if comp.build() != 0:
        die(tag, "create_and_build_app", f"{app} build failed")
    elf = os.path.join(app_dir, "build", f"{app}.elf")
    if not os.path.exists(elf):
        die(tag, "create_and_build_app", f"{app} build reported success but {elf} is missing")
    log(tag, "create_and_build_app", f"{app} built: {elf}")


def _patch_file(tag, path, pattern, repl, what):
    with open(path) as f:
        text = f.read()
    new, n = re.subn(pattern, repl, text, count=1, flags=re.M)
    if n != 1:
        die(tag, "apply_build_options", f"{what}: pattern {pattern!r} not found in {path}")
    with open(path, "w") as f:
        f.write(new)


def apply_build_options(tag, app, dst):
    """Apply APP_BUILD_OPTIONS[app] to the component sources in dst (no-op for other apps)."""
    variant = load_variants().get(app)
    opts = dict(APP_BUILD_OPTIONS.get(variant[0] if variant else app, {}))
    if variant:
        opts["defines"] = opts.get("defines", []) + variant[1]
        log(tag, "apply_build_options", f"{app}: variant of {variant[0]}, defines {variant[1]}")
    if not opts:
        return
    for rel, how in opts.get("extra_files", []):
        path = os.path.join(REPO_ROOT, rel)
        if not os.path.exists(path):
            die(tag, "apply_build_options", f"{app} needs {rel}: generate it with `{how}`")
        shutil.copy2(path, os.path.join(dst, os.path.basename(path)))
        log(tag, "apply_build_options", f"{app}: copied {rel}")
    if "opt_level" in opts:
        _patch_file(tag, os.path.join(dst, "UserConfig.cmake"),
                    r"^set\(USER_COMPILE_OPTIMIZATION_LEVEL\s+[^)]*\)",
                    f"set(USER_COMPILE_OPTIMIZATION_LEVEL {opts['opt_level']})", "opt_level")
        log(tag, "apply_build_options", f"{app}: optimization {opts['opt_level']}")
    if "stack_size" in opts:
        _patch_file(tag, os.path.join(dst, "lscript.ld"),
                    r"^(_STACK_SIZE\s*=\s*DEFINED\(_STACK_SIZE\)\s*\?\s*_STACK_SIZE\s*:\s*)0x[0-9A-Fa-f]+;",
                    rf"\g<1>{opts['stack_size']:#x};", "stack_size")
        log(tag, "apply_build_options", f"{app}: stack {opts['stack_size']:#x}")
    if "heap_size" in opts:
        _patch_file(tag, os.path.join(dst, "lscript.ld"),
                    r"^(_HEAP_SIZE\s*=\s*DEFINED\(_HEAP_SIZE\)\s*\?\s*_HEAP_SIZE\s*:\s*)0x[0-9A-Fa-f]+;",
                    rf"\g<1>{opts['heap_size']:#x};", "heap_size")
        log(tag, "apply_build_options", f"{app}: heap {opts['heap_size']:#x}")
    if opts.get("all_in_lmb"):
        path = os.path.join(dst, "lscript.ld")
        with open(path) as f:
            text = f.read()
        text, n = re.subn(r"> mig_0\b", "> lmb_bram_0", text)
        if n == 0:
            die(tag, "apply_build_options", f"all_in_lmb: no '> mig_0' in {path}")
        with open(path, "w") as f:
            f.write(text)
        log(tag, "apply_build_options", f"{app}: {n} output sections moved to lmb_bram_0")
    if opts.get("lmb_bss") or "APP_HOT_IN_LMB=1" in opts.get("defines", []):
        _patch_file(tag, os.path.join(dst, "lscript.ld"), r"^(\.bss \(NOLOAD\) : \{)",
                    LMB_BSS_SECTION.replace("\\", "\\\\") + r"\g<1>", "lmb_bss section")
        log(tag, "apply_build_options", f"{app}: .lmb_bss section added to lscript.ld")
    if opts.get("stack_in_lmb"):
        _patch_file(tag, os.path.join(dst, "lscript.ld"),
                    r"^(\.stack \(NOLOAD\) : \{[^}]*\}) > mig_0",
                    r"\g<1> > lmb_bram_0", "stack_in_lmb")
        # crt0 clears memset(__bss_start, 0, _end - __bss_start). With the stack in the LMB, the
        # default `_end = .` lands at the LMB stack top (0x0000xxxx < __bss_start): the length goes
        # negative and crt0 wipes DDR until it faults (garbage .bss, 38 s boot; HW 2026-12-05).
        # Keep _end in DDR, at the end of the heap (bss + heap cleared, as before).
        _patch_file(tag, os.path.join(dst, "lscript.ld"), r"^_end = \.;",
                    "_end = _heap_end;", "stack_in_lmb _end")
        log(tag, "apply_build_options", f"{app}: stack placed in lmb_bram_0")
    if opts.get("defines"):
        defs = "\n".join(f'"{d}"' for d in opts["defines"])
        _patch_file(tag, os.path.join(dst, "UserConfig.cmake"),
                    r'^set\(USER_COMPILE_DEFINITIONS\s*\n""\s*\n\)',
                    "set(USER_COMPILE_DEFINITIONS\n" + defs.replace("\\", "\\\\") + "\n)",
                    "defines")
        log(tag, "apply_build_options", f"{app}: defines {' '.join(opts['defines'])}")
