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
    </>
  )
}
