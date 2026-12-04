-- Run on the EXISTING V8.5.6 project after backup. No historical rows deleted.
begin;
create index if not exists idx_v9_paid_history on public.orders(closed_at desc,id) where status='paid';
create or replace function public.v9_pay_order(p_order_id uuid,p_method text,p_received numeric,p_device_id text)
returns jsonb language plpgsql security invoker set search_path=public as $$
declare o public.orders%rowtype; p public.payments%rowtype;
begin
 if auth.uid() is null or not public.is_active_admin() then raise exception 'Not authorized'; end if;
 select * into strict o from public.orders where id=p_order_id for update;
 if o.status not in ('ready_to_pay','paid') then raise exception 'Order is not ready to pay'; end if;
 select * into p from public.payments where order_id=o.id order by paid_at desc limit 1;
 if o.status='paid' then
   if p.id is null then raise exception 'Paid order has no payment record; review manually'; end if;
   return jsonb_build_object('order',to_jsonb(o),'payment',to_jsonb(p));
 end if;
 if o.table_id is not null and not exists(select 1 from public.pos_table_locks where table_id=o.table_id and device_id=p_device_id and user_id=auth.uid() and expires_at>now()) then raise exception 'Table lock expired'; end if;
 if p.id is not null then
   -- Old partially completed payment: do not charge again or silently reconcile.
   raise exception 'Existing payment on open order; review manually before closing';
 end if;
 if p_method is null or p_method not in ('cash','bank_transfer','qr','other') or p_received is null or p_received<0 or (p_method='cash' and p_received<o.grand_total) then raise exception 'Invalid payment'; end if;
 insert into public.payments(order_id,method,amount,received_amount,change_amount,paid_by) values(o.id,p_method,o.grand_total,p_received,greatest(0,p_received-o.grand_total),auth.uid()) returning * into p;
 update public.orders set status='paid',closed_at=now(),closed_by=auth.uid() where id=o.id returning * into o;
 return jsonb_build_object('order',to_jsonb(o),'payment',to_jsonb(p));
end $$;
revoke all on function public.v9_pay_order(uuid,text,numeric,text) from public,anon;
grant execute on function public.v9_pay_order(uuid,text,numeric,text) to authenticated;
commit;
