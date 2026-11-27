"""Shared paths and helpers for the oscope_main Vitis scripts (run under `vitis -s`).

Layout:
  software/oscope_main/apps/<app>/src/   app sources (+ optional lscript.ld); the Vitis
                                         empty_application template supplies CMake files
  software/oscope_main/workspace/        generated Vitis workspace (never committed)
Hardware handoff: fpga/oscope_main/oscope_main_proj/oscope_main_proj.xsa (make bitstream).
"""

import os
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


def all_apps():
    return sorted(d for d in os.listdir(APPS_DIR)
                  if os.path.isdir(os.path.join(APPS_DIR, d, "src")))


def resolve_apps(tag, argv):
    """App names from the command line, or every app under apps/ when none given."""
    apps = argv or all_apps()
    for a in apps:
        if not os.path.isdir(os.path.join(APPS_DIR, a, "src")):
            die(tag, "resolve_apps", f"No sources at {os.path.join(APPS_DIR, a, 'src')}")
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

    src = os.path.join(APPS_DIR, app, "src")
    dst = os.path.join(app_dir, "src")
    for f in os.listdir(src):
        if f in TEMPLATE_KEEP:
            die(tag, "create_and_build_app",
                f"{app}/src/{f} would replace the Vitis template CMake file; remove it")
    shutil.copytree(src, dst, dirs_exist_ok=True)
    note = " (custom lscript.ld)" if os.path.exists(os.path.join(src, "lscript.ld")) else ""
    log(tag, "create_and_build_app", f"Imported sources from {src}{note}")

    log(tag, "create_and_build_app", f"Building {app}")
    if comp.build() != 0:
        die(tag, "create_and_build_app", f"{app} build failed")
    elf = os.path.join(app_dir, "build", f"{app}.elf")
    if not os.path.exists(elf):
        die(tag, "create_and_build_app", f"{app} build reported success but {elf} is missing")
    log(tag, "create_and_build_app", f"{app} built: {elf}")
