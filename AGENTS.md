# AGENTS.md

## Project

This repository defines a local Oracle APEX development pod. `apc.toml` configures the services and custom commands. Services in the pod share a network namespace and can reach each other through `localhost`.

## Database scripts

- The database container mounts this repository at `/pod` and runs the scripts in `services/db/startup/` on startup.
- Edit `apc.toml` to change configuration defaults. The startup scripts generate `services/db/config.sql` from APC's resolved configuration. Keep the generated file and local credentials out of commits.
- Database setup uses `ORDS_DBSERVICENAME` as the Oracle pluggable database name. Use the same name for the ORDS service and the pluggable database.
- Keep custom command descriptions and positional argument labels in `apc.toml` aligned with their scripts.
- Check shell syntax and TOML parsing after edits. Verify database changes through the affected entry points on a development pod when available, and report any runtime checks you could not run.
