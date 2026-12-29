#!/usr/bin/env bash
set -euo pipefail

usage() {
    printf 'Usage: apc user-create <username> [true|false] [first name] [last name] [email]\n' >&2
}

if (( $# < 1 || $# > 5 )); then
    usage
    exit 1
fi

export LC_ALL=C
username=$1
rest=${2:-true}
first_name=${3:-}
last_name=${4:-}
email=${5:-}
oracle_username='^[A-Za-z][A-Za-z0-9_$#]{0,99}$'

if [[ ! $username =~ $oracle_username ]]; then
    printf 'ERROR: Expected an unquoted Oracle username of up to 100 characters.\n' >&2
    exit 1
fi
if [[ $rest != true && $rest != false ]]; then
    printf 'ERROR: REST must be true or false.\n' >&2
    exit 1
fi
if (( ${#first_name} > 255 || ${#last_name} > 255 || ${#email} > 240 )); then
    printf 'ERROR: First and last names can use up to 255 bytes and email up to 240 bytes.\n' >&2
    exit 1
fi

sql_dir=$(cd -- "$(dirname -- "$0")" && pwd)
if [[ ! -r $sql_dir/config.sql ]]; then
    printf 'ERROR: Cannot read %s/config.sql\n' "$sql_dir" >&2
    exit 1
fi

# Hex keeps arbitrary UTF-8 profile text out of the SQL*Plus command syntax.
hex() {
    printf '%s' "$1" | od -An -v -tx1 | tr -d '[:space:]'
}
first_hex=$(hex "$first_name")
last_hex=$(hex "$last_name")
email_hex=$(hex "$email")

exec sqlplus -s -L / as sysdba <<SQL
set echo off verify off
set trimout on pages 40 lines 200
whenever sqlerror exit failure rollback
whenever oserror  exit failure rollback

@"$sql_dir/config.sql"
@"$sql_dir/set-container.sql"

variable provision_user       varchar2(128)
variable provision_rest       varchar2(5)
variable provision_first_name varchar2(255)
variable provision_last_name  varchar2(255)
variable provision_email      varchar2(240)

begin
    :provision_user       := '$username';
    :provision_rest       := '$rest';
    :provision_first_name := utl_i18n.raw_to_char(hextoraw('$first_hex'), 'AL32UTF8');
    :provision_last_name  := utl_i18n.raw_to_char(hextoraw('$last_hex'),  'AL32UTF8');
    :provision_email      := utl_i18n.raw_to_char(hextoraw('$email_hex'), 'AL32UTF8');
end;
/

@"$sql_dir/user-create.sql"
exit success
SQL
