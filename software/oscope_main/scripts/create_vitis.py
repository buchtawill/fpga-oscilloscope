"""Create the oscope_main Vitis workspace from scratch: platform from the XSA, then every app.

    vitis -s scripts/create_vitis.py [--platform-only] [app ...]

Wipes workspace/ first. With no app names, builds every apps/<app>/src. The Makefile passes
--platform-only and builds each app with its own rule (so make tracks each ELF separately).
"""

import os
import shutil
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import vitis_common as vc  # noqa: E402
import vitis  # type: ignore  # noqa: E402

TAG = "create_vitis"


def create_platform(client):
    vc.log(TAG, "create_platform", f"Creating platform {vc.PLATFORM_NAME} from {vc.XSA_PATH}")
    plat = client.create_platform_component(
        name=vc.PLATFORM_NAME, hw_design=vc.XSA_PATH,
        cpu=vc.CPU, os="standalone", domain_name=vc.DOMAIN)
    vc.log(TAG, "create_platform", "Building platform")
    plat.build()
    if not os.path.exists(vc.PLATFORM_XPFM):
        vc.die(TAG, "create_platform", f"Platform XPFM not generated at {vc.PLATFORM_XPFM}")
    vc.log(TAG, "create_platform", f"Platform ready: {vc.PLATFORM_XPFM}")


def main():
    vc.install_sigint(TAG)
    args = sys.argv[1:]
    platform_only = "--platform-only" in args
    args = [a for a in args if a != "--platform-only"]
    apps = [] if platform_only else vc.resolve_apps(TAG, args)
    if not os.path.exists(vc.XSA_PATH):
        vc.die(TAG, "main", f"No hardware XSA at {vc.XSA_PATH} "
                            "(run `make -C fpga/oscope_main bitstream`)")

    if os.path.exists(vc.WORKSPACE):
        vc.log(TAG, "main", f"Cleaning old workspace {vc.WORKSPACE}")
        shutil.rmtree(vc.WORKSPACE)
    os.makedirs(vc.WORKSPACE)

    client = vc.create_client(TAG)
    create_platform(client)
    for app in apps:
        vc.create_and_build_app(TAG, client, app)

    vc.log(TAG, "main", f"Done: platform + {len(apps)} app(s): {' '.join(apps) or '(platform only)'}")
    vitis.dispose()
    sys.exit(0)


main()
