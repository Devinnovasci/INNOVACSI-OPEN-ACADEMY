-- Drops everything this project owns, so the migrations can be applied again from nothing.
-- Safe to run twice. It never touches auth, storage, extensions or realtime: those belong to
-- Supabase, not to us. Destroys data by design; that is the point of a rebuild.
drop schema if exists api cascade;
drop schema if exists ops cascade;
drop schema if exists platform cascade;
drop schema if exists engage cascade;
drop schema if exists credentials cascade;
drop schema if exists finance cascade;
drop schema if exists assessment cascade;
drop schema if exists learning cascade;
drop schema if exists admissions cascade;
drop schema if exists catalogue cascade;
drop schema if exists audit cascade;
drop schema if exists core cascade;
drop schema if exists tests cascade;
