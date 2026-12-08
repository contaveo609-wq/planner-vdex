\set ON_ERROR_STOP on
begin;
insert into auth.users (id, email)
values ('10000000-0000-4000-8000-000000000001', 'orbita-sql-a@example.test'),
       ('10000000-0000-4000-8000-000000000002', 'orbita-sql-b@example.test');
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"10000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
do $test$
declare
  task_id uuid := '20000000-0000-4000-8000-000000000001';
  check_id uuid := '20000000-0000-4000-8000-000000000002';
  challenge_id uuid := '20000000-0000-4000-8000-000000000003';
  prestige_id uuid := '20000000-0000-4000-8000-000000000004';
  task jsonb;
  entry jsonb;
  next_op jsonb;
  result jsonb;
  changes jsonb;
  cursor_before bigint;
  page jsonb;
begin
  next_op := jsonb_build_object('id', gen_random_uuid(), 'changes', jsonb_build_array(
    jsonb_build_object('id', task_id, 'kind', 'task', 'patch', '{"title":"Água","schedules":[]}'::jsonb),
    jsonb_build_object('id', check_id, 'kind', 'check', 'patch',
      jsonb_build_object('taskId', task_id, 'title', 'Água', 'actual', 3, 'target', 8, 'date', '2026-12-07'))
  ));
  result := public.orbita_apply(next_op);
  assert result->>'status' = 'applied';
  assert result->'records'->1->>'xp' = '3';
  assert public.orbita_apply(next_op) = result, 'Reenvio alterou o resultado';
  assert (public.orbita_pull(0)->>'cursor')::int = 2, 'Reenvio duplicou registros';
  task := result->'records'->0;
  entry := result->'records'->1;

  perform public.orbita_apply(jsonb_build_object('id', gen_random_uuid(), 'changes',
    jsonb_build_array(jsonb_build_object('id', check_id, 'kind', 'check', 'base', entry, 'patch', '{"actual":8}'::jsonb))));
  result := public.orbita_apply(jsonb_build_object('id', gen_random_uuid(), 'changes',
    jsonb_build_array(jsonb_build_object('id', check_id, 'kind', 'check', 'base', entry, 'patch', '{"title":"Beber água"}'::jsonb))));
  assert result->'records'->0->>'xp' = '10', 'Campos independentes não foram mesclados';
  assert result->'records'->0->'data'->>'title' = 'Beber água';
  result := public.orbita_apply(jsonb_build_object('id', gen_random_uuid(), 'changes',
    jsonb_build_array(jsonb_build_object('id', check_id, 'kind', 'check', 'base', entry, 'patch', '{"actual":4}'::jsonb))));
  assert result->>'status' = 'conflict';
  assert result->'conflicts'->0->'fields' @> '["actual"]'::jsonb;
  assert result->'conflicts'->0->'local'->>'actual' = '4';
  assert result->'conflicts'->0->'cloud'->>'actual' = '8';
  entry := result->'records'->0;

  result := public.orbita_apply(jsonb_build_object('id', gen_random_uuid(), 'changes',
    jsonb_build_array(jsonb_build_object('id', check_id, 'kind', 'check', 'base', entry, 'patch', '{"actual":0}'::jsonb))));
  assert result->'records'->0->>'xp' = '0', 'Desfazer manteve XP no livro';
  perform public.orbita_apply(jsonb_build_object('id', gen_random_uuid(), 'changes',
    jsonb_build_array(jsonb_build_object('id', task_id, 'kind', 'task', 'base', task, 'remove', true, 'patch', '{}'::jsonb))));
  result := public.orbita_apply(jsonb_build_object('id', gen_random_uuid(), 'changes',
    jsonb_build_array(jsonb_build_object('id', task_id, 'kind', 'task', 'base', task, 'patch', '{"title":"Nova descrição"}'::jsonb))));
  assert result->>'status' = 'conflict' and result->'conflicts'->0->>'deleted' = 'true';
  assert result->'conflicts'->0->'local'->>'title' = 'Nova descrição';

  cursor_before := (public.orbita_pull(0)->>'cursor')::bigint;
  begin
    perform public.orbita_apply(jsonb_build_object('id', gen_random_uuid(), 'changes', jsonb_build_array(
      jsonb_build_object('id', challenge_id, 'kind', 'challenge', 'patch', '{"title":"Teste"}'::jsonb),
      jsonb_build_object('id', gen_random_uuid(), 'kind', 'check',
        'patch', jsonb_build_object('taskId', gen_random_uuid()))
    )));
    raise exception 'Vínculo inválido aceito';
  exception when foreign_key_violation then null;
  end;
  assert jsonb_array_length(public.orbita_pull(cursor_before)->'records') = 0, 'Lote foi gravado parcialmente';

  select jsonb_agg(jsonb_build_object('id', gen_random_uuid(), 'kind', 'challenge',
    'patch', jsonb_build_object('title', 'Desafio ' || i))) into changes from generate_series(1, 97) i;
  next_op := jsonb_build_object('id', gen_random_uuid(), 'changes', changes);
  assert jsonb_array_length(public.orbita_apply(next_op)->'records') = 97;
  assert jsonb_array_length(public.orbita_apply(next_op)->'records') = 97;
  next_op := jsonb_build_object('id', gen_random_uuid(), 'changes', jsonb_build_array(
    jsonb_build_object('id', prestige_id, 'kind', 'prestige', 'patch', '{"cycle":1,"title":"Prestígio"}'::jsonb)));
  result := public.orbita_apply(next_op);
  assert result->>'status' = 'applied';
  assert public.orbita_apply(next_op) = result;
  page := public.orbita_pull(0);
  assert page->>'more' = 'true' and jsonb_array_length(page->'records') = 100;
  page := public.orbita_pull((page->>'cursor')::bigint);
  assert page->>'more' = 'false';
  assert jsonb_array_length(page->'records') > 0;

  perform set_config('request.jwt.claims', '{"sub":"10000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
  assert jsonb_array_length(public.orbita_pull(0)->'records') = 0, 'Outra conta leu dados privados';
  begin
    perform public.orbita_apply(jsonb_build_object('id', gen_random_uuid(), 'changes', jsonb_build_array(
      jsonb_build_object('id', gen_random_uuid(), 'kind', 'check',
        'patch', jsonb_build_object('taskId', task_id)))));
    raise exception 'Vínculo cruzado aceito';
  exception when foreign_key_violation then null;
  end;
end
$test$;
reset role;
set local role anon;
do $test$ begin
  begin
    perform public.orbita_pull(0);
    raise exception 'Leitura anônima aceita';
  exception when insufficient_privilege then null;
  end;
end $test$;
rollback;
