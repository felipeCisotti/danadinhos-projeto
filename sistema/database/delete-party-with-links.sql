-- Invoked only by the explicit permanent-deletion action.
create function public.delete_party_with_links(p_party uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or auth.jwt()->'app_metadata'->>'role' is distinct from 'gestora' then
   raise exception 'Somente a gestora pode excluir uma festa.';
 end if;
 perform 1 from public.parties where id=p_party for update;
 if not found then raise exception 'Festa não encontrada.'; end if;
 perform set_config('app.deleting_party',p_party::text,true);
 -- Lock bills before checking payments, including payments being entered concurrently.
 perform 1 from public.entries where party_id=p_party for update;
 update public.entries e set party_id=null,assignment_id=null,source='manual'
 where party_id=p_party and (source='manual' or exists(select 1 from public.payments p where p.entry_id=e.id));
 update public.stock_movements set party_id=null where party_id=p_party;
 delete from public.party_guests where party_id=p_party;
 delete from public.party_menu_forms where party_id=p_party;
 delete from public.kitchen_tasks where party_id=p_party;
 delete from public.kitchen_quantities where party_id=p_party;
 delete from public.assignments where party_id=p_party;
 delete from public.parties where id=p_party;
 perform set_config('app.deleting_party','',true);
end $$;
revoke all on function public.delete_party_with_links(uuid) from public,anon,authenticated;
grant execute on function public.delete_party_with_links(uuid) to authenticated;

create or replace function public.guard_entry() returns trigger language plpgsql security invoker set search_path='' as $$
declare paid numeric;
begin
 if TG_OP='UPDATE' and current_user = (select pg_catalog.pg_get_userbyid(proowner) from pg_catalog.pg_proc where oid='public.delete_party_with_links(uuid)'::regprocedure)
    and old.party_id::text=current_setting('app.deleting_party',true) and new.party_id is null and new.assignment_id is null and new.source='manual'
    and (to_jsonb(new)-array['party_id','assignment_id','source'])=(to_jsonb(old)-array['party_id','assignment_id','source']) then return new; end if;
 if TG_OP='UPDATE' then
 select coalesce(sum(amount),0) into paid from public.payments where entry_id=old.id and not voided;
 if new.amount<paid then raise exception 'O valor não pode ser menor que os pagamentos registrados. Estorne primeiro.'; end if;
 if new.kind<>old.kind or new.source<>old.source or new.party_id is distinct from old.party_id or new.assignment_id is distinct from old.assignment_id or new.employee_id is distinct from old.employee_id then
 raise exception 'Os vínculos de uma conta não podem ser alterados.'; end if;
 end if;
 if pg_trigger_depth()<2 and (new.source<>'manual' or (TG_OP='UPDATE' and old.source<>'manual')) then
 raise exception 'Edite esta conta pela festa ou escala de origem.'; end if;
 return new;
end $$;

create or replace function private.guard_kitchen_record() returns trigger language plpgsql security definer set search_path='' as $$
declare target uuid; event_status text;
begin
 if auth.uid() is null or coalesce(auth.jwt()->'app_metadata'->>'role','') not in ('gestora','cozinha') then raise exception 'Acesso não permitido.'; end if;
 if TG_OP='DELETE' and auth.jwt()->'app_metadata'->>'role'='gestora' and old.party_id::text=current_setting('app.deleting_party',true) then return old; end if;
 if TG_TABLE_NAME='kitchen_quantities' and auth.jwt()->'app_metadata'->>'role'<>'gestora' then raise exception 'Somente a gestora pode definir as quantidades.'; end if;
 if TG_OP='DELETE' then target:=old.party_id; else target:=new.party_id; end if;
 select status into event_status from public.parties where id=target;
 if not found then raise exception 'Festa não encontrada.'; end if;
 if event_status='cancelado' then raise exception 'Festa cancelada: somente consulta.'; end if;
 if TG_OP='DELETE' then return old; end if;
 if TG_OP='UPDATE' and (new.party_id<>old.party_id or new.id<>old.id) then raise exception 'O vínculo com a festa não pode ser alterado.'; end if;
 if TG_TABLE_NAME='kitchen_tasks' then
   if TG_OP='UPDATE' and new.done=old.done then new.completed_at:=old.completed_at;
   elsif new.done then new.completed_at:=statement_timestamp();
   else new.completed_at:=null; end if;
 end if;
 return new;
end $$;
