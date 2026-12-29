-- Run as SYS in the target container after loading config.sql.
-- Set the provision_user, provision_rest, provision_first_name,
-- provision_last_name and provision_email bind arguments before calling.

set serveroutput on size unlimited format wrapped

prompt
prompt ~~~ PROVISION DATABASE USER, APEX WORKSPACE AND WORKSPACE ADMINISTRATOR ~~~

declare
    l_username      varchar2(128) := upper(:provision_user);
    l_rest          varchar2(5)   := coalesce(:provision_rest, 'true');
    l_password      varchar2(255) := q'~&DB_USER_PWD~';
    l_system_user   varchar2(1);
    l_workspace_id  number;
    l_schema_count  pls_integer;
    l_is_admin      varchar2(3);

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
    if l_username is null
       or not regexp_like(l_username, '^[A-Z][A-Z0-9_$#]{0,99}$', 'c')
    then
        raise_application_error(-20000, 'Expected an unquoted Oracle username of up to 100 characters.');
    end if;
    l_username := sys.dbms_assert.simple_sql_name(l_username);
    :provision_user := l_username;

    if l_rest not in ('true', 'false') then
        raise_application_error(-20000, 'REST must be true or false.');
    end if;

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
            p_first_name                   => coalesce(:provision_first_name, initcap(l_username)),
            p_last_name                    => :provision_last_name,
            p_email_address                => coalesce(:provision_email, lower(l_username) || '@example.com'),
            p_change_password_on_first_use => 'N' );
    end if;
    apex_util.set_security_group_id(null);

    commit;
end;
/

declare
    l_enabled pls_integer;
begin
    if coalesce(:provision_rest, 'true') = 'true' then
        -- Resolve ORDS lazily and preserve the settings of an enabled schema.
        execute immediate 'select count(*) from ords_metadata.ords_schemas ' ||
                          'where parsing_schema = :username and status = ''ENABLED'''
           into l_enabled using :provision_user;
        if l_enabled = 0 then
            dbms_output.put_line('Enabling REST for ' || :provision_user);
            -- ORDS_ADMIN uses definer rights, so ORDS need not inherit SYS privileges.
            execute immediate 'begin ords_metadata.ords_admin.enable_schema(p_schema => :username); end;'
                using :provision_user;
            commit;
        end if;
    end if;
end;
/

set heading off feedback off

begin
    dbms_output.put_line(null);
    dbms_output.put_line('~~~ REPORT ' || :provision_user || ' DATABASE USER RIGHTS ~~~');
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
