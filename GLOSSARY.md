# APEX development pod

This pod provides a local Oracle Database and APEX environment for application development.

## Language

**Database user**

An Oracle Database login that owns a schema. Provisioning in this pod pairs it with an **APEX workspace** of the same name.

**APEX workspace**

An application development area in APEX that can access one or more database schemas.

**APEX workspace administrator**

An APEX account with administrative privileges within one **APEX workspace**. Provisioning creates an account with the same name as the associated **database user**.

**APEX instance administrator**

An APEX account with administrative privileges across the instance. The pod configures the `ADMIN` account for this role.
