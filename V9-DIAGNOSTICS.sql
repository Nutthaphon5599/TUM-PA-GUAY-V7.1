-- Read only. Run in Supabase SQL Editor; no changes to records.
select status,count(*) as bills,min(created_at) as oldest,max(created_at) as newest from public.orders group by status;
select o.id,o.order_number,o.status,o.grand_total,count(p.id) as payments from public.orders o left join public.payments p on p.order_id=o.id group by o.id having (o.status='paid' and count(p.id)<>1) or (o.status<>'paid' and count(p.id)>0);
select count(*) as paid_without_close_date from public.orders where status='paid' and closed_at is null;
