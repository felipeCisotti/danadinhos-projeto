begin;
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"cb610884-9515-450b-8a21-5c9d56369c93","app_metadata":{"role":"gestora"}}',true);
do $$
declare f uuid; bill uuid; item uuid; token uuid; denied boolean:=false;
begin
 insert into public.parties(client,phone,event_date,event_time,guests,amount,status) values('QA rollback','0',current_date,'18:00',1,100,'aprovado') returning id into f;
 token:=public.generate_party_invite(f);
 perform public.confirm_party_invite(token,'QA',8,'00999999999');
 insert into public.kitchen_tasks(party_id,title,responsible) values(f,'QA','QA');
 select id into bill from public.entries where party_id=f;
 insert into public.payments(entry_id,amount,payment_date) values(bill,20,current_date);
 insert into public.stock_items(name,category) values('QA','Alimentos') returning id into item;
 insert into public.stock_movements(item_id,quantity,reason,party_id) values(item,2,'QA',f);
 update public.parties set status='cancelado' where id=f;
 perform set_config('request.jwt.claims','{"sub":"cb610884-9515-450b-8a21-5c9d56369c93","app_metadata":{"role":"recepcao"}}',true);
 begin perform public.delete_party_with_links(f); exception when raise_exception then denied:=true; end;
 if not denied then raise exception 'Permissão incorreta'; end if;
 perform set_config('request.jwt.claims','{"sub":"cb610884-9515-450b-8a21-5c9d56369c93","app_metadata":{"role":"gestora"}}',true);
 perform public.delete_party_with_links(f);
 if exists(select from public.parties where id=f) or exists(select from public.party_guests where party_id=f)
 or exists(select from public.kitchen_tasks where party_id=f) or exists(select from public.read_party_invite(token))
 or not exists(select from public.payments where entry_id=bill and amount=20)
 or not exists(select from public.entries where id=bill and party_id is null)
 or not exists(select from public.stock_movements where item_id=item and party_id is null and quantity=2)
 then raise exception 'Resultado incorreto'; end if;
end $$;
select 'PASS' as result;
rollback;
