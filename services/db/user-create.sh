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

sql_dir=$(cd -- "$(dirname -- "$0")" && pwd)
if [[ ! -r $sql_dir/config.sql ]]; then
    printf 'ERROR: Cannot read %s/config.sql\n' "$sql_dir" >&2
    exit 1
fi

# Hex keeps UTF-8 arguments out of the SQL*Plus command syntax.
bind_arg() {
    local name=$1 value=$2 encoded offset
    if (( ${#value} > 4000 )); then
        # Represent bind overflow with an overlength value SQL can validate.
        printf "    :%s := rpad('X', 4000);\n" "$name"
        return
    fi

    encoded=$(printf '%s' "$value" | od -An -v -tx1 | tr -d '[:space:]') || return
    printf '    :%s := utl_i18n.raw_to_char(hextoraw(\n' "$name"
    # Keep each line within SQL*Plus limits and decode only after reassembly.
    for (( offset = 0; offset < ${#encoded}; offset += 2000 )); do
        printf "        '%s' ||\n" "${encoded:offset:2000}"
    done
    printf "        ''), 'AL32UTF8');\n"
}

user_bind=$(bind_arg provision_user "$1")
rest_bind=$(bind_arg provision_rest "${2-}")
first_bind=$(bind_arg provision_first_name "${3-}")
last_bind=$(bind_arg provision_last_name "${4-}")
email_bind=$(bind_arg provision_email "${5-}")

NLS_LANG=.AL32UTF8 exec sqlplus -s -L / as sysdba <<SQL
set echo off verify off
set trimout on pages 40 lines 200
whenever sqlerror exit failure rollback
whenever oserror  exit failure rollback

@"$sql_dir/config.sql"
@"$sql_dir/set-container.sql"

variable provision_user       varchar2(4000 byte)
variable provision_rest       varchar2(4000 byte)
variable provision_first_name varchar2(4000 byte)
variable provision_last_name  varchar2(4000 byte)
variable provision_email      varchar2(4000 byte)

begin
$user_bind
$rest_bind
$first_bind
$last_bind
$email_bind
end;
/

@"$sql_dir/user-create.sql"
exit success
SQL
