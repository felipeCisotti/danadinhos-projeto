create table private.party_invites (
 party_id uuid primary key references public.parties(id) on delete cascade,
 token uuid not null unique default gen_random_uuid()
);
revoke all on private.party_invites from public,anon,authenticated;
alter table public.party_guests add column rsvp_at timestamptz;

create function public.generate_party_invite(p_party uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare t uuid;
begin
 if (auth.jwt()->'app_metadata'->>'role') is distinct from 'gestora' then raise exception 'Acesso restrito.'; end if;
 perform 1 from public.parties where id=p_party and status='aprovado' for share;
 if not found then raise exception 'A festa precisa estar aprovada.'; end if;
 insert into private.party_invites(party_id) values(p_party) on conflict do nothing;
 select token into t from private.party_invites where party_id=p_party;
 return t;
end $$;

create function public.read_party_invite(p_token uuid) returns table(event_date date,event_time time)
language sql stable security definer set search_path='' as $$
 select p.event_date,p.event_time from private.party_invites i join public.parties p on p.id=i.party_id
 where i.token=p_token and p.status='aprovado'
$$;

create function public.confirm_party_invite(p_token uuid,p_name text,p_age integer,p_phone text) returns void
language plpgsql security definer set search_path='' as $$
declare party uuid; guest uuid; digits text:=regexp_replace(p_phone,'[^0-9]','','g');
begin
 select p.id into party from private.party_invites i join public.parties p on p.id=i.party_id
 where i.token=p_token and p.status='aprovado' for update of p;
 if not found then raise exception 'Convite indisponível.'; end if;
 if p_name is null or length(trim(p_name)) not between 1 and 200 or p_age is null or p_age not between 0 and 120 or p_phone is null or length(p_phone)>40 or length(digits) not between 8 and 15 then raise exception 'Confira nome, idade e telefone.'; end if;
 select id into guest from public.party_guests where party_id=party and lower(trim(name))=lower(trim(p_name)) and age=p_age and regexp_replace(phone,'[^0-9]','','g')=digits order by created_at,id limit 1;
 perform set_config('app.invite_party',party::text,true);
 if guest is null then
   insert into public.party_guests(party_id,name,age,phone,rsvp_at) values(party,trim(p_name),p_age,trim(p_phone),now());
 else
   update public.party_guests set rsvp_at=now() where id=guest and rsvp_at is null;
 end if;
 perform set_config('app.invite_party','',true);
end $$;
revoke all on function public.generate_party_invite(uuid),public.read_party_invite(uuid),public.confirm_party_invite(uuid,text,integer,text) from public,anon,authenticated;
grant execute on function public.generate_party_invite(uuid) to authenticated;
grant execute on function public.read_party_invite(uuid),public.confirm_party_invite(uuid,text,integer,text) to anon,authenticated;
create or replace function private.guard_reception_record() returns trigger
language plpgsql security definer set search_path='' as $$
declare event_status text;
begin
 if TG_TABLE_NAME='party_guests' and current_setting('app.invite_party',true)=new.party_id::text then return new; end if;
 if coalesce(auth.jwt()->'app_metadata'->>'role','') not in ('gestora','recepcao') then
   raise exception 'Acesso não permitido.';
 end if;
 if TG_OP='UPDATE' and new.party_id<>old.party_id then
   raise exception 'O vínculo com a festa não pode ser alterado.';
 end if;
 select status into event_status from public.parties where id=new.party_id;
 if not found then raise exception 'Festa não encontrada.'; end if;
 if event_status='cancelado' then raise exception 'Esta festa está cancelada. Os registros são somente para consulta.'; end if;
 if TG_TABLE_NAME='party_guests' then
   if TG_OP='UPDATE' then
     if new.id<>old.id or new.created_at<>old.created_at then raise exception 'Identificação do convidado não pode ser alterada.'; end if;
     if old.checked_in_at is not null and new.checked_in_at is distinct from old.checked_in_at then
       raise exception 'A entrada já foi registrada. Não há registro de saída.';
     end if;
   end if;
   if new.checked_in_at is not null and (TG_OP='INSERT' or old.checked_in_at is null) then
     if event_status<>'aprovado' then raise exception 'A entrada só pode ser registrada em festa aprovada.'; end if;
     new.checked_in_at:=statement_timestamp();
   end if;
 else
   new.updated_at:=statement_timestamp();
 end if;
 return new;
end $$;

