-- Run only on the local disposable database. Never make a test activation on the live platform.
begin;
insert into auth.users(id,email) values
 ('30000000-0000-4000-8100-000000000001','test-owner@example.invalid'),
 ('30000000-0000-4000-8100-000000000002','test-cards@example.invalid');
insert into public.user_roles(user_id,role) values ('30000000-0000-4000-8100-000000000001','admin');
insert into public.supervisor_permissions(email,manage_cards,manage_platform_settings)
 values ('test-cards@example.invalid',true,true);
do $test$
begin
 if has_function_privilege('anon','public.membership_visibility_set(boolean,timestamptz,timestamptz)','execute') then
   raise exception 'Guest can call the enrollment switch';
 end if;
 update public.membership_visibility_schedule set enabled=true, updated_by=null where id;
 assert public.membership_visibility()->>'visible'='false','seed is not consent';
 update public.membership_visibility_schedule set updated_by='30000000-0000-4000-8100-000000000002' where id;
 assert public.membership_visibility()->>'visible'='false','non-admin legacy grant';
end $test$;
set local role anon;
do $test$
begin
 assert public.membership_visibility()->>'visible'='false';
 assert public.student_membership(repeat('a',40),'request','{}'::jsonb)->>'error'='membership_closed';
end $test$;
reset role;
set local role authenticated;
do $test$
declare s jsonb;
begin
 perform set_config('request.jwt.claim.sub','30000000-0000-4000-8100-000000000002',true);
 perform set_config('request.jwt.claims','{"email":"test-cards@example.invalid"}',true);
 begin
   perform public.membership_visibility_set(true,null,null);
   raise exception 'a delegated supervisor opened enrollment';
 exception when others then
   if sqlerrm <> 'forbidden' then raise; end if;
 end;
 begin
   update public.membership_visibility_schedule set enabled=true, updated_by='30000000-0000-4000-8100-000000000001' where id;
   if found then raise exception 'direct update allowed'; end if;
 exception when insufficient_privilege then null;
 end;
 perform set_config('request.jwt.claim.sub','30000000-0000-4000-8100-000000000001',true);
 perform set_config('request.jwt.claims','{"email":"test-owner@example.invalid"}',true);
 s:=public.membership_visibility_set(true,null,null);
 assert s->>'visible'='true' and s->>'admin_controlled'='true';
 begin
   perform public.membership_visibility_set(true,now(),now()-interval '1 day');
   raise exception 'invalid schedule permitted';
 exception when others then
   if sqlerrm <> 'bad_schedule' then raise; end if;
 end;
 s:=public.membership_visibility_set(false,null,null);
 assert s->>'visible'='false';
 assert public.student_membership(repeat('a',40),'apply','{}'::jsonb)->>'error'='membership_closed';
 perform public.membership_visibility_set(true,null,null);
end $test$;
reset role;
delete from public.user_roles where user_id='30000000-0000-4000-8100-000000000001' and role='admin';
do $test$
begin
 assert public.membership_visibility()->>'visible'='false','revoked admin';
end $test$;
rollback;
