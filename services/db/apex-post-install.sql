set feedback on termout on verify off
set trimout on trimspool on
set pages 40 lines 200
set num 20

whenever sqlerror exit failure rollback
whenever oserror exit failure rollback

@@config.sql

prompt
prompt ~~~ START: APEX POST INSTALL ~~~

prompt
prompt ~~~ SET SESSION TO CONTAINER &ORDS_DBSERVICENAME ~~~
@@set-container.sql

@@apex-instance-setup.sql

variable provision_user       varchar2(4000 byte)
variable provision_rest       varchar2(4000 byte)
variable provision_first_name varchar2(4000 byte)
variable provision_last_name  varchar2(4000 byte)
variable provision_email      varchar2(4000 byte)

begin
    :provision_user       := q'~&DB_USER_NAME~';
    :provision_rest       := 'true';
    :provision_first_name := 'APEX';
    :provision_last_name  := initcap(:provision_user);
    :provision_email      := 'apex.' || lower(:provision_user) || '@example.com';
end;
/

@@user-create.sql

prompt
prompt ~~~ DONE: APEX POST INSTALL ~~~
prompt
prompt Instance URL: https://localhost:8443/ords/
prompt

exit success
