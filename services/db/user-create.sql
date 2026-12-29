-- Run as SYS in the target container after loading config.sql.
-- Declare provision_user, provision_rest, provision_first_name,
-- provision_last_name and provision_email as VARCHAR2(4000 BYTE) binds.
-- Set omitted optional binds to NULL and configure WHENEVER SQLERROR
-- in the calling session or script.

set serveroutput on size unlimited format wrapped

prompt
prompt ~~~ PROVISION DATABASE USER AND APEX WORKSPACE ~~~
prompt

declare
    l_username      varchar2(32767) := :provision_user;
    l_rest          varchar2(32767) := coalesce(:provision_rest, 'true');
    l_first_name    varchar2(32767) := :provision_first_name;
    l_last_name     varchar2(32767) := :provision_last_name;
    l_email         varchar2(32767) := :provision_email;
    l_ascii_letters constant varchar2(52) := 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz';
    l_password      varchar2(255) := q'~&DB_USER_PWD~';
    l_system_user   varchar2(1);
    l_workspace_id  number;
    l_schema_count  pls_integer;
    l_is_admin      varchar2(3);
    l_rest_enabled  pls_integer;

    procedure assert(p_condition in boolean, p_message in varchar2) is
    begin
        if not p_condition or p_condition is null then
            raise_application_error(-20000, p_message);
        end if;
    end assert;

    procedure grant_optional(p_grant in varchar2) is
    begin
        execute immediate p_grant || l_username;
    exception
        when others then
            -- Skip MLE grants when the privilege or object is unavailable.
            if sqlcode not in (-990, -942, -4042) then
                raise;
            end if;
    end grant_optional;
begin
    assert(length(l_username) between 1 and 100
           and translate(substr(l_username, 1, 1), '!' || l_ascii_letters, '!') is null
           and translate(l_username, '!' || l_ascii_letters || '0123456789_$#', '!') is null,
           'Expected an unquoted Oracle username of up to 100 characters.');
    assert(l_rest in ('true', 'false'), 'REST must be true or false.');
    assert(coalesce(lengthb(l_first_name), 0) <= 255
           and coalesce(lengthb(l_last_name), 0) <= 255
           and coalesce(lengthb(l_email), 0) <= 240,
           'First and last names can use up to 255 bytes and email up to 240 bytes.');

    l_username := sys.dbms_assert.simple_sql_name(upper(l_username));
    :provision_user := l_username;
    l_first_name := coalesce(l_first_name, initcap(l_username));
    l_email := coalesce(l_email, lower(l_username) || '@example.com');

    select max(case when oracle_maintained = 'Y' or common = 'YES' then 'Y' else 'N' end)
      into l_system_user
      from dba_users
     where username = l_username;

    if l_system_user = 'Y' then
        raise_application_error(-20000, 'Cannot provision Oracle-maintained or common user ' || l_username);
    end if;

    begin
        l_workspace_id := apex_util.find_security_group_id(p_workspace => l_username);
    exception
        when no_data_found then
            l_workspace_id := null;
    end;

    if l_workspace_id is not null then
        apex_util.set_security_group_id(l_workspace_id);

        select count(*)
          into l_schema_count
          from apex_workspace_schemas
         where workspace_id = l_workspace_id
           and schema = l_username
           and first_schema_provisioned = l_username;

        if l_schema_count = 0 then
            raise_application_error(-20000, 'Conflicting primary schema for APEX workspace ' || l_username);
        end if;

        select max(is_admin)
          into l_is_admin
          from apex_workspace_apex_users
         where workspace_id = l_workspace_id
           and user_name = l_username;

        if l_is_admin = 'No' then
            raise_application_error(-20000, 'Existing APEX account lacks workspace administrator rights: ' || l_username);
        end if;
    end if;

    if l_password is null and (l_system_user is null or l_is_admin is null) then
        raise_application_error(-20000, 'DB_USER_PWD is required to create a database or APEX account.');
    end if;

    if l_system_user is null then
        sys.dbms_output.put_line('Create user ' || l_username);
        execute immediate 'create user ' || l_username || ' identified by "' ||
                          replace(l_password, '"', '""') || '" default tablespace sysaux';
    end if;

    execute immediate 'grant connect, resource, alter session, create dimension, create job, ' ||
                      'create procedure, create sequence, create table, create trigger, create view, ' ||
                      'unlimited tablespace to ' || l_username;

    grant_optional('grant execute dynamic mle to ');
    grant_optional('grant execute on sys.javascript to ');
    if sys.dbms_db_version.version >= 23 then
        grant_optional('grant create mle to ');
    end if;

    if l_workspace_id is null then
        sys.dbms_output.put_line('Create APEX workspace');
        apex_instance_admin.add_workspace (
            p_workspace      => l_username,
            p_primary_schema => l_username );
    end if;

    apex_instance_admin.enable_workspace(l_username);
    if l_is_admin is null then
        apex_util.set_workspace(l_username);
        apex_util.create_user (
            p_user_name                    => l_username,
            p_web_password                 => l_password,
            p_developer_privs              => 'ADMIN:CREATE:DATA_LOADER:EDIT:HELP:MONITOR:SQL',
            p_first_name                   => l_first_name,
            p_last_name                    => l_last_name,
            p_email_address                => l_email,
            p_change_password_on_first_use => 'N' );
    end if;
    apex_util.set_security_group_id(null);

    commit;

    if l_rest = 'true' then
        -- Resolve ORDS lazily and preserve the settings of an enabled schema.
        execute immediate 'select count(*) from ords_metadata.ords_schemas ' ||
                          'where parsing_schema = :username and status = ''ENABLED'''
           into l_rest_enabled using l_username;
        if l_rest_enabled = 0 then
            sys.dbms_output.put_line('Enable REST');
            -- ORDS_ADMIN uses definer rights, so ORDS need not inherit SYS privileges.
            execute immediate 'begin ords_metadata.ords_admin.enable_schema(p_schema => :username); end;'
                using l_username;
            commit;
        end if;
    end if;
end;
/

set heading off feedback off

begin
    sys.dbms_output.put_line(null);
    sys.dbms_output.put_line('~~~ REPORT DATABASE USER RIGHTS FOR ' || :provision_user || ' ~~~');
end;
/

prompt
prompt ~~~ Roles ~~~

select lower(granted_role)
  from dba_role_privs
 where grantee = :provision_user
 order by granted_role;

prompt
prompt ~~~ Role Based System Privileges ~~~

select lower(role || ': ' || privilege)
  from role_sys_privs
 where role in (
           select granted_role
             from dba_role_privs
            where grantee = :provision_user )
 order by role, privilege;

prompt
prompt ~~~ System Privileges ~~~

select lower(privilege)
  from dba_sys_privs
 where grantee = :provision_user
 order by privilege;

prompt
prompt ~~~ Object Privileges ~~~

select lower(owner || '.' || table_name || ': ' || privilege)
  from dba_tab_privs
 where grantee = :provision_user
 order by owner, table_name, privilege;

set heading on feedback on
