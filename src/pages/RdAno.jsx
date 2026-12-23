import { useState } from 'react'
import { sb, q, todos } from '../lib/sb'
import { useDados, Erro, Carregando, brl, num, pct, soma, MESES, baixarCSV } from '../lib/util'
import { useApp } from '../App'
import { OrigemCustos } from '../lib/Origem'

// RD do ano: acumulado (realizado, Projetado I e II) e os 12 meses lado a lado, na árvore Serviço → grupo (GCC) → CC,
// de uma ou de várias obras somadas.
export default function RdAno({ ano, mesAte }) {
  const { obra, obras, servicos, ccs } = useApp()
  const [sel, setSel] = useState([obra.id]); const [visao, setVisao] = useState('acum'); const [fServ, setFServ] = useState(''); const [fGcc, setFGcc] = useState(''); const [abertos, setAbertos] = useState({}); const [orig, setOrig] = useState(null)
  const ids = sel.length ? sel : [obra.id]
  const { dados, erro } = useDados(() => todos(() => sb.rpc('rd_linhas', { p_obras: ids, p_ano: ano }).order('obra_id').order('mes').order('servico').order('cc')), [ids.join(','), ano])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const gccDe = (cc) => ccs.find((c) => c.codigo === cc)?.gcc || 'Sem grupo'
  const ccNome = (cc) => { const c = ccs.find((x) => x.codigo === cc); return c ? `${c.codigo} · ${c.nome}` : cc }
  const ordServ = (s) => servicos.find((x) => x.codigo === s)?.ordem ?? 99
  // mês sem nenhum custo realizado na obra não entra (obra ainda não começou ou mês futuro): evita somar projetado de mês parado
  const ativo = new Set(); for (const l of dados) if (l.servico && Number(l.realizado)) ativo.add(l.obra_id + '|' + l.mes)
  const custo = dados.filter((l) => l.servico && ativo.has(l.obra_id + '|' + l.mes) && (!fServ || l.servico === fServ) && (!fGcc || gccDe(l.cc) === fGcc))
  const ate = custo.filter((l) => l.mes <= mesAte)
  const fat = (m) => soma(dados.filter((l) => !l.servico && (m == null ? l.mes <= mesAte : l.mes === m)), (l) => l.faturamento)
  const T = (arr) => ({ r: soma(arr, (l) => l.realizado), p1: soma(arr, (l) => l.projetado1), p2: soma(arr, (l) => l.projetado2) })
  const grupo = (arr, f) => { const g = {}; for (const l of arr) (g[f(l)] ||= []).push(l); return g }
  const servs = Object.keys(grupo(custo, (l) => l.servico)).sort((a, b) => ordServ(a) - ordServ(b) || a.localeCompare(b))
  const gccs = [...new Set(dados.filter((l) => l.servico).map((l) => gccDe(l.cc)))].sort()
  const tog = (k) => setAbertos({ ...abertos, [k]: !abertos[k] })
  const cls = (d) => 'dir ' + (d > 0.005 ? 'neg' : d < -0.005 ? 'pos' : '')
  const Acum = ({ arr }) => { const t = T(arr); const d2 = t.r - t.p2, d1 = t.r - t.p1; return <>
    <td className="dir">{brl(t.r)}</td><td className="dir">{brl(t.p1)}</td><td className="dir">{brl(t.p2)}</td>
    <td className={cls(d2)}>{brl(d2)}</td><td className="dir">{t.p2 ? pct(d2 / t.p2 * 100) : '—'}</td><td className={cls(d1)}>{brl(d1)}</td><td className="dir">{t.p1 ? pct(d1 / t.p1 * 100) : '—'}</td></> }
  const Doze = ({ arr }) => <>{MESES.map((_, i) => { const v = soma(arr.filter((l) => l.mes === i + 1), (l) => l.realizado); return <td key={i} className="dir">{v ? num(v, 0) : ''}</td> })}<td className="dir"><b>{num(soma(arr, (l) => l.realizado), 0)}</b></td></>
  const Lin = visao === 'acum' ? Acum : Doze; const base = visao === 'acum' ? ate : custo
  const linhas = []
  for (const sv of servs) { const a = base.filter((l) => l.servico === sv); if (!a.length) continue
    linhas.push(<tr key={sv} className="nivel1 clicavel" onClick={() => tog(sv)}><td>{abertos[sv] ? '▾' : '▸'} {sv}</td><Lin arr={a} /></tr>)
    if (!abertos[sv]) continue
    const porG = grupo(a, (l) => gccDe(l.cc))
    for (const g of Object.keys(porG).sort()) { const kg = sv + '|' + g
      linhas.push(<tr key={kg} className="clicavel" onClick={() => tog(kg)}><td style={{ paddingLeft: 22 }}>{abertos[kg] ? '▾' : '▸'} {g}</td><Lin arr={porG[g]} /></tr>)
      if (!abertos[kg]) continue
      const porC = grupo(porG[g], (l) => l.cc)
      for (const c of Object.keys(porC).sort()) linhas.push(<tr key={kg + c} className="clicavel" title="Abrir os lançamentos de origem" onClick={() => setOrig({ titulo: `${sv} · ${ccNome(c)} · ${visao === 'acum' ? 'até ' + MESES[mesAte - 1] : 'ano'} de ${ano}`, servicos: [sv], ccs: [c], fim: `${ano}-${String(visao === 'acum' ? mesAte : 12).padStart(2, '0')}-01` })}><td style={{ paddingLeft: 44 }} className="nota">{ccNome(c)}</td><Lin arr={porC[c]} /></tr>) } }
  const tt = T(ate); const fAc = fat(null)
  // exporta a árvore inteira (serviço, grupo e centro de custo) com o acumulado e os 12 meses, respeitando os filtros
  const exportar = () => { const n2 = (v) => Math.round(Number(v) * 100) / 100; const porCC = grupo(custo, (l) => l.servico + '|' + l.cc)
    const chaves = Object.keys(porCC).sort((a, b) => ordServ(a.split('|')[0]) - ordServ(b.split('|')[0]) || a.localeCompare(b))
    const lin = (rot, arr) => { const t = T(arr.filter((l) => l.mes <= mesAte)); return [...rot, n2(t.r), n2(t.p1), n2(t.p2), n2(t.r - t.p2), n2(t.r - t.p1), ...MESES.map((_, i) => n2(soma(arr.filter((l) => l.mes === i + 1), (l) => l.realizado))), n2(soma(arr, (l) => l.realizado))] }
    baixarCSV(`rd-ano-${ano}${ids.length > 1 ? '-consolidado' : '-' + obra.codigo}.csv`,
      ['Serviço', 'Grupo', 'Centro de custo', `Realizado até ${MESES[mesAte - 1]}`, 'Projetado I', 'Projetado II', 'Real − PII', 'Real − PI', ...MESES, 'Ano'],
      [...chaves.map((k) => { const [sv, cc] = k.split('|'); return lin([sv, gccDe(cc), ccNome(cc)], porCC[k]) }), lin(['Total', '', ''], custo),
        ...(!fServ && !fGcc ? [['Faturamento', '', '', n2(fAc), '', '', '', '', ...MESES.map((_, i) => n2(fat(i + 1))), n2(soma(dados.filter((l) => !l.servico), (l) => l.faturamento))]] : [])]) }
  return (
    <section className="bloco">
      <div className="bloco-topo"><h3>RD de {ano}: acumulado e 12 meses{ids.length > 1 ? ` · ${ids.length} obras somadas` : ''}</h3>
        <div className="abas">{[['acum', `Acumulado até ${MESES[mesAte - 1]}`], ['doze', '12 meses lado a lado']].map(([k, l]) => <button key={k} className={visao === k ? 'ativa' : ''} onClick={() => setVisao(k)}>{l}</button>)}</div>
        <button className="sec" onClick={exportar}>Excel (CSV)</button></div>
      <div className="linha" style={{ flexWrap: 'wrap', gap: 10 }}>
        {obras.length > 1 && <span className="linha" style={{ flexWrap: 'wrap', gap: 8 }}><span className="nota">Obras:</span>{obras.map((o) => <label key={o.id} className="linha"><input type="checkbox" checked={ids.includes(o.id)} onChange={(e) => setSel(e.target.checked ? [...new Set([...ids, o.id])] : ids.filter((x) => x !== o.id))} /> {o.codigo}</label>)}</span>}
        <label className="linha">Serviço <select value={fServ} onChange={(e) => setFServ(e.target.value)} aria-label="Filtrar serviço"><option value="">todos</option>{servicos.map((s) => <option key={s.codigo} value={s.codigo}>{s.codigo}</option>)}</select></label>
        <label className="linha">Grupo (GCC) <select value={fGcc} onChange={(e) => setFGcc(e.target.value)} aria-label="Filtrar grupo"><option value="">todos</option>{gccs.map((g) => <option key={g}>{g}</option>)}</select></label>
      </div>
      {visao === 'acum' && !fServ && !fGcc && <div className="cartoes">
        <div className="kpi"><span>Faturamento acumulado</span><b>{brl(fAc)}</b></div><div className="kpi"><span>Custo realizado acumulado</span><b>{brl(tt.r)}</b></div>
        <div className="kpi"><span>Resultado acumulado</span><b>{brl(fAc - tt.r)}</b><small>{fAc ? pct((fAc - tt.r) / fAc * 100) : ''}</small></div>
        <div className={'kpi' + (tt.r - tt.p2 > 0.005 ? ' destaque' : '')}><span>Realizado − Projetado II</span><b>{brl(tt.r - tt.p2)}</b><small>{tt.p2 ? pct((tt.r - tt.p2) / tt.p2 * 100) : ''}</small></div></div>}
      <div className="rolagem"><table>
        <thead>{visao === 'acum'
          ? <tr><th>Serviço / grupo / centro de custo</th><th className="dir">Realizado</th><th className="dir">Projetado I</th><th className="dir">Projetado II</th><th className="dir">Real − PII</th><th className="dir">%</th><th className="dir">Real − PI</th><th className="dir">%</th></tr>
          : <tr><th>Serviço / grupo / centro de custo</th>{MESES.map((m) => <th key={m} className="dir">{m}</th>)}<th className="dir">Ano</th></tr>}</thead>
        <tbody>{linhas}
          {base.length > 0 && <tr className="total"><td>Total</td><Lin arr={base} /></tr>}
          {visao === 'doze' && !fServ && !fGcc && <tr><td>Faturamento</td>{MESES.map((_, i) => <td key={i} className="dir">{fat(i + 1) ? num(fat(i + 1), 0) : ''}</td>)}<td className="dir"><b>{num(soma(dados.filter((l) => !l.servico), (l) => l.faturamento), 0)}</b></td></tr>}
          {!base.length && <tr><td colSpan="14" className="vazio">Nenhum custo realizado em {ano} com estes filtros.</td></tr>}</tbody>
      </table></div>
      <p className="nota">Clique no serviço e no grupo para abrir até o centro de custo, e no centro de custo para ver os lançamentos de origem. Mesma regra do RD do mês: Projetado I é o plano em 30 dias; Projetado II ajusta o plano pela produção real. Só entram os meses em que a obra teve custo realizado, para não somar projetado de mês parado. Adm. central e impostos aparecem em C.INDIRETO.</p>
      {orig && <OrigemCustos titulo={orig.titulo} servicos={orig.servicos} ccs={orig.ccs} obras={ids} ini={`${ano}-01-01`} fim={orig.fim} onClose={() => setOrig(null)} />}
    </section>
  )
}

// medições de equipamentos (locação) e de subempreiteiros do mês, com os valores
export function MedicoesDoMes({ comp }) {
  const { obra } = useApp()
  const { dados, erro } = useDados(async () => {
    const [eq, tc] = await Promise.all([
      q(sb.from('equip_medicoes').select('id, status, horas, dias_obra, bruto, creditos, valor_final, documento, equipamentos(codigo, descricao, locador)').eq('obra_id', obra.id).eq('competencia', comp)),
      q(sb.from('terc_medicoes').select('id, status, bruto, retencoes, liquido, documento, terc_contratos(objeto, fornecedores(razao))').eq('obra_id', obra.id).eq('competencia', comp))])
    return { eq, tc }
  }, [obra.id, comp])
  if (erro) return <Erro msg={erro} />
  if (!dados || (!dados.eq.length && !dados.tc.length)) return null
  const st = (x) => ({ rascunho: 'rascunho', aguardando_engenheiro: 'aguardando engenheiro', aguardando_diretor: 'aguardando diretor', aprovada: 'aprovada', devolvida: 'devolvida' }[x] || x)
  return (
    <section className="bloco"><div className="bloco-topo"><h3>Medições de equipamentos e de subempreiteiros do mês</h3></div>
      <table><thead><tr><th>Tipo</th><th>Quem</th><th>O quê</th><th>Documento</th><th>Situação</th><th className="dir">Bruto</th><th className="dir">Descontos / retenções</th><th className="dir">Valor final</th></tr></thead>
        <tbody>
          {dados.eq.map((m) => <tr key={m.id}><td>Locação</td><td>{m.equipamentos?.locador || '—'}</td><td>{m.equipamentos?.codigo} · {m.equipamentos?.descricao} <small className="nota">({num(m.horas)} h, {m.dias_obra} dias)</small></td><td>{m.documento || '—'}</td><td>{st(m.status)}</td>
            <td className="dir">{brl(m.bruto)}</td><td className="dir">{brl(Number(m.bruto) + Number(m.creditos || 0) - Number(m.valor_final))}{Number(m.creditos) > 0 && <><br /><small className="nota">+ {brl(m.creditos)} de créditos</small></>}</td><td className="dir">{brl(m.valor_final)}</td></tr>)}
          {dados.tc.map((m) => <tr key={m.id}><td>Subempreiteiro</td><td>{m.terc_contratos?.fornecedores?.razao || '—'}</td><td>{m.terc_contratos?.objeto}</td><td>{m.documento || '—'}</td><td>{st(m.status)}</td>
            <td className="dir">{brl(m.bruto)}</td><td className="dir">{brl(m.retencoes)}</td><td className="dir">{brl(m.liquido)}</td></tr>)}
          <tr className="total"><td colSpan="5">Total</td><td className="dir">{brl(soma(dados.eq, (m) => m.bruto) + soma(dados.tc, (m) => m.bruto))}</td><td /><td className="dir">{brl(soma(dados.eq, (m) => m.valor_final) + soma(dados.tc, (m) => m.liquido))}</td></tr></tbody></table>
    </section>)
}
