-- Phase 00 T03: extensions the schema and tests rely on.
create extension if not exists pgcrypto with schema extensions;
create extension if not exists "uuid-ossp" with schema extensions;
create extension if not exists pg_cron;
create extension if not exists pgtap with schema extensions;
