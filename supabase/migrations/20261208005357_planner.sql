create schema if not exists planner_private;
revoke all on schema planner_private from public, anon, authenticated;
grant usage on schema planner_private to authenticated;

create table planner_private.records (
  account uuid not null references auth.users(id) on delete cascade,
  id uuid not null,
  kind text not null,
  data jsonb not null check (jsonb_typeof(data) = 'object'),
  rev bigint not null check (rev > 0),
  deleted boolean not null default false,
  xp integer not null default 0 check (xp >= 0),
  cycle integer not null default 0 check (cycle >= 0),
  primary key (account, id)
);
create table planner_private.changes (
  account uuid not null references auth.users(id) on delete cascade,
  cursor bigint not null,
  record jsonb not null,
  primary key (account, cursor)
);
create table planner_private.receipts (
  account uuid not null references auth.users(id) on delete cascade,
  operation uuid not null,
  result jsonb not null,
  primary key (account, operation)
);
create table planner_private.xp_ledger (
  account uuid not null references auth.users(id) on delete cascade,
  source uuid not null,
  cycle integer not null,
  points integer not null,
  policy_version integer not null,
  primary key (account, source),
  foreign key (account, source) references planner_private.records(account, id) on delete cascade
);
create index xp_ledger_cycle on planner_private.xp_ledger(account, cycle);
create unique index prestige_once_per_cycle
  on planner_private.records(account, ((data->>'cycle')::integer))
  where kind = 'prestige' and not deleted;

alter table planner_private.records enable row level security;
alter table planner_private.changes enable row level security;
alter table planner_private.receipts enable row level security;
alter table planner_private.xp_ledger enable row level security;
create policy own_records on planner_private.records to authenticated using ((select auth.uid()) = account);
create policy own_changes on planner_private.changes to authenticated using ((select auth.uid()) = account);
create policy own_receipts on planner_private.receipts to authenticated using ((select auth.uid()) = account);
create policy own_xp on planner_private.xp_ledger to authenticated using ((select auth.uid()) = account);

create function planner_private.points(record_kind text, data jsonb)
returns integer language sql immutable strict set search_path = '' as $$
  select case
    when record_kind = 'check' then
      10 * greatest(0, least(coalesce((data->>'actual')::bigint, 0),
        greatest(1, coalesce((data->>'target')::bigint, 1)))) /
      greatest(1, coalesce((data->>'target')::bigint, 1))
    when record_kind = 'goalRun' and data->>'done' = 'true' then
      20 * greatest(1, least(3, coalesce((data->>'difficulty')::integer, 1)))
    when record_kind = 'journal' and length(btrim(data->>'text')) > 0 then 5
    when record_kind = 'training' and
      (jsonb_array_length(coalesce(data->'sets', '[]'::jsonb)) > 0 or
       coalesce((data->>'cardio')::integer, 0) > 0) then 10
    when record_kind = 'challenge' then 30
    else 0
  end::integer
$$;

create function planner_private.apply(operation jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
  operation_id uuid := (operation->>'id')::uuid;
  prior_result jsonb;
  change jsonb;
  patch jsonb;
  base_data jsonb;
  existing planner_private.records%rowtype;
  written planner_private.records%rowtype;
  target_id uuid;
  target_kind text;
  removing boolean;
  whole_conflict boolean;
  fields jsonb;
  conflicts jsonb := '[]';
  results jsonb := '[]';
  result jsonb;
  sequence_id bigint;
  current_cycle integer;
  new_cycle integer;
  points integer;
  linked_field text;
  link_id text;
  link_kind text;
begin
  if actor is null or operation_id is null then
    raise exception 'Sessão necessária' using errcode = '42501';
  end if;
  if jsonb_typeof(operation->'changes') is distinct from 'array' or
      jsonb_array_length(operation->'changes') not between 1 and 100 or
      pg_column_size(operation) > 300000 then
    raise exception 'Operação inválida' using errcode = '22023';
  end if;

  -- The account lock lasts until commit. A cursor cannot pass an unseen transaction.
  perform pg_advisory_xact_lock(hashtextextended(actor::text, 67112));
  select receipt.result into prior_result
    from planner_private.receipts receipt where receipt.account = actor and receipt.operation = operation_id;
  if found then return prior_result; end if;

  if (select count(distinct item->>'id') from jsonb_array_elements(operation->'changes') item)
     <> jsonb_array_length(operation->'changes') then
    raise exception 'Registros repetidos na operação' using errcode = '22023';
  end if;

  for change in select value from jsonb_array_elements(operation->'changes') loop
    target_id := (change->>'id')::uuid;
    target_kind := change->>'kind';
    patch := change->'patch';
    removing := coalesce((change->>'remove')::boolean, false);
    if target_id is null or target_kind is null or target_kind not in (
      'preferences','task','check','journal','goal','goalRun','routine','routineLog',
      'habit','habitLog','workout','training','challengeTemplate','challenge',
      'finance','financeEntry','pause','profile','reflection','prestige','recovered','achievement'
    ) or jsonb_typeof(patch) is distinct from 'object' or patch ? 'imageUpload' then
      raise exception 'Registro inválido' using errcode = '22023';
    end if;

    select * into existing from planner_private.records where account = actor and id = target_id;
    if found then
      if target_kind = 'prestige' and existing.kind = 'prestige' and not removing and
         existing.data->>'cycle' = patch->>'cycle' then
        continue;
      end if;
      base_data := coalesce(change->'base'->'data', '{}'::jsonb);
      whole_conflict := existing.kind <> target_kind or (existing.deleted and not removing) or
        (removing and not existing.deleted and existing.data is distinct from base_data);
      select coalesce(jsonb_agg(key order by key), '[]') into fields
        from jsonb_object_keys(patch) as key
        where patch->key is distinct from base_data->key
          and existing.data->key is distinct from base_data->key
          and existing.data->key is distinct from patch->key;
      if whole_conflict or jsonb_array_length(fields) > 0 then
        conflicts := conflicts || jsonb_build_array(jsonb_build_object(
          'id', target_id, 'fields', fields, 'whole', whole_conflict,
          'local', base_data || patch, 'cloud', existing.data, 'deleted', existing.deleted
        ));
        results := results || jsonb_build_array(to_jsonb(existing) - 'account');
      end if;
    end if;
  end loop;
  if jsonb_array_length(conflicts) > 0 then
    result := jsonb_build_object('status', 'conflict', 'conflicts', conflicts, 'records', results);
  else
    select coalesce(max(cursor), 0) into sequence_id from planner_private.changes where account = actor;
    select coalesce(max((data->>'cycle')::integer), 0) + 1 into current_cycle
      from planner_private.records where account = actor and kind = 'prestige' and not deleted;

    for change in select value from jsonb_array_elements(operation->'changes') loop
      target_id := (change->>'id')::uuid;
      target_kind := change->>'kind';
      removing := coalesce((change->>'remove')::boolean, false);
      select * into existing from planner_private.records where account = actor and id = target_id;
      if existing.id is not null and target_kind = 'prestige' and existing.kind = 'prestige'
        and not removing and existing.data->>'cycle' = change->'patch'->>'cycle' then
        results := results || jsonb_build_array(to_jsonb(existing) - 'account');
        continue;
      end if;
      base_data := coalesce(change->'base'->'data', '{}'::jsonb);
      select coalesce(jsonb_object_agg(key, value), '{}'::jsonb) into patch
        from jsonb_each(change->'patch') where value is distinct from base_data->key;
      patch := coalesce(existing.data, '{}'::jsonb) || patch;
      if existing.id is not null and existing.deleted = removing and existing.data = patch then
        results := results || jsonb_build_array(to_jsonb(existing) - 'account');
        continue;
      end if;

      if not removing then
        for linked_field, link_kind in select * from (values
          ('taskId', 'task'), ('goalId', 'goal'), ('routineId', 'routine'),
          ('habitId', 'habit'), ('workoutId', 'workout'), ('profileId', 'profile'),
          ('templateId', 'challengeTemplate'), ('challengeId', 'challenge'),
          ('financeId', 'finance')
        ) as links(field, kind) loop
          link_id := nullif(patch->>linked_field, '');
          if link_id is not null and not exists (
            select 1 from planner_private.records
            where account = actor and id = link_id::uuid and kind = link_kind
          ) then
            raise exception 'Vínculo inválido' using errcode = '23503';
          end if;
        end loop;
        if coalesce(patch->>'imagePath', '') <> '' and (
          target_kind <> 'profile' or split_part(patch->>'imagePath', '/', 1) <> actor::text
        ) then
          raise exception 'Imagem inválida' using errcode = '42501';
        end if;
      end if;

      if target_kind = 'prestige' then
        if removing or existing.id is not null or
           (patch->>'cycle')::integer is distinct from current_cycle or
           (select coalesce(sum(ledger.points), 0) from planner_private.xp_ledger ledger
            where ledger.account = actor and ledger.cycle = current_cycle) < 2900 then
          raise exception 'Prestígio indisponível' using errcode = '22023';
        end if;
      end if;

      points := case when removing then 0 else planner_private.points(target_kind, patch) end;
      new_cycle := case when coalesce(existing.cycle, 0) > 0 then existing.cycle
                        when points > 0 then current_cycle else 0 end;
      insert into planner_private.records(account, id, kind, data, rev, deleted, xp, cycle)
        values (actor, target_id, target_kind, patch, coalesce(existing.rev, 0) + 1, removing, points, new_cycle)
        on conflict (account, id) do update set data = excluded.data, rev = excluded.rev,
          deleted = excluded.deleted, xp = excluded.xp, cycle = excluded.cycle
        returning * into written;

      if new_cycle > 0 then
        insert into planner_private.xp_ledger(account, source, cycle, points, policy_version)
          values (actor, target_id, new_cycle, points, 1)
          on conflict (account, source) do update set points = excluded.points;
      end if;
      sequence_id := sequence_id + 1;
      insert into planner_private.changes(account, cursor, record)
        values (actor, sequence_id, to_jsonb(written) - 'account');
      results := results || jsonb_build_array(to_jsonb(written) - 'account');
    end loop;
    result := jsonb_build_object('status', 'applied', 'records', results);
  end if;

  insert into planner_private.receipts(account, operation, result) values (actor, operation_id, result);
  return result;
end
$$;

create function planner_private.pull(after_cursor bigint)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  actor uuid := auth.uid();
begin
  if actor is null then raise exception 'Sessão necessária' using errcode = '42501'; end if;
  if after_cursor is null or after_cursor < 0 then
    raise exception 'Cursor inválido' using errcode = '22023';
  end if;
  return (
    with page as (
      select cursor, record from planner_private.changes
      where account = actor and cursor > after_cursor order by cursor limit 101
    ), visible as (select * from page order by cursor limit 100)
    select jsonb_build_object(
      'records', coalesce(jsonb_agg(visible.record order by visible.cursor), '[]'),
      'cursor', coalesce(max(visible.cursor), after_cursor),
      'more', (select count(*) = 101 from page)
    ) from visible
  );
end
$$;

create function public.orbita_apply(operation jsonb)
returns jsonb language sql security invoker set search_path = ''
as $$ select planner_private.apply(operation) $$;
create function public.orbita_pull(after_cursor bigint)
returns jsonb language sql stable security invoker set search_path = ''
as $$ select planner_private.pull(after_cursor) $$;

revoke all on all functions in schema planner_private from public, anon, authenticated;
grant execute on function planner_private.apply(jsonb), planner_private.pull(bigint) to authenticated;
revoke all on function public.orbita_apply(jsonb), public.orbita_pull(bigint) from public, anon, authenticated;
grant execute on function public.orbita_apply(jsonb), public.orbita_pull(bigint) to authenticated;

insert into storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
values ('orbita-images', 'orbita-images', false, 1048576, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

create policy orbita_owner_read on storage.objects for select to authenticated
  using (bucket_id = 'orbita-images' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy orbita_owner_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'orbita-images' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy orbita_owner_update on storage.objects for update to authenticated
  using (bucket_id = 'orbita-images' and (storage.foldername(name))[1] = (select auth.uid())::text)
  with check (bucket_id = 'orbita-images' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy orbita_owner_delete on storage.objects for delete to authenticated
  using (bucket_id = 'orbita-images' and (storage.foldername(name))[1] = (select auth.uid())::text);
