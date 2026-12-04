-- PUBLIC ACCESS: any anonymous authenticated visitor can use these POS/admin tables.
-- Enable Anonymous Sign-ins in Supabase Auth separately. No existing rows are deleted.
begin;
-- Separate policies: do not change shared is_active_admin() or stock policies.
do $$
declare r record; predicate text := '(coalesce((auth.jwt()->>''is_anonymous'')::boolean,false))';
begin
 for r in select * from (values
 ('categories','ALL'),('menu_items','ALL'),('reservations','ALL'),
 ('restaurant_settings','ALL'),('restaurant_tables','ALL'),('orders','ALL'),
 ('order_items','ALL'),('payments','SELECT'),('payments','INSERT'),('pos_table_locks','SELECT')
 ) as t(tbl,cmd) loop
 execute format('drop policy if exists %I on public.%I','v857_guest_'||lower(r.cmd),r.tbl);
 execute format('grant %s on public.%I to authenticated',case when r.cmd='ALL' then 'select,insert,update,delete' else r.cmd end,r.tbl);
 execute format('create policy %I on public.%I for %s to authenticated %s', 'v857_guest_'||lower(r.cmd),r.tbl,r.cmd,
 case when r.cmd='INSERT' then 'with check ('||predicate||')' when r.cmd='SELECT' then 'using ('||predicate||')' else 'using ('||predicate||') with check ('||predicate||')' end);
 end loop;
end $$;
drop policy if exists v857_guest_menu_images on storage.objects;
create policy v857_guest_menu_images on storage.objects for all to authenticated
using (bucket_id='menu-images' and coalesce((auth.jwt()->>'is_anonymous')::boolean,false))
with check (bucket_id='menu-images' and coalesce((auth.jwt()->>'is_anonymous')::boolean,false));
-- Atomic lock acquisition, preserving 30-second expiry and existing admin access.
create or replace function public.acquire_pos_table_lock(p_table_id uuid,p_device_id text,p_device_label text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_lock public.pos_table_locks%rowtype;
begin
 if auth.uid() is null or not (public.is_active_admin() or coalesce((auth.jwt()->>'is_anonymous')::boolean,false)) then raise exception 'Not authorized'; end if;
 insert into public.pos_table_locks as l(table_id,device_id,device_label,user_id,locked_at,expires_at)
 values(p_table_id,p_device_id,coalesce(nullif(p_device_label,''),'POS'),auth.uid(),now(),now()+interval '30 seconds')
 on conflict(table_id) do update set device_id=excluded.device_id,device_label=excluded.device_label,user_id=excluded.user_id,locked_at=now(),expires_at=now()+interval '30 seconds'
 where l.expires_at<=now() or (l.device_id=p_device_id and l.user_id=auth.uid()) returning * into v_lock;
 if found then return jsonb_build_object('ok',true); end if;
 select * into v_lock from public.pos_table_locks where table_id=p_table_id;
 return jsonb_build_object('ok',false,'device_label',v_lock.device_label,'expires_at',v_lock.expires_at);
end $$;
create or replace function public.release_pos_table_lock(p_table_id uuid,p_device_id text)
returns boolean language plpgsql security definer set search_path=public as $$
begin
 if auth.uid() is null then return false; end if;
 delete from public.pos_table_locks where table_id=p_table_id and device_id=p_device_id and user_id=auth.uid();
 return found;
end $$;
grant execute on function public.acquire_pos_table_lock(uuid,text,text),public.release_pos_table_lock(uuid,text) to authenticated;
commit;
select 'V8.5.7 public access enabled' as status;
