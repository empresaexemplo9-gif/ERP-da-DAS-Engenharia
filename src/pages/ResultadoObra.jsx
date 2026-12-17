import { useState } from 'react'
import { sb, q } from '../lib/sb'
import { useDados, Erro, Carregando, brl, num, pct, MESES, soma } from '../lib/util'
import { useApp } from '../App'
import { OrigemCustos } from '../lib/Origem'

// Painel executivo: resultado da obra planejado × realizado por mês e acumulado, medido × faturado × recebido e prazo médio de recebimento
export default function ResultadoObra() {
  const { obra } = useApp()
  const [ano, setAno] = useState(new Date().getFullYear()); const [orig, setOrig] = useState(null)
  const { dados, erro } = useDados(async () => {
    const [meses, prazos] = await Promise.all([q(sb.rpc('obra_resultado', { p_obra: obra.id, p_ano: ano })), q(sb.rpc('prazo_recebimento'))])
    return { meses, prazos, prazo: prazos.find((p) => p.obra_id === obra.id) }
  }, [obra.id, ano])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const ms = dados.meses.map((m) => ({ ...m, plan_res: m.plan_fat - m.plan_custo, custo_total: Number(m.custo) + Number(m.impostos) + Number(m.adm_central) }))
  const linhas = [['Faturamento planejado', 'plan_fat'], ['Faturamento realizado (medição)', 'fat', true], ['Custo planejado', 'plan_custo'], ['Custo realizado (com impostos e adm. central)', 'custo_total', true],
    ['Resultado planejado', 'plan_res'], ['Resultado realizado', 'resultado', true], ['NF emitida (líquida de retenções)', 'faturado'], ['Recebido', 'recebido']]
  const tot = (k) => soma(ms, (m) => m[k]); const p = dados.prazo
  const max = Math.max(1, ...ms.map((m) => Math.max(m.fat, m.custo_total, m.plan_fat, m.plan_custo)))
  return (
    <section className="bloco">
      <div className="bloco-topo"><h3>Resultado da obra · planejado × realizado</h3>
        <label className="linha">Ano <input type="number" style={{ width: 92 }} value={ano} onChange={(e) => e.target.value && setAno(Number(e.target.value))} aria-label="Ano do resultado" /></label></div>
      <div className="cartoes">
        <div className="kpi"><span>Faturamento no ano</span><b>{brl(tot('fat'))}</b><small>planejado {brl(tot('plan_fat'))}</small></div>
        <div className="kpi"><span>Custo no ano</span><b>{brl(tot('custo_total'))}</b><small>planejado {brl(tot('plan_custo'))}</small></div>
        <div className={'kpi' + (tot('resultado') < 0 ? ' destaque' : '')}><span>Resultado no ano</span><b>{brl(tot('resultado'))}</b><small>{tot('fat') ? pct(100 * tot('resultado') / tot('fat')) + ' do faturamento' : 'sem faturamento'}</small></div>
        <div className="kpi"><span>Faturado × recebido</span><b>{brl(tot('recebido'))}</b><small>de {brl(tot('faturado'))} em NF no ano</small></div>
        <div className={'kpi' + (p && Number(p.vencido) > 0 ? ' destaque' : '')}><span>Prazo médio de recebimento</span><b>{p?.prazo_medio != null ? num(p.prazo_medio, 1) + ' dias' : '—'}</b>
          <small>{p ? `contrato: ${p.prazo_contrato} dias · em aberto ${brl(p.em_aberto)}${Number(p.vencido) > 0 ? ' · vencido ' + brl(p.vencido) : ''}` : 'nenhuma NF de medição ainda'}</small></div>
      </div>
      <div className="grafico-res" role="img" aria-label="Faturamento e custo realizados por mês">
        {ms.map((m) => <div key={m.mes} title={`${MESES[m.mes - 1]}: faturamento ${brl(m.fat)} · custo ${brl(m.custo_total)}`}>
          <span><i className="fat" style={{ height: `${100 * m.fat / max}%` }} /><i className="custo" style={{ height: `${100 * m.custo_total / max}%` }} /></span><small>{MESES[m.mes - 1]}{m.fechado ? ' ●' : ''}</small></div>)}
      </div>
      <p className="nota"><i className="leg fat" /> faturamento realizado <i className="leg custo" /> custo realizado · ● mês fechado no RD</p>
      <div className="rolagem"><table>
        <thead><tr><th>R$</th>{MESES.map((m) => <th key={m} className="dir">{m}</th>)}<th className="dir">Ano</th></tr></thead>
        <tbody>{linhas.map(([rot, k, forte]) => <tr key={k} className={k === 'resultado' ? 'total' : ''}><td style={{ whiteSpace: 'nowrap' }}>{forte ? <b>{rot}</b> : rot}</td>
          {ms.map((m) => <td key={m.mes} className={'dir' + (k === 'custo_total' && Number(m.custo) ? ' clicavel' : '')} title={k === 'custo_total' && Number(m.custo) ? 'Abrir os lançamentos de origem' : undefined} onClick={() => k === 'custo_total' && Number(m.custo) && setOrig({ titulo: `Custo lançado · ${MESES[m.mes - 1]} de ${ano}`, mes: `${ano}-${String(m.mes).padStart(2, '0')}-01` })}
            style={k.endsWith('res') || k === 'resultado' ? { color: m[k] < 0 ? 'var(--ruim)' : undefined } : undefined}>{Number(m[k]) ? num(m[k], 0) : ''}</td>)}<td className="dir"><b>{num(tot(k), 0)}</b></td></tr>)}
          <tr><td>Margem planejada</td>{ms.map((m) => <td key={m.mes} className="dir nota">{Number(m.plan_fat) ? pct(100 * m.plan_res / m.plan_fat) : ''}</td>)}<td className="dir nota">{tot('plan_fat') ? pct(100 * tot('plan_res') / tot('plan_fat')) : ''}</td></tr>
          <tr><td><b>Margem realizada</b></td>{ms.map((m) => <td key={m.mes} className="dir" style={{ color: m.resultado < 0 ? 'var(--ruim)' : undefined }}>{Number(m.fat) ? pct(100 * m.resultado / m.fat) : ''}</td>)}<td className="dir"><b>{tot('fat') ? pct(100 * tot('resultado') / tot('fat')) : ''}</b></td></tr>
          <tr className="nivel1"><td colSpan={14}>Acumulado no ano</td></tr>
          {[['Faturamento planejado', 'plan_fat'], ['Faturamento realizado', 'fat'], ['Custo planejado', 'plan_custo'], ['Custo realizado', 'custo_total'], ['Resultado planejado', 'plan_res'], ['Resultado realizado', 'resultado']].map(([rot, k]) => <tr key={'ac' + k}><td>{rot}</td>
            {ms.map((m, i) => { const a = soma(ms.slice(0, i + 1), (x) => x[k]); return <td key={m.mes} className={'dir' + (k.startsWith('plan') ? ' nota' : '')} style={{ color: (k === 'resultado' || k === 'plan_res') && a < 0 ? 'var(--ruim)' : undefined }}>{a ? num(a, 0) : ''}</td> })}<td /></tr>)}
          <tr><td>Margem acumulada planejada</td>{ms.map((m, i) => { const f = soma(ms.slice(0, i + 1), (x) => x.plan_fat), r = soma(ms.slice(0, i + 1), (x) => x.plan_res); return <td key={m.mes} className="dir nota">{f ? pct(100 * r / f) : ''}</td> })}<td /></tr>
          <tr><td>Margem acumulada realizada</td>{ms.map((m, i) => { const f = soma(ms.slice(0, i + 1), (x) => x.fat), r = soma(ms.slice(0, i + 1), (x) => x.resultado); return <td key={m.mes} className="dir" style={{ color: r < 0 ? 'var(--ruim)' : undefined }}>{f ? pct(100 * r / f) : ''}</td> })}<td /></tr></tbody>
      </table></div>
      <p className="nota">Planejado: versão aprovada do planejamento do ano (distribuição mensal). Realizado: o mesmo cálculo do RD (faturamento pela medição do mês; custo lançado mais impostos e administração central). NF e recebido entram no mês da nota e no mês do recebimento. Clique no custo realizado de um mês para ver os lançamentos de origem (impostos e administração central são calculados sobre o faturamento).</p>
      {orig && <OrigemCustos titulo={orig.titulo} obras={[obra.id]} ini={orig.mes} fim={orig.mes} onClose={() => setOrig(null)} />}
      {dados.prazos.length > 0 && (() => { const g = {}
        for (const x of dados.prazos) { const k = x.cliente || '(sem cliente)'; const c = (g[k] = g[k] || { n: 0, v: 0, dias: 0, ab: 0, ve: 0, obras: [] }); c.n += Number(x.recebidos); c.v += Number(x.valor_recebido); c.dias += Number(x.prazo_medio || 0) * Number(x.valor_recebido); c.ab += Number(x.em_aberto); c.ve += Number(x.vencido); c.obras.push(x) }
        return <><h4>Prazo médio de recebimento por cliente e obra</h4>
          <table><thead><tr><th>Cliente / obra</th><th className="dir">NFs recebidas</th><th className="dir">Valor recebido</th><th className="dir">Prazo médio (dias)</th><th className="dir">Prazo do contrato</th><th className="dir">Em aberto</th><th className="dir">Vencido</th></tr></thead>
            <tbody>{Object.entries(g).flatMap(([cli, c]) => [
              <tr key={cli} className="total"><td>{cli}</td><td className="dir">{c.n}</td><td className="dir">{brl(c.v)}</td><td className="dir">{c.v ? num(c.dias / c.v, 1) : '—'}</td><td /><td className="dir">{brl(c.ab)}</td><td className="dir" style={{ color: c.ve > 0 ? 'var(--ruim)' : undefined }}>{brl(c.ve)}</td></tr>,
              ...c.obras.map((x) => <tr key={cli + x.obra_id}><td style={{ paddingLeft: 24 }}>{x.obra}</td><td className="dir">{x.recebidos}</td><td className="dir">{brl(x.valor_recebido)}</td><td className="dir">{x.prazo_medio != null ? num(x.prazo_medio, 1) : '—'}</td><td className="dir">{x.prazo_contrato}</td><td className="dir">{brl(x.em_aberto)}</td><td className="dir">{brl(x.vencido)}</td></tr>)])}</tbody></table>
          <p className="nota">Mostra as obras a que você tem acesso. O prazo do cliente é a média ponderada pelo valor recebido.</p></> })()}
    </section>
  )
}
