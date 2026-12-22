set define '&' escchar @
set feedback on verify off
set serveroutput on size unlimited format wrapped
set trimout on trimspool on
set pages 40 lines 200
set num 20
col apex_schema         for a15
col apex_version        for a15
col apex_schema_version for a20

whenever sqlerror exit 1
whenever oserror  exit 1

@/workdir/services/db/config.sql

prompt
prompt ~~~ START: APEX POST INSTALL INSTANCE SETUP ~~~

prompt
prompt ~~~ SET SESSION TO CONTAINER FREEPDB1 ~~~
alter session set container = FREEPDB1;

prompt
prompt ~~~ DISABLE DB USER PASSWORD EXPIRY FOR DEFAULT PROFILE ~~~
alter profile default limit
    password_verify_function null
    password_life_time       unlimited
/

prompt
prompt ~~~ DETERMINE CURRENT APEX SCHEMA AND VERSION ~~~
column apex_schema         new_value APEX_SCHEMA
column apex_version        new_value APEX_VERSION
column apex_schema_version new_value APEX_SCHEMA_VERSION

select schema                                as apex_schema,
       version                               as apex_version,
       substr(schema, instr(schema,'_') + 1) as apex_schema_version
  from dba_registry
 where comp_id = 'APEX';

prompt
prompt ~~~ SET SESSION TO CURRENT SCHEMA &APEX_SCHEMA ~~~
alter session set current_schema = &APEX_SCHEMA;

prompt
prompt ~~~ SETUP NETWORK ACL ~~~
begin
    sys.dbms_network_acl_admin.append_host_ace (
        host => '*',
        ace  => sys.xs$ace_type (
            privilege_list => sys.xs$name_list('connect', 'resolve' ),
            principal_name => '&APEX_SCHEMA',
            principal_type => sys.xs_acl.ptype_db ) );
end;
/

prompt
prompt ~~~ SETUP APEX INSTANCE PARAMETERS FOR PLAYGROUND ~~~

declare
    l_services         apex_t_varchar2;
    l_banner_label     varchar2(255);
    l_proxy            varchar2(255);
    l_no_proxy_domains varchar2(4000);
    l_wallet_pwd       varchar2(255);
begin
    -- Split comma-separated service list from generated post-install config.
    l_services := apex_string.split (
                      p_str => coalesce('&ACTIVE_SERVICES', 'db,ords'),
                      p_sep => ',' );

    for i in 1 .. l_services.count loop
        l_services(i) := trim(l_services(i));
    end loop;

    -- Build banner label from the generated pod name.
    l_banner_label     := upper(replace(replace(coalesce('&POD_NAME', 'apex-playground'), '-', ' '), '_', ' '));

    l_proxy            := nullif('&APEX_PROXY', '');
    l_no_proxy_domains := nullif('&APEX_NO_PROXY_DOMAINS', '');
    l_wallet_pwd       := nullif('&APEX_WALLET_PWD', '');

    -- Setup instance
    apex_instance_admin.set_parameter (
        p_parameter => 'ACCOUNT_LIFETIME_DAYS',
        p_value     => '999' );
    apex_instance_admin.set_parameter (
        p_parameter => 'MAX_SESSION_IDLE_SEC',
        p_value     => '43200' );
    apex_instance_admin.set_parameter (
        p_parameter => 'LOGIN_THROTTLE_DELAY',
        p_value     => '2' );
    apex_instance_admin.set_parameter (
        p_parameter => 'STRONG_SITE_ADMIN_PASSWORD',
        p_value     => 'N' );
    apex_instance_admin.set_parameter (
        p_parameter => 'ENV_BANNER_ENABLE',
        p_value     => 'Y' );
    apex_instance_admin.set_parameter (
        p_parameter => 'ENV_BANNER_LABEL',
        p_value     => l_banner_label );
    apex_instance_admin.set_parameter (
        p_parameter => 'ENV_BANNER_COLOR',
        p_value     => case when &APEX_SCHEMA_VERSION >= 260100 then 'accent-13' else 'accent-3' end );
    apex_instance_admin.set_parameter (
        p_parameter => 'ENV_BANNER_POS',
        p_value     => 'LEFT' );
    apex_instance_admin.set_parameter (
        p_parameter => 'MAX_WEBSERVICE_REQUESTS',
        p_value     => 100000000 );
    apex_instance_admin.set_parameter (
        p_parameter => 'ALLOW_SQL_DEVELOPER_WEB',
        p_value     => 'Y' );
    apex_instance_admin.set_parameter (
        p_parameter => 'INSTANCE_PROXY',
        p_value     => l_proxy );
    apex_instance_admin.set_parameter (
        p_parameter => 'INSTANCE_NO_PROXY_DOMAINS',
        p_value     => l_no_proxy_domains );
    apex_instance_admin.set_parameter (
        p_parameter => 'WALLET_PATH',
        p_value     => 'file:/workdir/certificates/wallet' );
    apex_instance_admin.set_parameter (
        p_parameter => 'WALLET_PWD',
        p_value     => l_wallet_pwd );

    if 'maildev' member of l_services then
        apex_instance_admin.set_parameter (
            p_parameter => 'EMAIL_INSTANCE_URL',
            p_value     => 'https://localhost:8443/ords/' );
        apex_instance_admin.set_parameter (
            p_parameter => 'EMAIL_IMAGES_URL',
            p_value     => 'https://localhost:8443/i/' );
        apex_instance_admin.set_parameter (
            p_parameter => 'SMTP_HOST_ADDRESS',
            p_value     => 'localhost' );
        apex_instance_admin.set_parameter (
            p_parameter => 'SMTP_HOST_PORT',
            p_value     => '1025' );
        apex_instance_admin.set_parameter (
            p_parameter => 'SMTP_FROM',
            p_value     => 'mailer@example.com' );
    end if;
end;
/

prompt
prompt ~~~ SETUP APEX INSTANCE ADMIN ~~~
declare
    l_apex_pwd varchar2(255);
begin
    l_apex_pwd := nullif('&APEX_PWD', '');
    if l_apex_pwd is null then
        raise_application_error(-20000, 'APEX_PWD is required in services.db.environment');
    end if;

    apex_instance_admin.create_or_update_admin_user (
        p_username => 'ADMIN',
        p_email    => 'admin@example.com',
        p_password => l_apex_pwd );
end;
/

prompt
prompt ~~~ CREATE PLAYGROUND DATABASE USER AND WORKSPACE ~~~
declare
    l_count pls_integer;
    l_apex_pwd varchar2(255);
begin
    l_apex_pwd := nullif('&APEX_PWD', '');
    if l_apex_pwd is null then
        raise_application_error(-20000, 'APEX_PWD is required in services.db.environment');
    end if;

    select count(*)
      into l_count
      from dba_users
     where username = 'PLAYGROUND';

    if l_count = 0 then
        execute immediate 'create user playground identified by "' ||
                          replace(l_apex_pwd, '"', '""') ||
                          '" default tablespace sysaux';
        execute immediate 'grant '                   ||
                          'connect'                  || ',' ||
                          'resource'                 || ',' ||
                          'alter session'            || ',' ||
                          'create dimension'         || ',' ||
                          'create job'               || ',' ||
                          'create procedure'         || ',' ||
                          'create sequence'          || ',' ||
                          'create table'             || ',' ||
                          'create trigger'           || ',' ||
                          'create view'              || ',' ||
                          'unlimited tablespace'     ||
                          ' to playground';

        -- Grant MLE privs, if available.
        begin
            execute immediate 'grant execute dynamic mle to playground';
            execute immediate 'grant execute on sys.javascript to playground';
            if sys.dbms_db_version.version >= 23 then
                execute immediate 'grant create mle to playground';
            end if;
        exception when others then null;
        end;

        apex_instance_admin.add_workspace (
            p_workspace      => 'PLAYGROUND',
            p_primary_schema => 'PLAYGROUND' );

        apex_instance_admin.enable_workspace('PLAYGROUND');
        apex_util.set_workspace('PLAYGROUND');

        apex_util.create_user (
            p_user_name                    => 'PLAYGROUND',
            p_web_password                 => l_apex_pwd,
            p_developer_privs              => 'ADMIN:CREATE:DATA_LOADER:EDIT:HELP:MONITOR:SQL',
            p_first_name                   => 'APEX',
            p_last_name                    => 'Playground',
            p_email_address                => 'apex.playground@example.com',
            p_change_password_on_first_use => 'N' );
    end if;
end;
/

prompt
prompt ~~~ COMMIT WORK ~~~
commit;

set head off feedback off

prompt
prompt ~~~ REPORT PLAYGROUND DATABASE USER RIGHTS ~~~

prompt
prompt ~~~ Roles ~~~

select lower(granted_role)
  from dba_role_privs
 where grantee = 'PLAYGROUND'
 order by granted_role;

 prompt
 prompt ~~~ Role Based System Privileges ~~~

 select lower(role||': '||privilege)
   from role_sys_privs
  where role in (
            select granted_role
              from dba_role_privs
             where grantee = 'PLAYGROUND' )
  order by role, privilege;

prompt
prompt ~~~ System Privileges ~~~

select lower(privilege)
  from dba_sys_privs
 where grantee = 'PLAYGROUND'
 order by privilege;

prompt
prompt ~~~ Object Privileges ~~~

select lower(owner||'.'||table_name||': '||privilege)
  from dba_tab_privs
 where grantee = 'PLAYGROUND'
 order by owner, table_name, privilege;

set head on feedback on

prompt
prompt ~~~ CONNECT TO PLAYGROUND SCHEMA ~~~
connect playground/apex@//localhost:1521/freepdb1

prompt
prompt ~~~ REST ENABLE PLAYGROUND SCHEMA ~~~
begin
    ords.enable_schema;
    commit;
end;
/
sho err

prompt
prompt ~~~ DONE: APEX POST INSTALL INSTANCE SETUP ~~~
prompt
prompt Instance URL: https://localhost:8443/ords/
prompt

-- Keep exit 0 at the end of the file, otherwise SQL*Plus keeps waiting for
-- input and the post-install process appears stuck.
exit 0
