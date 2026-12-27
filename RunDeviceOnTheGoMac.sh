#!/bin/bash
# The menu app now owns device discovery and reconnection.
exec "$(dirname "$0")/RunScrcpyForAllDevicesMac.sh" --watch
