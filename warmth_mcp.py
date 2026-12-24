#!/usr/bin/python3
"""The old name of throttle_mcp.py. Kept for Claude settings that still point here."""
import os
import sys

if os.environ.get("WARMTH_MCP_ALLOW_SET") == "1":
    os.environ["THROTTLE_MCP_ALLOW_SET"] = "1"
server = os.path.join(os.path.dirname(os.path.realpath(__file__)), "throttle_mcp.py")
os.execv("/usr/bin/python3", ["/usr/bin/python3", server] + sys.argv[1:])
