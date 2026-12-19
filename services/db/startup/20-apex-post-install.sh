#!/bin/sh

(
  sql_file=/workdir/services/db/apex-post-install.sql

  until sqlplus -s / as sysdba <<'SQL' | tr -d '\r' | grep -qx 'VALID'
set pages 0 feedback off heading off verify off echo off trimspool on
alter session set container = FREEPDB1;
select status from dba_registry where comp_id = 'APEX';
exit
SQL
  do
    printf 'INFO : APEX not installed. Retrying in 10s...\n'
    sleep 10
  done

  printf 'INFO : APEX installed. Running post-install SQL: %s\n' "$sql_file"
  sqlplus -s / as sysdba @"$sql_file"
) >>/proc/1/fd/1 2>>/proc/1/fd/2 &
