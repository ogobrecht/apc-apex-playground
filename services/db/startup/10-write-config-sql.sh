#!/bin/sh

# Oracle sources startup hooks. Keep shell options, traps and exits local.
(
  set -e
  config_json=/pod/.apc/config.json
  config_file=/pod/services/db/config.sql
  tmp_file=$(mktemp "${config_file}.XXXXXX")
  trap 'rm -f "$tmp_file"' 0

  python3 - "$config_json" >"$tmp_file" <<'PY'
import json
import re
import sys

config_json = sys.argv[1]

def define(name, value):
    if re.search(r"[\x00-\x1f\x7f]", value):
        raise ValueError("SQL*Plus definitions cannot contain control characters")
    quoted = value.replace('"', '""')
    print(f'define {name}="{quoted}"')

try:
    with open(config_json, encoding="utf-8") as source:
        project = json.load(source)

    services = project["services"]
    environment = project["env"]
    definitions = {}
    for service in ("ords", "db"):
        for name, value in environment[service].items():
            if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", name) or not isinstance(value, str):
                raise ValueError(f"env.{service} requires SQL*Plus variable names and string values")
            sql_name = f"{service.upper()}_{name}"
            definitions[sql_name.upper()] = (sql_name, value)
    definitions["ACTIVE_SERVICES"] = ("ACTIVE_SERVICES", ",".join(services))
    definitions["POD_NAME"] = ("POD_NAME", project["pod"]["name"])

    print("set define off")
    for key in sorted(definitions):
        define(*definitions[key])
    print("set define '&'")
except (OSError, KeyError, TypeError, AttributeError, ValueError):
    sys.exit(f"ERROR: Cannot generate config.sql from {config_json}. Check the pod name and env entries for ords and db.")
PY

  mv -f "$tmp_file" "$config_file"
)
