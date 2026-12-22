#!/bin/sh

(
  set -e
  config_file=/workdir/services/db/config.sql
  tmp_file=$(mktemp "${config_file}.XXXXXX")
  trap 'rm -f "$tmp_file"' 0

  python3 - /workdir/.apc/config.json >"$tmp_file" <<'PY'
import json
import re
import sys

def define(name, value):
    if re.search(r"[\x00-\x1f\x7f]", value):
        raise ValueError("SQL*Plus definitions cannot contain control characters")
    quoted = value.replace('"', '""')
    print(f'define {name}="{quoted}"')

try:
    with open(sys.argv[1], encoding="utf-8") as source:
        project = json.load(source)

    services = project["services"]
    definitions = {}
    # Read the database last so its value wins when both services define a key.
    for service in ("ords", "db"):
        for entry in services[service].get("environment", []):
            name, separator, value = entry.partition("=")
            if not separator or not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", name):
                raise ValueError(f"services.{service}.environment requires NAME=value entries")
            definitions[name.upper()] = (name, value)
    definitions["ACTIVE_SERVICES"] = ("ACTIVE_SERVICES", ",".join(services))
    definitions["POD_NAME"] = ("POD_NAME", project["pod"]["name"])

    print("set define off")
    for key in sorted(definitions):
        define(*definitions[key])
    print("set define '&'")
except (OSError, KeyError, TypeError, AttributeError, ValueError):
    sys.exit("ERROR: Cannot generate config.sql from /workdir/apc.json. Check the pod name and service environment entries.")
PY

  mv -f "$tmp_file" "$config_file"
)
