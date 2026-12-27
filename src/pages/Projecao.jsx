import { useState } from 'react'
import { perguntar, avisar } from '../lib/util'
import { sb, q, todos } from '../lib/sb'
import { useDados, Erro, brl, num, pct, soma, Selo, MESES, dataHora, dataBR, tentar, Carregando, confirmar } from '../lib/util'
import { useApp } from '../App'
import { Anexos } from '../lib/Anexos'
import { pedirMotivo, excluirMotivo } from '../lib/Crud'

// registro automático do que mudou em relação à projeção salva anterior, item a item, com observação
// diferença do plano de custo (serviços e recursos) entre esta projeção e a anterior salva
function RecursosMudancas({ pj, anterior, edita }) {
  const { dados, erro, recarregar } = useDados(() => q(sb.rpc('projecao_recursos_mudancas', { p_proj: pj.id })).catch((x) => { if (/schema cache|projecao_recursos_mudancas/i.test(x.message)) return []; throw x }), [pj.id, pj.status])
  const v = (m, x) => (x == null ? '—' : /^-?\d+(\.\d+)?$/.test(x) ? (['preço', 'faturamento', 'recurso incluído', 'recurso retirado'].includes(m.campo) ? brl(x) : num(x, 4)) : x)
  const chave = (m) => ({ projecao_id: pj.id, servico: m.servico, recurso: m.recurso || '', campo: m.campo })
  const obs = (m, t) => tentar(() => (t.trim() ? q(sb.from('projecao_recurso_obs').upsert({ ...chave(m), obs: t.trim() })) : q(sb.from('projecao_recurso_obs').delete().match(chave(m)))), recarregar)
  if (erro) return <Erro msg={erro} />
  return (<><h4>Serviços e recursos do plano de custo: o que mudou em relação à projeção {anterior.numero}</h4>
    <table><thead><tr><th>Serviço</th><th>Recurso</th><th>Mudança</th><th className="dir">Antes</th><th className="dir">Agora</th><th>Observação</th></tr></thead>
      <tbody>{(dados || []).map((m, i) => <tr key={i}><td>{m.servico}</td><td>{m.recurso || '—'}</td><td>{m.campo}</td><td className="dir">{v(m, m.antes)}</td><td className="dir">{v(m, m.depois)}</td>
        <td>{edita ? <input data-edita defaultValue={m.obs || ''} key={m.servico + (m.recurso || '') + m.campo + (m.obs || '')} placeholder="Por que mudou" onBlur={(e) => e.target.value !== (m.obs || '') && obs(m, e.target.value)} aria-label={`Observação ${m.servico} ${m.recurso || ''} ${m.campo}`} /> : m.obs || '—'}</td></tr>)}
        {dados && !dados.length && <tr><td colSpan="6" className="vazio">Nenhum serviço ou recurso mudou em relação à projeção anterior.</td></tr>}</tbody></table></>)
}

function Mudancas({ pj, anterior, edita }) {
  const { dados, erro, recarregar } = useDados(() => q(sb.rpc('projecao_mudancas', { p_proj: pj.id })), [pj.id, pj.projecao_meses?.length])
  const obs = (m, v) => tentar(() => (v.trim() ? q(sb.from('projecao_mudanca_obs').upsert({ projecao_id: pj.id, item_id: m.item_id, obs: v.trim() })) : q(sb.from('projecao_mudanca_obs').delete().eq('projecao_id', pj.id).eq('item_id', m.item_id))), recarregar)
  return (<section className="bloco"><div className="bloco-topo"><h3>O que mudou em relação à projeção {anterior.numero}</h3><button className="sec" onClick={recarregar}>Atualizar</button></div>
    <Erro msg={erro} />
    <table><thead><tr><th>Item</th><th>Mudança</th><th className="dir">Saldo antes</th><th className="dir">Saldo agora</th><th className="dir">Valor antes</th><th className="dir">Valor agora</th><th>Observação</th></tr></thead>
      <tbody>{(dados || []).map((m) => <tr key={m.item_id}><td>{m.codigo} · {m.descricao}</td><td>{m.situacao}{m.distribuicao_mudou ? ' · distribuição nos meses' : ''}</td>
        <td className="dir">{m.qtd_antes == null ? '—' : num(m.qtd_antes, 4)}</td><td className="dir">{m.qtd_depois == null ? '—' : num(m.qtd_depois, 4)} {m.unidade}</td><td className="dir">{m.valor_antes == null ? '—' : brl(m.valor_antes)}</td><td className="dir">{m.valor_depois == null ? '—' : brl(m.valor_depois)}</td>
        <td>{edita ? <input data-edita defaultValue={m.obs || ''} key={m.item_id + (m.obs || '')} placeholder="Por que mudou" onBlur={(e) => e.target.value !== (m.obs || '') && obs(m, e.target.value)} aria-label={'Observação ' + m.codigo} /> : m.obs || '—'}</td></tr>)}
        {dados && !dados.length && <tr><td colSpan="7" className="vazio">Nenhuma mudança de quantidade, valor ou distribuição em relação à projeção anterior.</td></tr>}</tbody></table>
    <RecursosMudancas pj={pj} anterior={anterior} edita={edita} />
  </section>)
}

export default function Projecao() {
  const { obra, eh } = useApp()
  const podeProjetar = eh('diretor', 'engenheiro')
  const [ver, setVer] = useState(0)
  const [ano, setAno] = useState(new Date().getFullYear()); const [sel, setSel] = useState(null)
  const { dados, erro, recarregar } = useDados(async () => {
    const [projs, plano] = await Promise.all([
      q(sb.from('projecoes').select('*, projecao_meses(*)').eq('obra_id', obra.id).eq('ano', ano).order('numero')),
      q(sb.from('planejamentos').select('*').eq('obra_id', obra.id).eq('ano', ano).eq('status', 'aprovado')),
    ])
    let planMes = null
    if (plano[0]) {
      const [servs, dist] = await Promise.all([q(sb.from('v_plan_servicos').select('*').eq('plan_id', plano[0].id)),
        q(sb.from('plan_dist').select('*, plan_servicos!inner(plan_id)').eq('plan_servicos.plan_id', plano[0].id))])
      const taxa = (Number(plano[0].adm_central_pct) + Number(plano[0].imposto_pct)) / 100
      planMes = MESES.map((_, i) => { const ds = dist.filter((d) => d.mes === i + 1)
        const fat = soma(ds, (d) => servs.find((s) => s.id === d.plan_servico_id).faturamento * d.pct_fat / 100)
        return { faturamento: fat, custo: soma(ds, (d) => servs.find((s) => s.id === d.plan_servico_id).custo_total * d.pct_custo / 100) + fat * taxa } })
    }
    return { projs, planMes, planData: plano[0]?.aprovado_em }
  }, [obra.id, ano])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const totais = (ms) => { const c = soma(ms, (m) => m.custo), f = soma(ms, (m) => m.faturamento); return { c, f, l: f - c, p: f ? (f - c) / f * 100 : null } }
  const pj = dados.projs.find((p) => p.id === sel) || dados.projs[dados.projs.length - 1]
  const meses = pj ? [...pj.projecao_meses].sort((a, b) => a.mes - b.mes) : []
  const anterior = pj ? dados.projs.filter((p) => p.numero < pj.numero && p.status === 'salva').slice(-1)[0] : null
  const edita = pj?.status === 'rascunho' && podeProjetar
  const nova = () => tentar(async () => setSel(await q(sb.rpc('projecao_nova', { p_obra: obra.id, p_ano: ano }))), recarregar)
  const gravarMes = (mes, campo, v) => tentar(() => q(sb.from('projecao_meses').update({ [campo]: Number(v) || 0 }).eq('projecao_id', pj.id).eq('mes', mes)), recarregar)
  const gravarTxt = (campo, v) => tentar(() => q(sb.from('projecoes').update({ [campo]: v }).eq('id', pj.id)), recarregar)
  const salvar = async () => (await confirmar('Depois de salva, a projeção fica registrada no histórico e não pode mais ser alterada.', { titulo: 'Salvar projeção ' + pj.numero, ok: 'Salvar e congelar' })) && tentar(() => q(sb.rpc('projecao_salvar', { p_id: pj.id })), recarregar)
  const excluir = async () => { const m = await pedirMotivo('Este rascunho de projeção será descartado.', 'Descartar rascunho', 'Descartar'); m && tentar(() => excluirMotivo('projecoes', pj.id, m), () => { setSel(null); recarregar() }) }
  const linhaAcum = (ms, f) => { let a = 0; return ms.map((m) => (a += Number(f(m)))) }
  const tp = dados.planMes ? totais(dados.planMes) : null

  return (
    <>
      <section className="bloco">
        <div className="bloco-topo"><h3>Histórico de projeções de {obra.codigo}</h3>
          <label className="linha">Ano <input type="number" value={ano} onChange={(e) => { setAno(Number(e.target.value)); setSel(null) }} style={{ width: 90 }} /></label>
          {podeProjetar && <button data-grava onClick={nova}>+ Nova projeção</button>}</div>
        <p className="nota">A projeção não substitui o planejamento, que continua fixo. Meses fechados entram com o realizado do fechamento; os demais são preenchidos pelo engenheiro. No quadro, os meses realizados aparecem com fundo verde claro e os projetados sem fundo.</p>
        <table><thead><tr><th>Versão</th><th>Data</th><th className="dir">Faturamento final</th><th className="dir">Custo final</th><th className="dir">Lucratividade</th><th className="dir">%</th><th className="dir">Diferença p/ anterior</th><th /></tr></thead><tbody>
          {tp && <tr><td>Planejamento inicial</td><td>{dados.planData ? dataHora(dados.planData) : '—'}</td><td className="dir">{brl(tp.f)}</td><td className="dir">{brl(tp.c)}</td><td className="dir">{brl(tp.l)}</td><td className="dir">{pct(tp.p)}</td><td /><td /></tr>}
          {dados.projs.map((p, i) => { const t = totais(p.projecao_meses); const ant = i ? totais(dados.projs[i - 1].projecao_meses) : tp
            return <tr key={p.id} className="clicavel" onClick={() => setSel(p.id)}><td>{p.id === pj?.id ? '▸ ' : ''}Projeção {p.numero} {p.status === 'rascunho' ? <Selo tom="alerta">rascunho</Selo> : <Selo tom="ok">salva</Selo>}</td>
              <td>{dataHora(p.salvo_em || p.criado_em)}</td><td className="dir">{brl(t.f)}</td><td className="dir">{brl(t.c)}</td><td className="dir">{brl(t.l)}</td><td className="dir">{pct(t.p)}</td>
              <td className={'dir ' + (ant && t.l - ant.l < 0 ? 'neg' : 'pos')}>{ant ? brl(t.l - ant.l) : '—'}</td><td className="acoes">Abrir</td></tr> })}
          {!dados.projs.length && <tr><td colSpan="8" className="vazio">Nenhuma projeção em {ano}.</td></tr>}
        </tbody></table>
      </section>

      {pj && <section className="bloco">
        <div className="bloco-topo"><h3>Projeção {pj.numero} · {pj.criado_por}</h3>
          {edita && <><button data-grava onClick={salvar}>Salvar projeção (congela)</button><button data-grava className="link perigo" onClick={excluir}>Descartar rascunho</button></>}</div>
        <div className="rolagem"><table>
          <thead><tr><th />{MESES.map((m, i) => <th key={m} className="dir">{m} {meses[i]?.realizado ? <Selo tom="ok">real</Selo> : ''}</th>)}<th className="dir">Ano</th></tr></thead>
          <tbody>
            {[['custo', 'Custo'], ['faturamento', 'Faturamento']].map(([k, l]) => <tr key={k}><td>{l}</td>
              {meses.map((m) => <td key={m.mes} className="dir" style={m.realizado ? { background: 'rgba(46,125,50,.08)' } : undefined}>{edita && !m.realizado
                ? <input data-edita type="number" step="any" style={{ minWidth: 84 }} defaultValue={m[k]} key={pj.id + k + m.mes + m[k]} aria-label={`${l} ${MESES[m.mes - 1]}`} onBlur={(e) => Number(e.target.value || 0) !== Number(m[k]) && gravarMes(m.mes, k, e.target.value)} />
                : brl(m[k])}</td>)}
              <td className="dir"><b>{brl(soma(meses, (m) => m[k]))}</b></td></tr>)}
            <tr className="total"><td>Lucratividade</td>{meses.map((m) => <td key={m.mes} className={'dir ' + (m.faturamento - m.custo < 0 ? 'neg' : '')}>{brl(m.faturamento - m.custo)}</td>)}<td className="dir">{brl(totais(meses).l)}</td></tr>
            <tr><td>Lucratividade %</td>{meses.map((m) => <td key={m.mes} className="dir nota">{Number(m.faturamento) ? pct((m.faturamento - m.custo) / m.faturamento * 100) : '—'}</td>)}<td className="dir">{pct(totais(meses).p)}</td></tr>
            <tr><td>Custo acumulado</td>{linhaAcum(meses, (m) => m.custo).map((v, i) => <td key={i} className="dir nota">{brl(v)}</td>)}<td /></tr>
            <tr><td>Faturamento acumulado</td>{linhaAcum(meses, (m) => m.faturamento).map((v, i) => <td key={i} className="dir nota">{brl(v)}</td>)}<td /></tr>
            <tr><td>Lucratividade acumulada</td>{linhaAcum(meses, (m) => m.faturamento - m.custo).map((v, i) => <td key={i} className="dir">{brl(v)}</td>)}<td className="dir">{brl(totais(meses).l)}</td></tr>
            <tr><td>Lucratividade acumulada %</td>{(() => { const f = linhaAcum(meses, (m) => m.faturamento), l = linhaAcum(meses, (m) => m.faturamento - m.custo); return f.map((v, i) => <td key={i} className="dir nota">{Number(v) ? pct(l[i] / v * 100) : '—'}</td>) })()}<td className="dir">{pct(totais(meses).p)}</td></tr>
            {dados.planMes && <tr><td>Planejado: custo</td>{dados.planMes.map((m, i) => <td key={i} className="dir nota">{brl(m.custo)}</td>)}<td className="dir nota">{brl(tp.c)}</td></tr>}
            {dados.planMes && <tr><td>Planejado: faturamento</td>{dados.planMes.map((m, i) => <td key={i} className="dir nota">{brl(m.faturamento)}</td>)}<td className="dir nota">{brl(tp.f)}</td></tr>}
            {dados.planMes && <tr><td>Planejado: lucratividade</td>{dados.planMes.map((m, i) => <td key={i} className="dir nota">{brl(m.faturamento - m.custo)}</td>)}<td className="dir nota">{brl(tp.l)}</td></tr>}
            {dados.planMes && <tr><td>Planejado: lucratividade %</td>{dados.planMes.map((m, i) => <td key={i} className="dir nota">{Number(m.faturamento) ? pct((m.faturamento - m.custo) / m.faturamento * 100) : '—'}</td>)}<td className="dir nota">{Number(tp.f) ? pct(tp.l / tp.f * 100) : '—'}</td></tr>}
            {anterior && <tr><td>Mudou em relação à projeção {anterior.numero}</td>{meses.map((m) => { const a = anterior.projecao_meses.find((x) => x.mes === m.mes); const d = a ? (m.faturamento - m.custo) - (a.faturamento - a.custo) : 0
              return <td key={m.mes} className={'dir ' + (d < -0.005 ? 'neg' : d > 0.005 ? 'pos' : 'nota')}>{Math.abs(d) > 0.005 ? brl(d) : '='}</td> })}<td /></tr>}
          </tbody>
        </table></div>
        <div className="form" style={{ marginTop: 12 }}>
          {[['consideracoes', 'Considerações (premissas desta versão)'], ['ganhos', 'Possíveis ganhos'], ['perdas', 'Possíveis perdas']].map(([k, l]) => <label key={k}><span>{l}</span>
            <textarea data-edita disabled={!edita} defaultValue={pj[k] || ''} key={pj.id + k} onBlur={(e) => e.target.value !== (pj[k] || '') && gravarTxt(k, e.target.value)} /></label>)}
          {[['ganhos_valor', 'Valor estimado dos ganhos (R$, opcional)'], ['perdas_valor', 'Valor estimado das perdas (R$, opcional)']].map(([k, l]) => <label key={k}><span>{l}</span>
            <input data-edita type="number" step="any" disabled={!edita} defaultValue={pj[k] ?? ''} key={pj.id + k} onBlur={(e) => String(e.target.value) !== String(pj[k] ?? '') && gravarTxt(k, e.target.value === '' ? null : Number(e.target.value))} /></label>)}
        </div>
        {(Number(pj.ganhos_valor) > 0 || Number(pj.perdas_valor) > 0) && <p className="nota">Se os ganhos e as perdas estimados se confirmarem, a lucratividade do ano muda em {brl((Number(pj.ganhos_valor) || 0) - (Number(pj.perdas_valor) || 0))}.</p>}
      </section>}
      {pj && <ItensSaldo pj={pj} meses={meses} edita={edita} aoMudar={() => { setVer((v) => v + 1); recarregar() }} />}
      {pj && anterior && <Mudancas pj={pj} anterior={anterior} edita={edita} />}
      {pj && <Anexos key={pj.id} tipo="projecao" refId={pj.id} obraId={obra.id} titulo={`Anexos da projeção ${pj.numero} (planilha de soluções, levantamentos)`} podeAnexar={podeProjetar} podeRemover={eh('diretor')} />}
      {pj && <CopiaPlano pj={pj} edita={edita} aoMudar={() => { setVer((v) => v + 1); recarregar() }} />}
      {pj && <CustoCC key={pj.id + '-' + ver} pj={pj} meses={meses} edita={edita} aoMudar={recarregar} />}
    </>
  )
}

// saldo do contrato por item e sua distribuição pelos meses em aberto; daqui sai o faturamento futuro da projeção
function ItensSaldo({ pj, meses, edita, aoMudar }) {
  const { dados, erro, recarregar } = useDados(() => todos(() => sb.from('projecao_itens').select('*, contrato_itens(codigo, descricao, unidade, servico)').eq('projecao_id', pj.id).order('item_id')), [pj.id])
  const gravar = (it, i, v) => { const p = it.pct.map(Number); p[i] = Number(String(v).replace(',', '.')) || 0
    tentar(() => q(sb.rpc('projecao_item_dist', { p_proj: pj.id, p_item: it.item_id, p_pct: p })), recarregar) }
  const aplicar = async () => (await confirmar('O faturamento dos meses ainda não realizados será substituído pelo saldo de cada item vezes o percentual do mês. O custo não muda.', { titulo: 'Recalcular o faturamento pelo saldo', ok: 'Recalcular' }))
    && tentar(() => q(sb.rpc('projecao_aplicar_saldo', { p_proj: pj.id })), aoMudar, 'Faturamento dos meses em aberto recalculado pelo saldo do contrato.')
  const gerar = () => tentar(() => q(sb.rpc('projecao_itens_gerar', { p_proj: pj.id })), recarregar, 'Itens atualizados com o saldo de hoje.')
  // o custo pode acontecer em meses diferentes do faturamento (executa num mês, mede no seguinte)
  const custoMeses = async (it) => { const atual = it.pct_custo || it.pct
    const r = await perguntar('Percentual de custo por mês · ' + (it.contrato_itens?.codigo || ''), MESES.map((m, i) => ({ k: 'm' + i, label: m + (meses[i]?.realizado ? ' (realizado)' : ''), type: 'number', def: String(Number(atual[i]) || 0) })), { msg: 'Informe em que meses o custo deste saldo acontece. Use “Igual ao faturamento” para voltar ao padrão.', ok: 'Gravar', })
    if (!r) return
    tentar(() => q(sb.rpc('projecao_item_dist_custo', { p_proj: pj.id, p_item: it.item_id, p_pct: MESES.map((_, i) => Number(String(r['m' + i]).replace(',', '.')) || 0) })), () => { recarregar(); aoMudar && aoMudar() }, 'Percentual de custo gravado. Recalcule o custo no quadro abaixo.') }
  const custoIgual = (it) => tentar(() => q(sb.rpc('projecao_item_dist_custo', { p_proj: pj.id, p_item: it.item_id, p_pct: null })), () => { recarregar(); aoMudar && aoMudar() })
  if (erro) return <Erro msg={erro} />
  if (!dados) return null
  const itens = [...dados].sort((a, b) => (a.contrato_itens?.codigo || '').localeCompare(b.contrato_itens?.codigo || '', 'pt', { numeric: true }))
  return (<section className="bloco"><div className="bloco-topo"><h3>Saldo do contrato por item e distribuição</h3>
    {edita && <><button data-grava className="sec" onClick={gerar}>Atualizar com o saldo de hoje</button>{itens.length > 0 && <button data-grava onClick={aplicar}>Recalcular o faturamento pelo saldo</button>}</>}</div>
    <p className="nota">Saldo a medir = quantidade vigente do contrato menos o que já foi medido, ao preço reajustado e com o deságio. Informe em cada mês em aberto o percentual do saldo que será medido; a soma pode ficar abaixo de 100% (o resto fica para o ano seguinte). O faturamento da projeção só muda quando você pede o recálculo.</p>
    <div className="rolagem"><table><thead><tr><th>Item</th><th>Serviço</th><th className="dir">Saldo</th><th className="dir">Valor do saldo</th>{MESES.map((m, i) => <th key={m} className="dir">{m}{meses[i]?.realizado ? ' ●' : ''}</th>)}<th className="dir">Distribuído</th></tr></thead>
      <tbody>{itens.map((it) => { const tot = soma(it.pct, (x) => x)
        return <tr key={it.item_id}><td>{it.contrato_itens?.codigo} · {it.contrato_itens?.descricao}</td><td>{it.contrato_itens?.servico}</td><td className="dir">{Number(it.saldo_qtd).toLocaleString('pt-BR')} {it.contrato_itens?.unidade}{Number(it.qtd_exec) > 0 && <><br /><small className="nota" title="Já executado e ainda não medido: entra só como faturamento, o custo já está no realizado.">{Number(it.qtd_exec).toLocaleString('pt-BR')} já executado</small></>}</td><td className="dir">{brl(it.valor)}</td>
          {it.pct.map((v, i) => <td key={i} className="dir">{edita && !meses[i]?.realizado
            ? <input data-edita type="number" min="0" max="100" step="any" style={{ width: 62 }} defaultValue={Number(v) || ''} key={it.item_id + i + v} aria-label={`% de ${it.contrato_itens?.codigo} em ${MESES[i]}`} onBlur={(e) => Number(e.target.value || 0) !== Number(v) && gravar(it, i, e.target.value)} />
            : Number(v) ? pct(v) : ''}</td>)}
          <td className={'dir ' + (tot > 100.005 ? 'neg' : '')}><b>{pct(tot)}</b>{it.pct_custo && <><br /><small className="nota">custo: {it.pct_custo.map((x, i) => (Number(x) ? `${MESES[i]} ${Number(x)}%` : null)).filter(Boolean).join(', ') || '0%'}</small></>}
            {edita && <><br /><button data-grava className="link" onClick={() => custoMeses(it)}>% de custo</button>{it.pct_custo && <> <button data-grava className="link" onClick={() => custoIgual(it)}>igual ao faturamento</button></>}</>}</td></tr> })}
        {!itens.length && <tr><td colSpan="17" className="vazio">Esta projeção não tem itens de saldo{edita ? ': use “Atualizar com o saldo de hoje”.' : ' (foi criada antes deste recurso).'}</td></tr>}
        {itens.length > 0 && <tr className="total"><td colSpan="3">Faturamento pelo saldo</td><td className="dir">{brl(soma(itens, (i) => i.valor))}</td>{MESES.map((m, i) => <td key={m} className="dir">{brl(soma(itens, (it) => it.valor * it.pct[i] / 100))}</td>)}<td /></tr>}</tbody></table></div>
  </section>)
}

// cópia editável do planejamento dentro da projeção: produção por dia, preços, recursos e serviços atualizados pelo engenheiro
function CopiaPlano({ pj, edita, aoMudar }) {
  const { servicos, ccs } = useApp()
  const [sel, setSel] = useState(null)
  const { dados, erro, recarregar } = useDados(async () => {
    const servs = await q(sb.from('projecao_servicos').select('*, projecao_recursos(*)').eq('projecao_id', pj.id).order('servico'))
    if (!servs.length) return { servs, fis: [], plano: {}, mud: [], hist: {} }
    const ids = servs.flatMap((s) => s.projecao_recursos.map((r) => r.plan_recurso_id)).filter(Boolean)
    const prod = (ano) => sb.rpc('producao_fisico', { p_obra: pj.obra_id, p_ano: ano }).then((r) => (r.data || []).map((x) => ({ ...x, ano })))   // o ano anterior entra na média dos últimos meses (projeção feita no começo do ano)
    const [fis, pr, mud, hist] = await Promise.all([Promise.all([prod(pj.ano), prod(pj.ano - 1)]).then((x) => x.flat()),
      ids.length ? sb.from('plan_recursos').select('id, preco, quantidade, coef').in('id', ids).then((r) => r.data || []) : [], q(sb.rpc('projecao_plano_mudancas', { p_proj: pj.id })),
      sb.rpc('projecao_precos_hist', { p_proj: pj.id }).then((r) => r.data || [])])   // preço praticado pela obra, pelo vínculo do recurso do plano
    return { servs, fis, plano: Object.fromEntries(pr.map((x) => [x.id, x])), mud, hist: Object.fromEntries(hist.map((x) => [x.recurso_id, x])) }
  }, [pj.id])
  if (erro) return <Erro msg={erro} />
  if (!dados) return null
  const mudou = () => { recarregar(); aoMudar && aoMudar() }
  const copiar = async () => (!dados.servs.length || await confirmar('A cópia atual é descartada e refeita a partir do planejamento aprovado (ou da projeção salva anterior, se ela já tinha ajustes).', { titulo: 'Refazer a cópia do plano', ok: 'Refazer', perigo: true }))
    && tentar(() => q(sb.rpc('projecao_copiar_plano', { p_proj: pj.id })), mudou, 'Plano copiado para a projeção. Ajuste produção, preços e recursos e recalcule o custo.')
  const upS = (s, campo, v) => tentar(() => q(sb.from('projecao_servicos').update({ [campo]: v }).eq('id', s.id)), mudou)
  const upR = (r, campo, v) => tentar(() => q(sb.from('projecao_recursos').update({ [campo]: v }).eq('id', r.id)), mudou)
  const doServ = (s) => dados.fis.filter((x) => x.servico === s.servico && String(x.unidade).toLowerCase() === String(s.unidade).toLowerCase() && Number(x.dias) > 0)
  const mediaAno = (s) => { const ls = doServ(s).filter((x) => x.ano === pj.ano); const d = soma(ls, (x) => x.dias); return d ? soma(ls, (x) => x.realizado) / d : null }
  const media = (s) => { const ls = doServ(s).sort((a, b) => b.ano * 12 + b.mes - (a.ano * 12 + a.mes)).slice(0, 3); const d = soma(ls, (x) => x.dias); return d ? soma(ls, (x) => x.realizado) / d : null }   // últimos 3 meses com produção
  const novoServ = async () => { const r = await perguntar('Incluir serviço na projeção', [{ k: 'servico', label: 'Serviço', req: true, options: servicos.filter((x) => !dados.servs.some((s) => s.servico === x.codigo)).map((x) => ({ v: x.codigo, l: `${x.codigo} · ${x.nome}` })) }, { k: 'unidade', label: 'Unidade', req: true, def: 'un' },
      { k: 'quantidade', label: 'Quantidade a executar', type: 'number', req: true }, { k: 'producao_dia', label: 'Produção por dia', type: 'number', req: true }, { k: 'faturamento', label: 'Faturamento do serviço (R$)', type: 'number', req: true }], { ok: 'Incluir' })
    r && tentar(() => q(sb.from('projecao_servicos').insert({ projecao_id: pj.id, servico: r.servico, unidade: r.unidade, quantidade: Number(r.quantidade) || 0, producao_dia: Number(r.producao_dia) || 0, faturamento: Number(r.faturamento) || 0 })), mudou) }
  const novoRec = async (s) => { const r = await perguntar('Incluir recurso em ' + s.servico, [{ k: 'descricao', label: 'Recurso (equipe, equipamento, material)', req: true }, { k: 'tipo', label: 'Tipo', req: true, def: 'equipamento', options: [['equipamento', 'Equipamento'], ['mao_de_obra', 'Mão de obra'], ['material', 'Material'], ['terceiro', 'Terceiro ou frete'], ['indireto', 'Indireto'], ['outro', 'Outro']].map(([v, l]) => ({ v, l })) },
      { k: 'cc', label: 'Centro de custo', req: true, options: ccs.map((c) => ({ v: c.codigo, l: `${c.codigo} · ${c.nome}` })) }, { k: 'base', label: 'Base', req: true, def: 'dia', options: [['dia', 'Por dia trabalhado'], ['unidade', 'Por unidade de serviço'], ['mes', 'Por mês']].map(([v, l]) => ({ v, l })) },
      { k: 'quantidade', label: 'Quantidade', type: 'number', req: true, def: '1' }, { k: 'coef', label: 'Coeficiente (h/dia, taxa por unidade)', type: 'number', req: true, def: '1' }, { k: 'preco', label: 'Preço unitário (R$)', type: 'number', req: true }, { k: 'meses', label: 'Meses (base mês)', type: 'number', def: '1' }], { ok: 'Incluir' })
    r && tentar(() => q(sb.from('projecao_recursos').insert({ projecao_servico_id: s.id, descricao: r.descricao, tipo: r.tipo, cc: r.cc, base: r.base, quantidade: Number(r.quantidade) || 0, coef: Number(r.coef) || 0, preco: Number(r.preco) || 0, meses: Number(r.meses) || 1 })), mudou) }
  const s = dados.servs.find((x) => x.id === sel)
  const numIn = (valor, gravar, rotulo, w = 90) => (edita ? <input data-edita type="number" step="any" style={{ width: w, textAlign: 'right' }} defaultValue={valor} key={rotulo + valor} aria-label={rotulo} onBlur={(e) => Number(e.target.value || 0) !== Number(valor) && gravar(Number(e.target.value || 0))} /> : num(valor))
  return (<section className="bloco"><div className="bloco-topo"><h3>Custo do saldo: cópia do planejamento para ajuste</h3>
    {edita && <><button data-grava className={dados.servs.length ? 'sec' : ''} onClick={copiar}>{dados.servs.length ? 'Refazer a cópia' : 'Copiar o planejamento para ajustar'}</button>{dados.servs.length > 0 && <button data-grava className="sec" onClick={novoServ}>+ Incluir serviço</button>}</>}</div>
    {!dados.servs.length && <p className="nota">Sem a cópia, o custo do saldo usa o planejamento aprovado como está. Com a cópia, você atualiza a produção por dia (com a média real ao lado), os preços e os recursos, inclui ou retira serviços, e o quadro de custo abaixo passa a usar esses valores. O planejamento aprovado não é alterado.</p>}
    {dados.servs.length > 0 && <>
      <table><thead><tr><th>Serviço</th><th>Un.</th><th className="dir">Quantidade do plano</th><th className="dir">Produção por dia</th><th className="dir">Média real por dia<br /><small>últimos 3 meses · ano</small></th><th className="dir">Faturamento do plano</th><th className="dir">Recursos</th><th>Na projeção</th></tr></thead>
        <tbody>{dados.servs.map((x) => { const m = media(x); return <tr key={x.id} className="clicavel" onClick={() => setSel(x.id)}><td>{x.id === sel ? '▸ ' : ''}{x.servico}{!x.plan_servico_id && <> <Selo tom="azul">incluído</Selo></>}</td><td>{x.unidade}</td><td className="dir">{num(x.quantidade)}</td>
          <td className="dir" onClick={(e) => e.stopPropagation()}>{numIn(x.producao_dia, (v) => upS(x, 'producao_dia', v), 'Produção por dia de ' + x.servico)}</td>
          <td className={'dir ' + (m != null && Number(x.producao_dia) && m < x.producao_dia * 0.9 ? 'neg' : '')}>{m == null ? '—' : <>{num(m)}<small className="nota"> · {mediaAno(x) == null ? '—' : num(mediaAno(x))}</small></>}</td><td className="dir">{brl(x.faturamento)}</td><td className="dir">{x.projecao_recursos.filter((r) => r.incluido).length}</td>
          <td onClick={(e) => e.stopPropagation()}>{edita ? <label className="linha"><input data-edita type="checkbox" checked={x.incluido} onChange={(e) => upS(x, 'incluido', e.target.checked)} aria-label={'Incluir ' + x.servico} /> {x.incluido ? 'sim' : 'retirado'}</label> : x.incluido ? 'sim' : <Selo tom="alerta">retirado</Selo>}</td></tr> })}</tbody></table>
      <p className="nota">Clique no serviço para ver e ajustar os recursos. A média real é a produção lançada dividida pelos dias com produção: nos últimos 3 meses com produção (incluindo o ano anterior, quando a projeção é feita no começo do ano) e no ano da projeção; em vermelho quando fica mais de 10% abaixo da produção por dia usada na projeção.</p>
      {s && <><div className="linha" style={{ marginTop: 10 }}><h4 style={{ margin: 0 }}>Recursos de {s.servico}</h4>{edita && <button data-grava className="sec" onClick={() => novoRec(s)}>+ Incluir recurso</button>}</div>
        <div className="rolagem"><table><thead><tr><th>Recurso</th><th>CC</th><th>Base</th><th className="dir">Quantidade</th><th className="dir">Coeficiente</th><th className="dir">Preço</th><th className="dir">Preço do plano</th><th className="dir">Última referência da obra</th><th className="dir">Média recente</th><th>Na projeção</th></tr></thead>
          <tbody>{[...s.projecao_recursos].sort((a, b) => a.cc.localeCompare(b.cc) || a.descricao.localeCompare(b.descricao)).map((r) => { const o = dados.plano[r.plan_recurso_id]
            return <tr key={r.id}><td>{r.descricao}{!r.plan_recurso_id && <> <Selo tom="azul">incluído</Selo></>}</td><td>{r.cc}</td><td>{{ dia: 'por dia', unidade: 'por unidade', mes: 'por mês' }[r.base]}</td>
              <td className="dir">{numIn(r.quantidade, (v) => upR(r, 'quantidade', v), 'Quantidade de ' + r.descricao, 70)}</td><td className="dir">{numIn(r.coef, (v) => upR(r, 'coef', v), 'Coeficiente de ' + r.descricao, 70)}</td>
              <td className="dir">{numIn(r.preco, (v) => upR(r, 'preco', v), 'Preço de ' + r.descricao)}</td><td className={'dir nota ' + (o && Number(o.preco) !== Number(r.preco) ? (Number(r.preco) > Number(o.preco) ? 'neg' : 'pos') : '')}>{o ? brl(o.preco) : '—'}</td>
              {(() => { const h = dados.hist[r.id]; return <><td className="dir nota" title={h?.origem}>{h?.ultimo != null ? <>{brl(h.ultimo)}{h.unidade ? ' /' + h.unidade : ''}{h.ultimo_em && <><br />{dataBR(h.ultimo_em)}</>}</> : '—'}</td><td className="dir nota">{h?.media != null ? brl(h.media) : '—'}</td></> })()}
              <td>{edita ? <label className="linha"><input data-edita type="checkbox" checked={r.incluido} onChange={(e) => upR(r, 'incluido', e.target.checked)} aria-label={'Incluir ' + r.descricao} /> {r.incluido ? 'sim' : 'retirado'}</label> : r.incluido ? 'sim' : 'retirado'}</td></tr> })}
            {!s.projecao_recursos.length && <tr><td colSpan="10" className="vazio">Nenhum recurso neste serviço.</td></tr>}</tbody></table></div>
        <p className="nota">Última referência e média recente são os preços praticados pela obra (última compra do insumo e média de 90 dias; medição do equipamento; folha da função; contrato do terceiro) e aparecem quando o recurso do plano está vinculado ao cadastro, no quadro de preço planejado × praticado do Fechamento. Quem preenche o preço da projeção é o engenheiro.</p></>}
      <h4 style={{ margin: '14px 0 6px' }}>O que esta projeção mudou em relação ao planejamento aprovado</h4>
      <table><thead><tr><th>Serviço</th><th>Recurso</th><th>O que mudou</th><th className="dir">No plano</th><th className="dir">Na projeção</th></tr></thead>
        <tbody>{dados.mud.map((m, i) => <tr key={i}><td>{m.servico}</td><td>{m.recurso || '—'}</td><td>{m.campo}</td><td className="dir">{m.antes == null ? '—' : isNaN(Number(m.antes)) ? m.antes : num(Number(m.antes), 4)}</td><td className="dir">{m.depois == null ? '—' : isNaN(Number(m.depois)) ? m.depois : num(Number(m.depois), 4)}</td></tr>)}
          {!dados.mud.length && <tr><td colSpan="5" className="vazio">A cópia está igual ao planejamento aprovado.</td></tr>}</tbody></table>
      <p className="nota">Depois de ajustar, use “Recalcular o custo” no quadro abaixo para levar o novo custo aos meses em aberto.</p></>}
  </section>)
}

// custo dos meses em aberto montado pelos recursos do planejamento, aberto por serviço e centro de custo
function CustoCC({ pj, meses, edita, aoMudar }) {
  const { ccs } = useApp()
  const { dados, erro } = useDados(() => q(sb.rpc('projecao_custo_cc', { p_proj: pj.id })), [pj.id, JSON.stringify(meses.map((m) => m.faturamento))])
  const aplicar = async () => (await confirmar('O custo dos meses ainda não realizados será substituído pelo calculado abaixo. O faturamento não muda.', { titulo: 'Recalcular o custo pelos recursos do plano', ok: 'Recalcular' }))
    && tentar(() => q(sb.rpc('projecao_aplicar_custo', { p_proj: pj.id })), aoMudar, 'Custo dos meses em aberto recalculado.')
  if (erro) return <Erro msg={erro} />
  if (!dados) return null
  const ms = [...new Set(dados.map((d) => d.mes))].sort((a, b) => a - b); const linhas = [...new Set(dados.map((d) => d.servico + '|' + d.cc))].sort()
  const v = (k, m) => soma(dados.filter((d) => d.servico + '|' + d.cc === k && d.mes === m), (d) => d.custo)
  return (<section className="bloco"><div className="bloco-topo"><h3>Custo projetado por serviço e centro de custo</h3>{edita && dados.length > 0 && <button data-grava onClick={aplicar}>Recalcular o custo pelos recursos do plano</button>}</div>
    <p className="nota">Calculado pela distribuição do saldo acima. Custo direto: cada recurso do planejamento aprovado na mesma proporção entre custo e faturamento do plano, aplicada ao faturamento projetado do serviço no mês. Serviço do contrato sem faturamento no plano: o custo do plano acompanha o percentual do saldo de cada mês. Indireto: o custo mensal do plano, nos meses com faturamento projetado. Administração central e impostos: taxas vigentes sobre o faturamento projetado. O custo da projeção só muda quando você pede o recálculo.</p>
    <div className="rolagem"><table><thead><tr><th>Serviço</th><th>Centro de custo</th>{ms.map((m) => <th key={m} className="dir">{MESES[m - 1]}</th>)}<th className="dir">Total</th></tr></thead>
      <tbody>{linhas.map((k) => { const [sv, cc] = k.split('|'); return <tr key={k}><td>{sv}</td><td>{cc} · {ccs.find((c) => c.codigo === cc)?.nome || ''}</td>{ms.map((m) => <td key={m} className="dir">{v(k, m) ? brl(v(k, m)) : ''}</td>)}<td className="dir"><b>{brl(soma(ms, (m) => v(k, m)))}</b></td></tr> })}
        {!linhas.length && <tr><td colSpan={ms.length + 3} className="vazio">Sem custo a calcular: distribua o saldo dos itens nos meses em aberto.</td></tr>}
        {linhas.length > 0 && <tr className="total"><td colSpan="2">Custo calculado</td>{ms.map((m) => <td key={m} className="dir">{brl(soma(dados.filter((d) => d.mes === m), (d) => d.custo))}</td>)}<td className="dir">{brl(soma(dados, (d) => d.custo))}</td></tr>}
        {linhas.length > 0 && <tr><td colSpan="2">Custo que está na projeção</td>{ms.map((m) => <td key={m} className="dir nota">{brl(meses.find((x) => x.mes === m)?.custo)}</td>)}<td /></tr>}</tbody></table></div>
  </section>)
}
