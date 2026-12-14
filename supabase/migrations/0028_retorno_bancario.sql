-- ERP DAS Engenharia · Leitura do arquivo de retorno do banco (CNAB 240)
-- A tela lê o arquivo e manda os pagamentos com a situação que o banco informou. Aqui cada um é localizado nos arquivos
-- de pagamento gerados pela conta e, se o banco confirmou o pagamento, o título é baixado. Rejeitados e agendados
-- não mexem em nada. A folha só é baixada quando todos os salários do arquivo foram pagos e somam o título.

create table fin_retornos (
  id uuid primary key default gen_random_uuid(),
  conta_id uuid not null references fin_contas(id),
  arquivo text,
  resultado jsonb not null,
  lido_por text default meu_nome(), lido_em timestamptz not null default now()
);
alter table fin_retornos enable row level security;
revoke all on fin_retornos from anon;
grant select on fin_retornos to authenticated;
create policy sel on fin_retornos for select to authenticated using (eh('financeiro','diretor'));   -- gravação só pela função

-- identificador do pagamento no arquivo ("seu número"): os 20 últimos caracteres de origem + identificador
create function fin_remessa_chave(p_origem text, p_id text) returns text language sql immutable as $$
  select upper(right(regexp_replace(p_origem || p_id, '[^A-Za-z0-9]', '', 'g'), 20))
$$;

create function fin_retorno_aplicar(p_conta uuid, p_arquivo text, p_itens jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare x record; m record; t record; g record; res jsonb := '[]'; r text; det text; n_arq int;
begin
  if meu_perfil() not in ('financeiro','diretor') then raise exception 'Só o financeiro ou o diretor lê o retorno do banco.'; end if;
  if not exists (select 1 from fin_contas where id = p_conta) then raise exception 'Conta não encontrada.'; end if;
  if jsonb_array_length(coalesce(p_itens, '[]')) = 0 then raise exception 'O arquivo não tem pagamentos.'; end if;

  for x in select * from jsonb_to_recordset(p_itens) i(chave text, nome text, situacao text, data date, valor numeric, motivo text) loop
    r := null; det := x.motivo;
    select i->>'origem' origem, i->>'origem_id' origem_id, rm.id remessa into m
    from fin_remessas rm, jsonb_array_elements(rm.itens) i
    where rm.conta_id = p_conta and fin_remessa_chave(i->>'origem', i->>'origem_id') = upper(x.chave)
    order by rm.sequencial desc limit 1;
    if not found then r := 'nao_encontrado'; det := 'Pagamento não está em nenhum arquivo gerado por esta conta';
    elsif x.situacao = 'rejeitado' then r := 'rejeitado';
    elsif x.situacao <> 'pago' then r := 'agendado';
    elsif m.origem = 'folha' then r := 'folha';
    else
      select * into t from fin_titulos(null) f where f.origem = m.origem and f.origem_id = m.origem_id;
      if not found then r := 'nao_encontrado'; det := 'O título não existe mais';
      elsif t.situacao = 'pago' then r := 'ja_pago'; det := 'O título já estava baixado';
      else
        begin
          perform fin_baixar(m.origem, m.origem_id, least(coalesce(x.data, current_date), current_date), p_conta, x.valor, 0, 0, 0, 'Arquivo bancário');
          r := 'baixado'; det := 'Baixa registrada';
        exception when others then r := 'erro'; det := sqlerrm; end;
      end if;
    end if;
    res := res || jsonb_build_object('chave', x.chave, 'nome', x.nome, 'valor', x.valor, 'data', x.data, 'resultado', r, 'detalhe', det, 'origem', m.origem, 'remessa', m.remessa,
      'titulo', case when m.origem = 'folha' then split_part(m.origem_id, ':', 1) || ':' || split_part(m.origem_id, ':', 2) else m.origem_id end);
  end loop;

  -- folha: um título para vários salários
  for g in select e->>'titulo' titulo, (e->>'remessa')::uuid remessa, count(*) n, sum((e->>'valor')::numeric) soma, max((e->>'data')::date) data
           from jsonb_array_elements(res) e where e->>'resultado' = 'folha' group by 1, 2 loop
    select count(*) into n_arq from fin_remessas rm, jsonb_array_elements(rm.itens) i
    where rm.id = g.remessa and i->>'origem' = 'folha' and i->>'origem_id' like g.titulo || ':%';
    select * into t from fin_titulos(null) f where f.origem = 'folha' and f.origem_id = g.titulo;
    if not found then r := 'nao_encontrado'; det := 'O título da folha não existe mais';
    elsif t.situacao = 'pago' then r := 'ja_pago'; det := 'A folha já estava baixada';
    elsif g.n = n_arq and abs(g.soma - t.valor) < 0.01 then
      begin
        perform fin_baixar('folha', g.titulo, least(coalesce(g.data, current_date), current_date), p_conta, g.soma, 0, 0, 0, 'Arquivo bancário');
        r := 'baixado'; det := 'Folha baixada: todos os salários foram pagos';
      exception when others then r := 'erro'; det := sqlerrm; end;
    else r := 'folha_parcial';
      det := 'Salário pago, mas a folha não foi baixada: ' || g.n || ' de ' || n_arq || ' salário(s) do arquivo pagos, somando ' || g.soma || ' de ' || t.valor || '. Dê a baixa manual quando o restante for pago.';
    end if;
    res := (select jsonb_agg(case when e->>'resultado' = 'folha' and e->>'titulo' = g.titulo and e->>'remessa' = g.remessa::text
                                  then e || jsonb_build_object('resultado', r, 'detalhe', det) else e end) from jsonb_array_elements(res) e);
  end loop;

  insert into fin_retornos (conta_id, arquivo, resultado) values (p_conta, p_arquivo, res);
  return res;
end $$;
revoke execute on function fin_remessa_chave(text, text), fin_retorno_aplicar(uuid, text, jsonb) from public, anon;
grant execute on function fin_remessa_chave(text, text), fin_retorno_aplicar(uuid, text, jsonb) to authenticated;
