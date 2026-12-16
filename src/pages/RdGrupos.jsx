import { useState } from 'react'
import { sb, q } from '../lib/sb'
import { useDados, Erro, brl, pct, soma, mesBR } from '../lib/util'
import { useApp } from '../App'

// RD por grupo de custo (pessoal, equipamentos, combustíveis, materiais, serviços) para os serviços escolhidos; o padrão é terraplenagem + pavimentação
export default function RdGrupos({ comp }) {
  const { obra, servicos } = useApp()
  const [sel, setSel] = useState(null)
  const { dados, erro } = useDados(() => q(sb.rpc('rd_grupos', { p_obra: obra.id, p_comp: comp })), [obra.id, comp])
  if (erro) return <Erro msg={erro} />
  if (!dados) return null
  const comDados = [...new Set(dados.map((d) => d.servico))]
  const padrao = comDados.filter((s) => ['SER.TERRA', 'SER.PAV'].includes(s)); const ativos = sel || (padrao.length ? padrao : comDados.filter((s) => s !== 'C.INDIRETO'))
  const ls = dados.filter((d) => ativos.includes(d.servico)); const grupos = [...new Set(ls.map((d) => d.grupo))].sort()
  const tot = (arr) => ({ p1: soma(arr, (d) => d.projetado1), p2: soma(arr, (d) => d.projetado2), r: soma(arr, (d) => d.realizado) })
  const Lin = ({ rot, t, forte }) => { const d = t.r - t.p2; return <tr className={forte ? 'total' : ''}><td>{rot}</td><td className="dir">{brl(t.p1)}</td><td className="dir">{brl(t.p2)}</td><td className="dir"><b>{brl(t.r)}</b></td>
    <td className={'dir ' + (d > 0.005 ? 'neg' : d < -0.005 ? 'pos' : '')}>{brl(d)}</td><td className="dir">{t.p2 ? pct(d / t.p2 * 100) : '—'}</td></tr> }
  const nome = (c) => servicos.find((s) => s.codigo === c)?.nome || c
  return (<section className="bloco"><div className="bloco-topo"><h3>Por grupo de custo · {ativos.length === 2 && ativos.includes('SER.TERRA') && ativos.includes('SER.PAV') ? 'terraplenagem + pavimentação' : ativos.length + ' serviço(s)'} · {mesBR(comp)}</h3></div>
    <div className="linha" style={{ marginBottom: 8 }}>{comDados.map((s) => <label key={s} className="linha" title={nome(s)} style={{ gap: 4 }}><input type="checkbox" checked={ativos.includes(s)} onChange={(e) => setSel(e.target.checked ? [...ativos, s] : ativos.filter((x) => x !== s))} aria-label={'Incluir ' + s} />{s}</label>)}</div>
    <div className="rolagem"><table><thead><tr><th>Grupo</th><th className="dir">Projetado I</th><th className="dir">Projetado II</th><th className="dir">Realizado</th><th className="dir">Diferença</th><th className="dir">%</th></tr></thead>
      <tbody>{grupos.map((g) => <Lin key={g} rot={g} t={tot(ls.filter((d) => d.grupo === g))} />)}
        {!grupos.length && <tr><td colSpan="6" className="vazio">Sem custo planejado nem realizado nos serviços escolhidos.</td></tr>}
        {grupos.length > 0 && <Lin rot="Total dos serviços escolhidos" t={tot(ls)} forte />}</tbody></table></div>
    {ativos.length > 1 && grupos.length > 0 && <div className="rolagem" style={{ marginTop: 10 }}><table><thead><tr><th>Serviço</th><th className="dir">Projetado I</th><th className="dir">Projetado II</th><th className="dir">Realizado</th><th className="dir">Diferença</th><th className="dir">%</th></tr></thead>
      <tbody>{ativos.filter((s) => comDados.includes(s)).map((s) => <Lin key={s} rot={`${s} · ${nome(s)}`} t={tot(ls.filter((d) => d.servico === s))} />)}</tbody></table></div>}
    <p className="nota">Mesma conta do quadro principal (Projetado II = planejado na proporção da produção do mês; diferença = realizado − Projetado II), somada pelo grupo de cada centro de custo. Não inclui administração central nem impostos sobre o faturamento. Marque os serviços que quer somar.</p>
  </section>)
}
