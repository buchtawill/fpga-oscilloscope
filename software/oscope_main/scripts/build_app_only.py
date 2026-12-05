"""Rebuild application(s) on the existing platform (no XSA re-import).

    vitis -s scripts/build_app_only.py [app ...]     (or: make <app>)

Each named app (default: all) is deleted from the workspace, recreated from apps/<app>/src,
and built. Run create_vitis.py first (or after the XSA changes).
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import vitis_common as vc  # noqa: E402
import vitis  # type: ignore  # noqa: E402

TAG = "build_app_only"


def main():
    vc.install_sigint(TAG)
    apps = vc.resolve_apps(TAG, sys.argv[1:])
    if not os.path.exists(vc.PLATFORM_XPFM):
        vc.die(TAG, "main", f"No platform at {vc.PLATFORM_XPFM}: run create_vitis.py (make) first")

    client = vc.create_client(TAG)
    for app in apps:
        vc.create_and_build_app(TAG, client, app)

    vc.log(TAG, "main", f"Done: {' '.join(apps)}")
    vitis.dispose()
    sys.exit(0)


main()
