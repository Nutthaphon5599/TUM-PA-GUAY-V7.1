begin;
drop policy if exists v857_guest_all on public.categories;
drop policy if exists v857_guest_all on public.menu_items;
drop policy if exists v857_guest_all on public.reservations;
drop policy if exists v857_guest_all on public.restaurant_settings;
drop policy if exists v857_guest_all on public.restaurant_tables;
drop policy if exists v857_guest_all on public.orders;
drop policy if exists v857_guest_all on public.order_items;
drop policy if exists v857_guest_select on public.payments;
drop policy if exists v857_guest_insert on public.payments;
drop policy if exists v857_guest_select on public.pos_table_locks;
drop policy if exists v857_guest_menu_images on storage.objects;
create or replace function public.acquire_pos_table_lock(p_table_id uuid, p_device_id text, p_device_label text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_lock public.pos_table_locks%rowtype;
begin
  if auth.uid() is null or not public.is_active_admin() then raise exception 'Not authorized'; end if;
  delete from public.pos_table_locks where expires_at <= now();
  select * into v_lock from public.pos_table_locks where table_id=p_table_id for update;
  if found and v_lock.device_id <> p_device_id then
    return jsonb_build_object('ok',false,'device_label',v_lock.device_label,'expires_at',v_lock.expires_at);
  end if;
  insert into public.pos_table_locks(table_id,device_id,device_label,user_id,locked_at,expires_at)
  values(p_table_id,p_device_id,coalesce(nullif(p_device_label,''),'POS'),auth.uid(),now(),now()+interval '30 seconds')
  on conflict(table_id) do update set device_id=excluded.device_id,device_label=excluded.device_label,user_id=excluded.user_id,locked_at=now(),expires_at=now()+interval '30 seconds';
  return jsonb_build_object('ok',true);
end $$;

create or replace function public.release_pos_table_lock(p_table_id uuid, p_device_id text)
returns boolean language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is null then return false; end if;
  delete from public.pos_table_locks where table_id=p_table_id and device_id=p_device_id;
  return true;
end $$;

commit;
