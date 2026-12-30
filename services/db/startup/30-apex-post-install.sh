#!/bin/sh

# Oracle sources startup hooks. Keep shell options, traps and exits local.
(
  sql_dir=/pod/services/db
  sql_file=$sql_dir/apex-post-install.sql
  if [ ! -r "$sql_dir/config.sql" ]; then
    printf 'ERROR: Cannot read %s/config.sql\n' "$sql_dir" >&2
    exit 1
  fi

  until sqlplus -s -L / as sysdba <<SQL | tr -d '\r' | grep -qx 'VALID'
set pages 0 feedback off heading off verify off echo off trimspool on
whenever sqlerror exit failure
whenever oserror exit failure
@$sql_dir/config.sql
@$sql_dir/set-container.sql
select status from dba_registry where comp_id = 'APEX';
exit success
SQL
  do
    printf 'INFO : APEX not installed. Retrying in 10s...\n'
    sleep 10
  done

  printf 'INFO : APEX installed. Running post-install SQL: %s\n' "$sql_file"
  sqlplus -s -L / as sysdba @"$sql_file"
) >>/proc/1/fd/1 2>>/proc/1/fd/2 &
