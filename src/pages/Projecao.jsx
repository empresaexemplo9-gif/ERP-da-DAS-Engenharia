import { useState } from 'react'
import { sb, q } from '../lib/sb'
import { useDados, Erro, brl, pct, soma, Selo, MESES, dataHora, tentar, Carregando, confirmar } from '../lib/util'
import { useApp } from '../App'

export default function Projecao() {
  const { obra, eh } = useApp()
  const podeProjetar = eh('diretor', 'engenheiro')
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
    return { projs, planMes }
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
  const excluir = async () => (await confirmar('Este rascunho de projeção será descartado.', { titulo: 'Descartar rascunho', ok: 'Descartar', perigo: true })) && tentar(() => q(sb.from('projecoes').delete().eq('id', pj.id)), () => { setSel(null); recarregar() })
  const linhaAcum = (ms, f) => { let a = 0; return ms.map((m) => (a += Number(f(m)))) }
  const tp = dados.planMes ? totais(dados.planMes) : null

  return (
    <>
      <section className="bloco">
        <div className="bloco-topo"><h3>Histórico de projeções de {obra.codigo}</h3>
          <label className="linha">Ano <input type="number" value={ano} onChange={(e) => { setAno(Number(e.target.value)); setSel(null) }} style={{ width: 90 }} /></label>
          {podeProjetar && <button onClick={nova}>+ Nova projeção</button>}</div>
        <p className="nota">A projeção não substitui o planejamento, que continua fixo. Meses fechados entram com o realizado do fechamento; os demais são preenchidos pelo engenheiro.</p>
        <table><thead><tr><th>Versão</th><th>Data</th><th className="dir">Faturamento final</th><th className="dir">Custo final</th><th className="dir">Lucratividade</th><th className="dir">%</th><th className="dir">Diferença p/ anterior</th><th /></tr></thead><tbody>
          {tp && <tr><td>Planejamento inicial</td><td>—</td><td className="dir">{brl(tp.f)}</td><td className="dir">{brl(tp.c)}</td><td className="dir">{brl(tp.l)}</td><td className="dir">{pct(tp.p)}</td><td /><td /></tr>}
          {dados.projs.map((p, i) => { const t = totais(p.projecao_meses); const ant = i ? totais(dados.projs[i - 1].projecao_meses) : tp
            return <tr key={p.id} className="clicavel" onClick={() => setSel(p.id)}><td>{p.id === pj?.id ? '▸ ' : ''}Projeção {p.numero} {p.status === 'rascunho' ? <Selo tom="alerta">rascunho</Selo> : <Selo tom="ok">salva</Selo>}</td>
              <td>{dataHora(p.salvo_em || p.criado_em)}</td><td className="dir">{brl(t.f)}</td><td className="dir">{brl(t.c)}</td><td className="dir">{brl(t.l)}</td><td className="dir">{pct(t.p)}</td>
              <td className={'dir ' + (ant && t.l - ant.l < 0 ? 'neg' : 'pos')}>{ant ? brl(t.l - ant.l) : '—'}</td><td className="acoes">Abrir</td></tr> })}
          {!dados.projs.length && <tr><td colSpan="8" className="vazio">Nenhuma projeção em {ano}.</td></tr>}
        </tbody></table>
      </section>

      {pj && <section className="bloco">
        <div className="bloco-topo"><h3>Projeção {pj.numero} · {pj.criado_por}</h3>
          {edita && <><button onClick={salvar}>Salvar projeção (congela)</button><button className="link perigo" onClick={excluir}>Descartar rascunho</button></>}</div>
        <div className="rolagem"><table>
          <thead><tr><th />{MESES.map((m, i) => <th key={m} className="dir">{m} {meses[i]?.realizado ? <Selo tom="ok">real</Selo> : ''}</th>)}<th className="dir">Ano</th></tr></thead>
          <tbody>
            {[['custo', 'Custo'], ['faturamento', 'Faturamento']].map(([k, l]) => <tr key={k}><td>{l}</td>
              {meses.map((m) => <td key={m.mes} className="dir">{edita && !m.realizado
                ? <input type="number" step="any" style={{ minWidth: 84 }} defaultValue={m[k]} key={pj.id + k + m.mes + m[k]} aria-label={`${l} ${MESES[m.mes - 1]}`} onBlur={(e) => Number(e.target.value || 0) !== Number(m[k]) && gravarMes(m.mes, k, e.target.value)} />
                : brl(m[k])}</td>)}
              <td className="dir"><b>{brl(soma(meses, (m) => m[k]))}</b></td></tr>)}
            <tr className="total"><td>Lucratividade</td>{meses.map((m) => <td key={m.mes} className={'dir ' + (m.faturamento - m.custo < 0 ? 'neg' : '')}>{brl(m.faturamento - m.custo)}</td>)}<td className="dir">{brl(totais(meses).l)}</td></tr>
            <tr><td>Lucratividade acumulada</td>{linhaAcum(meses, (m) => m.faturamento - m.custo).map((v, i) => <td key={i} className="dir">{brl(v)}</td>)}<td className="dir">{pct(totais(meses).p)}</td></tr>
            {dados.planMes && <tr><td>Planejado: lucratividade</td>{dados.planMes.map((m, i) => <td key={i} className="dir nota">{brl(m.faturamento - m.custo)}</td>)}<td className="dir nota">{brl(tp.l)}</td></tr>}
            {anterior && <tr><td>Mudou em relação à projeção {anterior.numero}</td>{meses.map((m) => { const a = anterior.projecao_meses.find((x) => x.mes === m.mes); const d = a ? (m.faturamento - m.custo) - (a.faturamento - a.custo) : 0
              return <td key={m.mes} className={'dir ' + (d < -0.005 ? 'neg' : d > 0.005 ? 'pos' : 'nota')}>{Math.abs(d) > 0.005 ? brl(d) : '='}</td> })}<td /></tr>}
          </tbody>
        </table></div>
        <div className="form" style={{ marginTop: 12 }}>
          {[['consideracoes', 'Considerações (premissas desta versão)'], ['ganhos', 'Possíveis ganhos'], ['perdas', 'Possíveis perdas']].map(([k, l]) => <label key={k}><span>{l}</span>
            <textarea disabled={!edita} defaultValue={pj[k] || ''} key={pj.id + k} onBlur={(e) => e.target.value !== (pj[k] || '') && gravarTxt(k, e.target.value)} /></label>)}
        </div>
      </section>}
      {pj && <ItensSaldo pj={pj} meses={meses} edita={edita} aoMudar={recarregar} />}
      {pj && <CustoCC pj={pj} meses={meses} edita={edita} aoMudar={recarregar} />}
    </>
  )
}

// saldo do contrato por item e sua distribuição pelos meses em aberto; daqui sai o faturamento futuro da projeção
function ItensSaldo({ pj, meses, edita, aoMudar }) {
  const { dados, erro, recarregar } = useDados(() => q(sb.from('projecao_itens').select('*, contrato_itens(codigo, descricao, unidade, servico)').eq('projecao_id', pj.id)), [pj.id])
  const gravar = (it, i, v) => { const p = it.pct.map(Number); p[i] = Number(String(v).replace(',', '.')) || 0
    tentar(() => q(sb.rpc('projecao_item_dist', { p_proj: pj.id, p_item: it.item_id, p_pct: p })), recarregar) }
  const aplicar = async () => (await confirmar('O faturamento dos meses ainda não realizados será substituído pelo saldo de cada item vezes o percentual do mês. O custo não muda.', { titulo: 'Recalcular o faturamento pelo saldo', ok: 'Recalcular' }))
    && tentar(() => q(sb.rpc('projecao_aplicar_saldo', { p_proj: pj.id })), aoMudar, 'Faturamento dos meses em aberto recalculado pelo saldo do contrato.')
  const gerar = () => tentar(() => q(sb.rpc('projecao_itens_gerar', { p_proj: pj.id })), recarregar, 'Itens atualizados com o saldo de hoje.')
  if (erro) return <Erro msg={erro} />
  if (!dados) return null
  const itens = [...dados].sort((a, b) => (a.contrato_itens?.codigo || '').localeCompare(b.contrato_itens?.codigo || '', 'pt', { numeric: true }))
  return (<section className="bloco"><div className="bloco-topo"><h3>Saldo do contrato por item e distribuição</h3>
    {edita && <><button className="sec" onClick={gerar}>Atualizar com o saldo de hoje</button>{itens.length > 0 && <button onClick={aplicar}>Recalcular o faturamento pelo saldo</button>}</>}</div>
    <p className="nota">Saldo a medir = quantidade vigente do contrato menos o que já foi medido, ao preço reajustado e com o deságio. Informe em cada mês em aberto o percentual do saldo que será medido; a soma pode ficar abaixo de 100% (o resto fica para o ano seguinte). O faturamento da projeção só muda quando você pede o recálculo.</p>
    <div className="rolagem"><table><thead><tr><th>Item</th><th>Serviço</th><th className="dir">Saldo</th><th className="dir">Valor do saldo</th>{MESES.map((m, i) => <th key={m} className="dir">{m}{meses[i]?.realizado ? ' ●' : ''}</th>)}<th className="dir">Distribuído</th></tr></thead>
      <tbody>{itens.map((it) => { const tot = soma(it.pct, (x) => x)
        return <tr key={it.item_id}><td>{it.contrato_itens?.codigo} · {it.contrato_itens?.descricao}</td><td>{it.contrato_itens?.servico}</td><td className="dir">{Number(it.saldo_qtd).toLocaleString('pt-BR')} {it.contrato_itens?.unidade}{Number(it.qtd_exec) > 0 && <><br /><small className="nota" title="Já executado e ainda não medido: entra só como faturamento, o custo já está no realizado.">{Number(it.qtd_exec).toLocaleString('pt-BR')} já executado</small></>}</td><td className="dir">{brl(it.valor)}</td>
          {it.pct.map((v, i) => <td key={i} className="dir">{edita && !meses[i]?.realizado
            ? <input type="number" min="0" max="100" step="any" style={{ width: 62 }} defaultValue={Number(v) || ''} key={it.item_id + i + v} aria-label={`% de ${it.contrato_itens?.codigo} em ${MESES[i]}`} onBlur={(e) => Number(e.target.value || 0) !== Number(v) && gravar(it, i, e.target.value)} />
            : Number(v) ? pct(v) : ''}</td>)}
          <td className={'dir ' + (tot > 100.005 ? 'neg' : '')}><b>{pct(tot)}</b></td></tr> })}
        {!itens.length && <tr><td colSpan="17" className="vazio">Esta projeção não tem itens de saldo{edita ? ': use “Atualizar com o saldo de hoje”.' : ' (foi criada antes deste recurso).'}</td></tr>}
        {itens.length > 0 && <tr className="total"><td colSpan="3">Faturamento pelo saldo</td><td className="dir">{brl(soma(itens, (i) => i.valor))}</td>{MESES.map((m, i) => <td key={m} className="dir">{brl(soma(itens, (it) => it.valor * it.pct[i] / 100))}</td>)}<td /></tr>}</tbody></table></div>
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
  return (<section className="bloco"><div className="bloco-topo"><h3>Custo projetado por serviço e centro de custo</h3>{edita && dados.length > 0 && <button onClick={aplicar}>Recalcular o custo pelos recursos do plano</button>}</div>
    <p className="nota">Calculado pela distribuição do saldo acima. Custo direto: cada recurso do planejamento aprovado na mesma proporção entre custo e faturamento do plano, aplicada ao faturamento projetado do serviço no mês. Indireto: o custo mensal do plano, nos meses com faturamento projetado. Administração central e impostos: taxas vigentes sobre o faturamento projetado. O custo da projeção só muda quando você pede o recálculo.</p>
    <div className="rolagem"><table><thead><tr><th>Serviço</th><th>Centro de custo</th>{ms.map((m) => <th key={m} className="dir">{MESES[m - 1]}</th>)}<th className="dir">Total</th></tr></thead>
      <tbody>{linhas.map((k) => { const [sv, cc] = k.split('|'); return <tr key={k}><td>{sv}</td><td>{cc} · {ccs.find((c) => c.codigo === cc)?.nome || ''}</td>{ms.map((m) => <td key={m} className="dir">{v(k, m) ? brl(v(k, m)) : ''}</td>)}<td className="dir"><b>{brl(soma(ms, (m) => v(k, m)))}</b></td></tr> })}
        {!linhas.length && <tr><td colSpan={ms.length + 3} className="vazio">Sem custo a calcular: distribua o saldo dos itens nos meses em aberto.</td></tr>}
        {linhas.length > 0 && <tr className="total"><td colSpan="2">Custo calculado</td>{ms.map((m) => <td key={m} className="dir">{brl(soma(dados.filter((d) => d.mes === m), (d) => d.custo))}</td>)}<td className="dir">{brl(soma(dados, (d) => d.custo))}</td></tr>}
        {linhas.length > 0 && <tr><td colSpan="2">Custo que está na projeção</td>{ms.map((m) => <td key={m} className="dir nota">{brl(meses.find((x) => x.mes === m)?.custo)}</td>)}<td /></tr>}</tbody></table></div>
  </section>)
}
