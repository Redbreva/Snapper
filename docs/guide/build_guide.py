#!/usr/bin/env python3
import os
import runpy
import sys

shared = os.path.expanduser("~/Developer/BBCGameKit/Tools/build_guide.py")
if not os.path.exists(shared):
    sys.exit(f"Missing shared guide builder: {shared}")
runpy.run_path(shared, run_name="__main__")
