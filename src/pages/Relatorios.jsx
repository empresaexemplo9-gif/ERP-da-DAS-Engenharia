import { useState } from 'react'
import { sb, q, todos } from '../lib/sb'
import { Crud } from '../lib/Crud'
import { useDados, Erro, Carregando, Selo, Modal, num, brl, pct, dataBR, mesBR, hojeISO, fimDoMes, soma, avisar, perguntar, confirmar, tentar } from '../lib/util'
import { useApp } from '../App'
import { tabelasParaExcel } from '../lib/xlsx'
import Apresentacao from './RelApresentacao'
import { abasDe, abaValida, telaLigada } from '../lib/ferramentas'

export const SIT_PROD = { concluido: ['Concluído', 'ok'], no_prazo: ['No prazo', 'ok'], atrasado: ['Termina depois do previsto', 'ruim'], sem_producao: ['Sem produção no período', 'alerta'],
  sem_prazo: ['Sem término previsto no cadastro', ''], sem_projeto: ['Sem quantidade de projeto', ''] }
const COND = { trabalhado: 'Dia trabalhado', parcial: 'Dia parcial', impraticavel: 'Dia impraticável', folga: 'Folga' }
const FONTE = { entrada: 'Entradas de material (tickets)', aplicacao: 'Cargas aplicadas na pista (fichas de aplicação)', viagem: 'Viagens (fichas de viagens)' }
export const PEND = [['cargas_fora', 'Cargas ou trechos fora da espessura', 'fichas'], ['taxas_fora', 'Trechos com taxa de ligante fora da tolerância', 'fichas'], ['ensaios_fora', 'Ensaios fora do limite', null], ['consumo_acima', 'Equipamentos com consumo acima do padrão', 'equipamentos'],
  ['fichas_abertas', 'Fichas do apontador sem conferir', 'fichas'], ['producao_sem_conferir', 'Lançamentos de produção sem conferir', 'producao'],
  ['estoque_negativo', 'Materiais com saldo negativo', 'estoque'], ['dias_sem_diario', 'Dias sem diário de obra', 'resumo']]
export const addDias = (iso, n) => { const d = new Date(iso + 'T12:00:00Z'); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10) }
// avanço por estacas: um só matiz, do claro ao escuro (0 a 100%)
const AZUL = ['#cce3fd', '#9dc8f7', '#6aabf1', '#338ced', '#1b64be']
export const corAvanco = (p) => (p == null ? null : AZUL[p >= 99.95 ? 4 : p >= 75 ? 3 : p >= 50 ? 2 : p >= 25 ? 1 : 0])
export const etapaDe = (cels, servs) => { const feitos = servs.filter((s) => (cels[s.servico]?.pct || 0) >= 99.95); const and = servs.filter((s) => { const p = cels[s.servico]?.pct || 0; return p > 0 && p < 99.95 })
  if (!feitos.length && !and.length) return 'Não iniciado'
  return [feitos.length ? feitos[feitos.length - 1].nome + ' concluída' : '', and.length ? and.map((s) => `${s.nome} em andamento (${num(cels[s.servico].pct, 0)}%)`).join(', ') : ''].filter(Boolean).join(' · ') }
// todos os grupos da obra entram, também os que ainda não têm produção
export const gruposDe = (linhas, obra, n) => { const g = new Map(); const sv = new Map(); const a0 = Number(obra?.estaca_ini), b0 = Number(obra?.estaca_fim), tam = Number(n) > 0 ? Number(n) : 25
  if (obra?.estaca_ini != null && obra?.estaca_fim != null && b0 > a0 && (b0 - a0) / tam <= 600) for (let a = a0; a < b0; a += tam) g.set(a + '|' + Math.min(a + tam, b0), { ini: a, fim: Math.min(a + tam, b0), c: {} })
  for (const l of linhas) { const k = Number(l.g_ini) + '|' + Number(l.g_fim); if (!g.has(k)) g.set(k, { ini: Number(l.g_ini), fim: Number(l.g_fim), c: {} }); g.get(k).c[l.servico] = { ...l, pct: Number(l.pct) }
    if (!sv.has(l.servico)) sv.set(l.servico, { servico: l.servico, nome: l.nome || l.servico, ordem: l.ordem }) }
  return { grupos: [...g.values()].sort((a, b) => a.ini - b.ini), servs: [...sv.values()].sort((a, b) => a.ordem - b.ordem || a.servico.localeCompare(b.servico)) } }

// dica que acompanha o ponteiro: o mesmo conteúdo também responde ao foco do teclado
function useDica() {
  const [t, setT] = useState(null)
  const liga = (linhas) => ({ tabIndex: 0, onMouseEnter: (e) => setT({ x: e.clientX, y: e.clientY, linhas }), onMouseMove: (e) => setT({ x: e.clientX, y: e.clientY, linhas }), onMouseLeave: () => setT(null),
    onFocus: (e) => { const r = e.currentTarget.getBoundingClientRect(); setT({ x: r.left + r.width / 2, y: r.bottom - 12, linhas }) }, onBlur: () => setT(null) })
  const el = t && <div className="rel-dica" role="tooltip" style={{ left: Math.max(8, Math.min(t.x + 14, window.innerWidth - 280)), top: Math.min(t.y + 16, window.innerHeight - 30 - t.linhas.length * 19) }}>
    {t.linhas.filter(Boolean).map((l, i) => (i === 0 ? <b key={i}>{l}</b> : <span key={i}>{l}</span>))}</div>
  return [liga, el]
}
export function Medidor({ v, total }) { const p = total > 0 ? Math.max(0, Math.min(100, v / total * 100)) : 0; return <span className="rel-medidor" role="img" aria-label={`${num(p, 0)}% do projeto`}><i style={{ width: p + '%' }} /></span> }

function Barras7({ dias, mapa, un, diario, liga }) {
  const vals = dias.map((d) => Number(mapa[d]) || 0); const max = Math.max(...vals, 0)
  return <span className="rel-b7">{dias.map((d, i) => <span key={d} className="col" {...liga([dataBR(d), vals[i] ? `${num(vals[i])} ${un || ''}` : 'Sem produção', diario[d] ? COND[diario[d]] : 'Sem diário de obra'])}>
    <i style={{ height: max && vals[i] > 0 ? Math.max(8, vals[i] / max * 100) + '%' : 0 }} /><em className={diario[d] === 'impraticavel' || diario[d] === 'folga' ? 'x' : ''} /></span>)}</span>
}

export default function Relatorios() {
  const { obra, servicos, eh, regra } = useApp()
  const hoje = hojeISO()
  const [ini, setIni] = useState(hoje.slice(0, 8) + '01'); const [fim, setFim] = useState(hoje)
  const [serv, setServ] = useState(''); const [trecho, setTrecho] = useState(''); const abas = abasDe('relatorios'); const [abaEsc, setAba] = useState('producao'); const aba = abaValida(abas, abaEsc)
  const [apres, setApres] = useState(false); const [envio, setEnvio] = useState(false); const [n, setN] = useState(0)
  const [liga, dica] = useDica()
  const ok = ini && fim && ini <= fim
  const P = { p_obra: obra.id, p_ini: ini, p_fim: fim }
  const { dados: trechos } = useDados(() => q(sb.from('obra_trechos').select('id, nome, estaca_ini, estaca_fim, km_ini, km_fim').eq('obra_id', obra.id).eq('ativo', true).order('estaca_ini')).catch(() => []), [obra.id])
  const { dados: painel, erro: e0 } = useDados(() => (ok ? q(sb.rpc('rel_painel', P)) : null), [obra.id, ini, fim, n])
  const { dados: prod, erro: e1 } = useDados(async () => { if (!ok) return null
    const d7 = addDias(fim, -6)
    const [linhas, dias, diario, custo] = await Promise.all([q(sb.rpc('rel_producao', { ...P, p_servico: serv || null, p_trecho: trecho || null })),
      q(sb.rpc('rel_producao_dias', { p_obra: obra.id, p_ini: d7, p_fim: fim, p_servico: serv || null, p_trecho: trecho || null })),
      q(sb.from('obra_diario').select('data, condicao').eq('obra_id', obra.id).gte('data', d7).lte('data', fim)), q(sb.rpc('rel_custo_servico', P)).catch(() => [])])
    return { linhas, dias, diario: Object.fromEntries(diario.map((d) => [d.data, d.condicao])), custo, d7: Array.from({ length: 7 }, (_, i) => addDias(d7, i)) } }, [obra.id, ini, fim, serv, trecho, n])
  const { dados: eq, erro: e2 } = useDados(async () => { if (!ok || (aba !== 'equip' && !apres)) return null
    const [e, c] = await Promise.all([q(sb.rpc('rel_equipamentos', { ...P, p_servico: serv || null })), q(sb.rpc('rel_caminhoes', P))]); return { e, c } }, [obra.id, ini, fim, serv, aba === 'equip' || apres])
  const mes = (fim || hoje).slice(0, 7)
  const { dados: fech, erro: e3 } = useDados(() => (ok && aba === 'fechamento' ? q(sb.rpc('rel_fechamento_servico', { p_obra: obra.id, p_mes: mes + '-01' })) : null), [obra.id, mes, aba === 'fechamento'])
  const { dados: av, erro: e4 } = useDados(() => (ok && (aba === 'avanco' || apres) ? todos(() => sb.rpc('rel_avanco_estacas', { p_obra: obra.id, p_ate: fim, p_servico: serv || null }).order('g_ini').order('ordem').order('servico')) : null), [obra.id, fim, serv, aba === 'avanco' || apres])
  const erro = e0 || e1 || e2 || e3 || e4
  const nomeServ = (c) => servicos.find((s) => s.codigo === c)?.nome || c
  const tr = (trechos || []).find((t) => t.id === trecho)
  const periodoTxt = `${dataBR(ini)} a ${dataBR(fim)}`
  const filtrosTxt = [serv && nomeServ(serv), tr && tr.nome].filter(Boolean).join(' · ')
  const atalho = (a, b) => { setIni(a); setFim(b) }
  const mesAnt = () => { const d = new Date(hoje.slice(0, 7) + '-01T12:00:00Z'); d.setUTCMonth(d.getUTCMonth() - 1); const m = d.toISOString().slice(0, 7); atalho(m + '-01', fimDoMes(m + '-01')) }
  const exportar = () => { if (!tabelasParaExcel(document.querySelector('.rel-corpo'), `relatorio_${obra.codigo}_${aba}_${ini}_a_${fim}`)) avisar('Não há tabela com dados nesta aba para exportar.', 'alerta') }
  const D = painel?.dias; const F = painel?.frota; const trab = D ? D.trabalhados + D.parciais : 0

  return (
    <>
      <section className="bloco rel-filtros">
        <div className="linha">
          <label>De <input type="date" value={ini} onChange={(e) => setIni(e.target.value)} aria-label="Início do período" /></label>
          <label>até <input type="date" value={fim} onChange={(e) => setFim(e.target.value)} aria-label="Fim do período" /></label>
          <span className="abas pequenas" role="group" aria-label="Atalhos de período">
            <button className={ini === hoje && fim === hoje ? 'ativo' : ''} onClick={() => atalho(hoje, hoje)}>Hoje</button>
            <button className={ini === addDias(hoje, -6) && fim === hoje ? 'ativo' : ''} onClick={() => atalho(addDias(hoje, -6), hoje)}>7 dias</button>
            <button className={ini === hoje.slice(0, 8) + '01' && fim === hoje ? 'ativo' : ''} onClick={() => atalho(hoje.slice(0, 8) + '01', hoje)}>Mês</button>
            <button onClick={mesAnt}>Mês anterior</button>
            <button onClick={() => atalho(obra.data_inicio || hoje.slice(0, 4) + '-01-01', hoje)}>Desde o início</button></span>
          <select value={serv} onChange={(e) => setServ(e.target.value)} aria-label="Serviço"><option value="">Todos os serviços</option>{servicos.filter((s) => s.ativo !== false).map((s) => <option key={s.codigo} value={s.codigo}>{s.codigo} · {s.nome}</option>)}</select>
          <select value={trecho} onChange={(e) => setTrecho(e.target.value)} aria-label="Trecho"><option value="">Todos os trechos</option>{(trechos || []).map((t) => <option key={t.id} value={t.id}>{t.nome}</option>)}</select>
          <span style={{ flex: 1 }} />
          <button className="sec" onClick={exportar}>Exportar Excel</button><button className="sec" onClick={() => window.print()}>Imprimir ou PDF</button>
          <button className="sec" onClick={() => setEnvio(true)} disabled={!prod}>Enviar</button><button onClick={() => setApres(true)} disabled={!prod || !painel}>Apresentação</button>
        </div>
        {!ok && <p className="aviso">Informe o período: o fim não pode ser anterior ao início.</p>}
        {trecho && <p className="nota">Com trecho escolhido, entra só a produção lançada com estaca (ou km) dentro dele, na proporção da extensão; quantidade de projeto, saldo e eficiência valem para a obra inteira e ficam em branco.</p>}
      </section>
      {erro && <Erro msg={erro} />}

      {painel && <div className="cartoes rel-kpis">
        <div className="kpi"><span>Dias trabalhados</span><b>{trab}</b><small>de {D.corridos} corridos{D.parciais ? ` · ${D.parciais} parcial(is)` : ''}{D.com_diario < D.corridos ? ` · ${D.corridos - D.com_diario} sem diário` : ''}</small></div>
        <div className={'kpi' + (D.impraticaveis ? ' destaque' : '')}><span>Dias impraticáveis</span><b>{D.impraticaveis}</b><small>{num(D.chuva_mm, 1)} mm de chuva{D.folgas ? ` · ${D.folgas} de folga` : ''}</small></div>
        <div className="kpi"><span>Disponibilidade mecânica</span><b>{F.disponibilidade == null ? '—' : pct(F.disponibilidade)}</b><small>{num(F.parada_mecanica, 1)} h de parada mecânica</small></div>
        <div className="kpi"><span>Utilização dos equipamentos</span><b>{F.utilizacao == null ? '—' : pct(F.utilizacao)}</b><small>{num(F.horas_trab, 1)} h trabalhadas · {F.equipamentos} equip.</small></div>
        <div className="kpi"><span>Combustível</span><b>{num(F.litros, 0)} L</b><small>abastecido nos equipamentos</small></div>
        <div className="kpi"><span>Na espessura de projeto</span><b>{painel.cargas.total ? pct(painel.cargas.ok / painel.cargas.total * 100) : '—'}</b><small>{painel.cargas.ok} de {painel.cargas.total} cargas e trechos</small></div>
        {painel.cbuq && Number(painel.cbuq.t) > 0 && <><div className="kpi"><span>CBUQ por dia com asfalto</span><b>{num(painel.cbuq.t / painel.cbuq.dias, 1)} t</b><small>{num(painel.cbuq.t, 1)} t aplicadas em {painel.cbuq.dias} dia(s)</small></div>
          <div className={'kpi' + (Number(painel.cbuq.prevista) > 0 && Math.abs(painel.cbuq.t_com_projeto / painel.cbuq.prevista - 1) > 0.05 ? ' destaque' : '')}><span>Variação de massa do CBUQ</span><b>{Number(painel.cbuq.prevista) > 0 ? pct((painel.cbuq.t_com_projeto / painel.cbuq.prevista - 1) * 100) : '—'}</b>
            <small>{Number(painel.cbuq.prevista) > 0 ? `${num(painel.cbuq.t_com_projeto, 1)} t aplicadas para ${num(painel.cbuq.prevista, 1)} t previstas` : 'sem espessura de projeto nos trechos'}</small></div></>}
        <div className="kpi"><span>Ensaios aprovados</span><b>{painel.ensaios.total ? pct(painel.ensaios.ok / painel.ensaios.total * 100) : '—'}</b><small>{painel.ensaios.ok} de {painel.ensaios.total} ensaios</small></div>
        {painel.folga && <div className="kpi"><span>Próxima folga</span><b>{painel.folga.dias > 0 ? `${painel.folga.dias} dia(s)` : 'em curso'}</b><small>{dataBR(painel.folga.ini)} a {dataBR(painel.folga.fim)}</small></div>}
      </div>}

      <div className="abas">{abas.map(([k, l]) =>
        <button key={k} className={aba === k ? 'ativo' : ''} onClick={() => setAba(k)}>{l}</button>)}</div>

      <div className="rel-corpo">
        {aba === 'producao' && (!prod ? (ok && !erro && <Carregando />) : <AbaProducao prod={prod} painel={painel} fim={fim} periodoTxt={periodoTxt} liga={liga} trecho={trecho} />)}
        {aba === 'equip' && (!eq ? (ok && !erro && <Carregando />) : <AbaEquip eq={eq} periodoTxt={periodoTxt} desvio={Number(obra.consumo_desvio_pct ?? 10)} serv={serv} />)}
        {aba === 'fechamento' && (!fech ? (ok && !erro && <Carregando />) : <AbaFechamento linhas={serv ? fech.filter((l) => l.servico === serv) : fech} mes={mes} />)}
        {aba === 'avanco' && (!av ? (ok && !erro && <Carregando />) : <AbaAvanco linhas={av} fim={fim} tr={tr} liga={liga} obra={obra} grupo={regra ? regra('avanco_estacas_grupo', 25) : 25} tol={regra ? regra('avanco_material_tolerancia', 5) : 5} estacaM={Number(obra.estaca_m) || 20} />)}
        {aba === 'diverg' && ok && <AbaDivergencias obra={obra} ini={ini} fim={fim} periodoTxt={periodoTxt} regra={regra} />}
        {aba === 'qualidade' && <AbaQualidade obra={obra} ini={ini} fim={fim} serv={serv} servicos={servicos} eh={eh} aoMudar={() => setN((x) => x + 1)} painel={painel} />}
      </div>
      {dica}
      {envio && prod && <Envio obra={obra} prod={prod} painel={painel} periodoTxt={periodoTxt} filtrosTxt={filtrosTxt} exportar={exportar} onClose={() => setEnvio(false)} />}
      {apres && prod && painel && <Apresentacao obra={obra} periodoTxt={periodoTxt} filtrosTxt={filtrosTxt} prod={prod.linhas} painel={painel} eq={eq?.e} av={av} grupo={regra ? regra('avanco_estacas_grupo', 25) : 25} onClose={() => setApres(false)} />}
    </>
  )
}

function AbaProducao({ prod, painel, fim, periodoTxt, liga, trecho }) {
  const porDia = {}; for (const d of prod.dias) { const k = d.servico + '|' + d.unidade; porDia[k] = porDia[k] || {}; porDia[k][d.data] = d.quantidade }
  const comDias = prod.linhas.filter((l) => porDia[l.servico + '|' + l.unidade])
  const origens = [...new Set(prod.custo.flatMap((c) => Object.keys(c.origens || {})))].sort()
  const semDiario = prod.linhas[0] && !prod.linhas[0].dias_trabalhados
  return (<>
    <section className="bloco"><div className="bloco-topo"><h3>Produção por serviço · {periodoTxt}</h3></div>
      <div className="rolagem"><table className="rel-prod"><thead><tr><th>Serviço</th><th>Un</th><th className="dir">No dia {dataBR(fim).slice(0, 5)}</th><th className="dir">Últimos 7 dias</th><th className="dir">No mês</th><th className="dir">No período</th>
        <th className="dir">Acumulado</th><th className="dir">Projeto</th><th className="dir">Saldo a executar</th><th>Avanço</th><th className="dir">Média por dia corrido</th><th className="dir">Média por dia trabalhado</th>
        <th className="dir">Meta por dia</th><th className="dir">Eficiência</th><th>Previsão de término</th><th>Situação</th></tr></thead>
        <tbody>{prod.linhas.map((l) => { const k = l.servico + '|' + l.unidade; const s = SIT_PROD[l.situacao] || [l.situacao, '']
          return <tr key={k}><td><b>{l.servico}</b><br /><small className="nota">{l.nome}</small></td><td>{l.unidade}</td><td className="dir">{Number(l.no_dia) ? num(l.no_dia) : '—'}</td>
            <td className="dir"><span className="rel-7">{num(l.ult7)}<Barras7 dias={prod.d7} mapa={porDia[k] || {}} un={l.unidade} diario={prod.diario} liga={liga} /></span></td>
            <td className="dir">{num(l.no_mes)}</td><td className="dir"><b>{num(l.no_periodo)}</b></td><td className="dir">{num(l.acumulado)}</td>
            <td className="dir">{l.projeto == null ? '—' : num(l.projeto)}{l.origem_projeto === 'planejamento' && <><br /><small className="nota">do planejamento</small></>}</td>
            <td className="dir">{l.saldo == null ? '—' : num(l.saldo)}</td>
            <td>{l.projeto > 0 ? <span className="rel-av"><Medidor v={Number(l.acumulado)} total={Number(l.projeto)} />{pct(l.acumulado / l.projeto * 100)}</span> : '—'}</td>
            <td className="dir">{num(l.media_corrido)}</td><td className="dir">{l.media_trabalhado == null ? '—' : num(l.media_trabalhado)}</td>
            <td className="dir">{l.meta_dia == null ? '—' : num(l.meta_dia)}</td><td className="dir">{l.eficiencia == null ? '—' : <Selo tom={l.eficiencia >= 100 ? 'ok' : l.eficiencia >= 85 ? 'alerta' : 'ruim'}>{num(l.eficiencia, 0)}%</Selo>}</td>
            <td>{l.previsao ? dataBR(l.previsao) : '—'}{l.fim_previsto && <><br /><small className="nota">previsto {dataBR(l.fim_previsto)}</small></>}</td><td>{s[1] ? <Selo tom={s[1]}>{s[0]}</Selo> : <small className="nota">{s[0]}</small>}</td></tr> })}
          {!prod.linhas.length && <tr><td colSpan="16" className="vazio">Nenhuma produção lançada até o fim do período{trecho ? ' com estaca dentro deste trecho' : ''}.</td></tr>}</tbody></table></div>
      <p className="nota">Acumulado = tudo o que foi lançado até o fim do período. Projeto = quantidade do contrato (RPFO vigente) dos itens do serviço; sem item no contrato, a quantidade do planejamento aprovado do ano.
        Média por dia corrido = executado no período ÷ dias do período. Média por dia trabalhado = executado ÷ dias trabalhados ou parciais do diário de obra{semDiario ? ' (sem diário no período, vale o número de dias com produção do serviço)' : ''}.
        Previsão de término = fim do período + saldo ÷ média por dia corrido. A barra de cada dia responde ao ponteiro e ao teclado; o traço hachurado marca dia impraticável ou de folga.</p></section>

    <section className="bloco"><div className="bloco-topo"><h3>Produção dia a dia · últimos 7 dias até {dataBR(fim)}</h3></div>
      <div className="rolagem"><table><thead><tr><th>Serviço</th><th>Un</th>{prod.d7.map((d) => <th key={d} className="dir">{dataBR(d).slice(0, 5)}</th>)}<th className="dir">7 dias</th></tr></thead>
        <tbody><tr><td colSpan="2"><small className="nota">Diário de obra</small></td>{prod.d7.map((d) => <td key={d} className="dir">{prod.diario[d] ? <Selo tom={prod.diario[d] === 'trabalhado' ? 'ok' : prod.diario[d] === 'parcial' ? 'alerta' : prod.diario[d] === 'impraticavel' ? 'ruim' : ''}>{COND[prod.diario[d]].replace('Dia ', '')}</Selo> : <small className="nota">sem diário</small>}</td>)}<td /></tr>
          {comDias.map((l) => { const m = porDia[l.servico + '|' + l.unidade]; return <tr key={l.servico + l.unidade}><td>{l.servico} · {l.nome}</td><td>{l.unidade}</td>{prod.d7.map((d) => <td key={d} className="dir">{m[d] ? num(m[d]) : '—'}</td>)}<td className="dir"><b>{num(l.ult7)}</b></td></tr> })}
          {!comDias.length && <tr><td colSpan="10" className="vazio">Nenhuma produção nos últimos 7 dias do período.</td></tr>}</tbody></table></div></section>

    {prod.custo.length > 0 && <section className="bloco"><div className="bloco-topo"><h3>Custo direto por serviço · {periodoTxt}</h3></div>
      <div className="rolagem"><table><thead><tr><th>Serviço</th>{origens.map((o) => <th key={o} className="dir">{o.charAt(0).toUpperCase() + o.slice(1)}</th>)}<th className="dir">Custo direto</th><th className="dir">Produção</th><th className="dir">Custo unitário</th><th className="dir">Meta unitária</th><th className="dir">Desvio</th></tr></thead>
        <tbody>{prod.custo.map((c) => { const d = c.custo_unit != null && c.meta_unit > 0 ? (c.custo_unit / c.meta_unit - 1) * 100 : null
          return <tr key={c.servico}><td>{c.servico} · {c.nome}</td>{origens.map((o) => <td key={o} className="dir">{c.origens[o] ? brl(c.origens[o]) : '—'}</td>)}<td className="dir"><b>{brl(c.total)}</b></td>
            <td className="dir">{c.producao ? `${num(c.producao)} ${c.unidade}` : '—'}</td><td className="dir">{c.custo_unit == null ? '—' : brl(c.custo_unit)}</td><td className="dir">{c.meta_unit == null ? '—' : brl(c.meta_unit)}</td>
            <td className={'dir ' + (d > 0 ? 'neg' : d < 0 ? 'pos' : '')}>{d == null ? '—' : pct(d)}</td></tr> })}</tbody>
        <tfoot><tr><td>Total</td>{origens.map((o) => <td key={o} className="dir">{brl(soma(prod.custo, (c) => c.origens[o]))}</td>)}<td className="dir">{brl(soma(prod.custo, (c) => c.total))}</td><td colSpan="4" /></tr></tfoot></table></div>
      <p className="nota">Custos lançados no período com serviço informado, pela origem do lançamento, da obra inteira (sem filtro de serviço ou trecho). Custo unitário = custo direto ÷ produção do serviço no período, na unidade de maior produção. Meta unitária = custo ÷ quantidade do planejamento aprovado do ano. Não inclui indiretos nem impostos.</p></section>}

    {painel && <section className="bloco"><div className="bloco-topo"><h3>Pendências a revisar · {periodoTxt}</h3></div>
      <table><thead><tr><th>Ponto</th><th className="dir">Quantidade</th><th /></tr></thead>
        <tbody>{PEND.map(([k, l, tela]) => { const v = painel.pendencias[k] || 0; return <tr key={k}><td>{l}</td><td className="dir">{v ? <Selo tom="alerta">{v}</Selo> : <Selo tom="ok">0</Selo>}</td><td>{tela && v > 0 && telaLigada(tela) && <a className="link" href={'#' + tela}>abrir</a>}</td></tr> })}</tbody></table>
      <p className="nota">Fora da espessura: espessura da carga (tonelagem ÷ área ÷ densidade) ou do trecho lançado fora da tolerância da ficha (sem tolerância informada, ± 5% do projeto). Consumo acima do padrão: litros por hora (ou por km) acima do padrão do equipamento mais o desvio aceito no cadastro da obra. Saldo negativo de material é o de hoje, não o do período.</p></section>}
  </>)
}

function AbaEquip({ eq, periodoTxt, desvio, serv }) {
  const T = (f) => soma(eq.e, f)
  const fontes = Object.keys(FONTE).filter((f) => eq.c.some((c) => c.fonte === f))
  return (<>
    <section className="bloco"><div className="bloco-topo"><h3>Indicadores por equipamento · {periodoTxt}</h3></div>
      <div className="rolagem"><table><thead><tr><th>Equipamento</th><th className="dir">Dias</th><th className="dir">Trabalhadas (h)</th><th className="dir">À disposição (h)</th><th className="dir">Paradas (h)</th><th className="dir">Parada mecânica (h)</th>
        <th className="dir">Disponibilidade</th><th className="dir">Utilização</th><th className="dir">Diesel (L)</th><th className="dir">Consumo</th><th className="dir">Padrão</th><th className="dir">Produção</th><th className="dir">Produção por hora</th>
        <th className="dir">Valor contratado</th><th className="dir">Custo de operação</th><th className="dir">Custo por hora</th></tr></thead>
        <tbody>{eq.e.map((e) => { const odo = e.medidor === 'odometro', un = odo ? 'km/L' : 'L/h'; const acima = e.consumo_padrao > 0 && e.consumo != null && (odo ? e.consumo < e.consumo_padrao * (1 - desvio / 100) : e.consumo > e.consumo_padrao * (1 + desvio / 100))   // veículo: gasta mais quem faz menos km por litro
          return <tr key={e.equipamento_id}><td><b>{e.codigo}</b> · {e.descricao}<br /><small className="nota">{e.propriedade === 'alugado' ? 'Alugado' : 'Próprio'}{e.servicos ? ' · ' + e.servicos : ''}</small></td><td className="dir">{e.dias}</td>
            <td className="dir">{num(e.horas_trab, 1)}</td><td className="dir">{num(e.horas_disp, 1)}</td><td className="dir">{num(e.horas_paradas, 1)}</td><td className="dir">{num(e.parada_mecanica, 1)}</td>
            <td className="dir">{e.disponibilidade == null ? '—' : pct(e.disponibilidade)}</td><td className="dir">{e.utilizacao == null ? '—' : pct(e.utilizacao)}</td><td className="dir">{num(e.litros, 0)}</td>
            <td className="dir">{e.consumo == null ? '—' : acima ? <Selo tom="alerta">{num(e.consumo)} {un}</Selo> : `${num(e.consumo)} ${un}`}</td><td className="dir">{e.consumo_padrao > 0 ? `${num(e.consumo_padrao)} ${un}` : '—'}</td>
            <td className="dir">{e.producao == null ? '—' : `${num(e.producao)} ${e.prod_unidade}`}</td><td className="dir">{e.prod_hora == null ? '—' : `${num(e.prod_hora)} ${e.prod_unidade}/h`}</td>
            <td className="dir">{Number(e.tarifa) > 0 ? `${brl(e.tarifa)} / ${e.tarifa_unidade === 'mes' ? 'mês' : e.tarifa_unidade}` : '—'}</td><td className="dir">{Number(e.custo_operacao) ? brl(e.custo_operacao) : '—'}</td><td className="dir">{Number(e.custo_hora) ? brl(e.custo_hora) : '—'}</td></tr> })}
          {!eq.e.length && <tr><td colSpan="16" className="vazio">Nenhum apontamento de equipamento no período{serv ? ' para este serviço' : ''}.</td></tr>}</tbody>
        {eq.e.length > 1 && <tfoot><tr><td>Frota</td><td /><td className="dir">{num(T((e) => e.horas_trab), 1)}</td><td className="dir">{num(T((e) => e.horas_disp), 1)}</td><td className="dir">{num(T((e) => e.horas_paradas), 1)}</td><td className="dir">{num(T((e) => e.parada_mecanica), 1)}</td>
          <td className="dir">{pct((T((e) => e.horas_trab) + T((e) => e.horas_disp) + T((e) => e.horas_paradas)) / (T((e) => e.horas_trab) + T((e) => e.horas_disp) + T((e) => e.horas_paradas) + T((e) => e.parada_mecanica)) * 100)}</td>
          <td className="dir">{pct(T((e) => e.horas_trab) / (T((e) => e.horas_trab) + T((e) => e.horas_disp) + T((e) => e.horas_paradas)) * 100)}</td><td className="dir">{num(T((e) => e.litros), 0)}</td><td colSpan="5" />
          <td className="dir">{serv || !T((e) => e.custo_operacao) ? '—' : brl(T((e) => e.custo_operacao))}</td><td /></tr></tfoot>}</table></div>
      <p className="nota">Disponibilidade mecânica = (horas totais − parada mecânica) ÷ horas totais. Utilização = horas trabalhadas ÷ horas disponíveis. Parada mecânica = horas de manutenção do apontamento mais as paradas com motivo de manutenção.
        Produção = lançamentos de produção com o equipamento como principal. Custo de operação = diesel, lubrificante e manutenção do período (sem a locação){serv ? '; com serviço escolhido, o custo não é repartido e fica em branco' : ''}. Consumo destacado: acima do padrão do equipamento mais {num(desvio, 0)}%.</p></section>
    <section className="bloco"><div className="bloco-topo"><h3>Produtividade por caminhão · {periodoTxt}</h3></div>
      {fontes.map((f) => <div key={f}><h4>{FONTE[f]}</h4>
        <div className="rolagem"><table><thead><tr><th>Placa</th><th>Veículo</th><th className="dir">Dias</th><th className="dir">Viagens</th><th className="dir">Quantidade</th><th className="dir">Por viagem</th><th className="dir">Por dia</th>
          {f === 'entrada' && <><th className="dir">Distância média (km)</th><th className="dir">Frete</th></>}{f !== 'aplicacao' && <th className="dir">Momento de transporte</th>}</tr></thead>
          <tbody>{eq.c.filter((c) => c.fonte === f).map((c) => <tr key={c.placa + c.unidade}><td><b>{c.placa}</b></td><td>{c.descricao || '—'}</td><td className="dir">{c.dias}</td><td className="dir">{c.viagens}</td><td className="dir">{num(c.quantidade)} {c.unidade}</td>
            <td className="dir">{num(c.por_viagem)}</td><td className="dir">{num(c.por_dia)}</td>{f === 'entrada' && <><td className="dir">{c.km_medio == null ? '—' : num(c.km_medio, 1)}</td><td className="dir">{c.valor == null ? '—' : brl(c.valor)}</td></>}
            {f !== 'aplicacao' && <td className="dir">{c.momento == null ? '—' : num(c.momento)}</td>}</tr>)}</tbody></table></div></div>)}
      {!fontes.length && <p className="vazio">Nenhuma viagem com placa informada no período.</p>}
      <p className="nota">Por placa, como foi digitada no ticket ou na ficha, da obra inteira no período. Distância média ponderada pela quantidade; momento = quantidade × distância. Caminhões da frota com apontamento diário também aparecem no quadro de equipamentos.</p></section>
  </>)
}

function AbaFechamento({ linhas, mes }) {
  const dif = (a, b, d = 2) => (a == null || b == null ? '—' : num(b - a, d))
  return (<section className="bloco"><div className="bloco-topo"><h3>Fechamento de {mesBR(mes + '-01')} por serviço: previsto × realizado</h3></div>
    <p className="nota">O mês é o do fim do período escolhido acima.</p>
    <div className="rolagem"><table className="rel-fech"><thead><tr><th>Serviço</th><th>Un</th><th className="dir">Volume previsto</th><th className="dir">Volume realizado</th><th className="dir">Diferença</th><th className="dir">Dias com produção</th>
      <th className="dir">Espessura prevista (cm)</th><th className="dir">Espessura realizada (cm)</th><th className="dir">Lançamentos na espessura</th><th>Material</th><th className="dir">Material previsto</th><th className="dir">Material aplicado</th><th className="dir">Diferença</th></tr></thead>
      <tbody>{linhas.map((l) => { const ms = l.materiais?.length ? l.materiais : [null]; const rs = ms.length; const dv = Number(l.vol_real) - Number(l.vol_prev)
        return ms.map((m, i) => <tr key={l.servico + l.unidade + i} className={i === 0 ? 'ini' : ''}>
          {i === 0 && <><td rowSpan={rs}><b>{l.servico}</b><br /><small className="nota">{l.nome}</small></td><td rowSpan={rs}>{l.unidade || '—'}</td><td rowSpan={rs} className="dir">{Number(l.vol_prev) ? num(l.vol_prev) : '—'}</td><td rowSpan={rs} className="dir"><b>{num(l.vol_real ?? 0)}</b></td>
            <td rowSpan={rs} className={'dir ' + (Number(l.vol_prev) ? (dv < 0 ? 'neg' : 'pos') : '')}>{Number(l.vol_prev) ? num(dv) : '—'}</td><td rowSpan={rs} className="dir">{l.dias ?? '—'}</td>
            <td rowSpan={rs} className="dir">{l.esp_prev_cm == null ? '—' : num(l.esp_prev_cm)}</td><td rowSpan={rs} className="dir">{l.esp_real_cm == null ? '—' : num(l.esp_real_cm)}</td>
            <td rowSpan={rs} className="dir">{l.cargas ? (l.cargas_ok < l.cargas ? <Selo tom="alerta">{l.cargas_ok} de {l.cargas}</Selo> : <Selo tom="ok">{l.cargas_ok} de {l.cargas}</Selo>) : '—'}</td></>}
          <td>{m ? m.insumo : '—'}</td><td className="dir">{m && m.previsto != null ? `${num(m.previsto)} ${m.unidade}` : m ? <Selo tom="alerta">sem taxa no plano</Selo> : '—'}</td><td className="dir">{m ? `${num(m.aplicado)} ${m.unidade}` : '—'}</td>
          <td className={'dir ' + (m && m.previsto != null ? (m.aplicado - m.previsto > 0 ? 'neg' : m.aplicado - m.previsto < 0 ? 'pos' : '') : '')}>{m ? dif(m.previsto, m.aplicado) : '—'}</td></tr>) })}
        {!linhas.length && <tr><td colSpan="13" className="vazio">Nenhum serviço com previsão ou produção neste mês.</td></tr>}</tbody></table></div>
    <p className="nota">Volume previsto: físico do planejamento aprovado para o mês. Espessura prevista: a de projeto da ficha de aplicação; sem ficha, a do cadastro do serviço na obra (Cadastros, aba Serviços). Espessura realizada: média ponderada pela área dos trechos lançados com largura e espessura; “lançamentos na espessura” conta as cargas e os trechos dentro da tolerância.
      Material previsto = produção do mês × taxa do recurso “por unidade de serviço” do planejamento; material aplicado = baixas lançadas na produção. Diferença positiva de material = consumiu mais que o previsto.</p></section>)
}

function AbaAvanco({ linhas, fim, tr, liga, grupo, tol, estacaM, obra }) {
  let { grupos, servs } = gruposDe(linhas, obra, grupo)
  if (tr && tr.estaca_ini != null && tr.estaca_fim != null) grupos = grupos.filter((g) => g.fim > Number(tr.estaca_ini) && g.ini < Number(tr.estaca_fim))
  const flags = grupos.flatMap((g) => servs.map((s) => g.c[s.servico]).filter((c) => c && (c.mat_sit === 'excesso' || c.mat_sit === 'falta')).map((c) => ({ g, c })))
  return (<>
    <section className="bloco"><div className="bloco-topo"><h3>Avanço físico por grupo de {num(grupo, 0)} estacas, até {dataBR(fim)}</h3>
      <span className="rel-leg" aria-label="Legenda">{[['0', AZUL[0]], ['25', AZUL[1]], ['50', AZUL[2]], ['75', AZUL[3]], ['100%', AZUL[4]]].map(([l, c]) => <span key={l}><i style={{ background: c }} />{l}</span>)}</span></div>
      <div className="rolagem" style={{ maxHeight: 620 }}><table className="rel-avanco"><thead><tr><th>Estacas</th>{servs.map((s) => <th key={s.servico} className="cen">{s.nome}</th>)}<th>Etapa</th></tr></thead>
        <tbody>{servs.length > 0 && grupos.map((g) => <tr key={g.ini}><td><b>{num(g.ini, 0)} a {num(g.fim, 0)}</b></td>
          {servs.map((s) => { const c = g.c[s.servico]; if (!c) return <td key={s.servico} className="cel vaz">—</td>
            const marca = c.mat_sit === 'excesso' ? `▲ excesso ${num(c.mat_desvio, 1)}%` : c.mat_sit === 'falta' ? `▼ falta ${num(Math.abs(c.mat_desvio), 1)}%` : ''
            return <td key={s.servico} className={'cel' + (c.pct >= 99.95 ? ' cheio' : '')} style={{ background: corAvanco(c.pct) }} {...liga([`${s.nome} · estacas ${num(g.ini, 0)} a ${num(g.fim, 0)}`, `Avanço: ${num(c.pct, 1)}%${c.pct > 100.05 ? ' (trecho lançado mais de uma vez ou segunda camada)' : ''}`,
              `Extensão lançada: ${num(c.ext_m, 0)} m${c.area ? ` · área ${num(c.area, 0)} m²` : ''}`, c.qtd != null ? `Quantidade: ${num(c.qtd)} ${c.unidade}` : '', c.mat_prev != null ? `Material previsto ${num(c.mat_prev)} ${c.mat_un} · realizado ${num(c.mat_real)} ${c.mat_un}` : 'Sem previsto de material para comparar', `Último lançamento: ${dataBR(c.ultima)}`])}>
              <b>{num(c.pct, 0)}%</b>{marca && <span className={'mat ' + c.mat_sit}>{marca}</span>}</td> })}
          <td><small>{etapaDe(g.c, servs)}</small></td></tr>)}
          {(!grupos.length || !servs.length) && <tr><td colSpan={servs.length + 2} className="vazio">Nenhuma produção lançada com estaca inicial e final até esta data. Informe as estacas da obra no cadastro e as estacas no lançamento ou na ficha.</td></tr>}</tbody></table></div>
      <p className="nota">100% = os dois lados da pista executados no grupo (LD ou LE valem metade; com a largura da pista no cadastro do serviço, vale largura lançada ÷ largura da pista). Acima de 100%: trecho lançado mais de uma vez ou segunda camada.
        Etapa = último serviço concluído no grupo, na ordem do cadastro de serviços, e o que está em andamento. Cada estaca vale {num(estacaM, 0)} m. O tamanho do grupo e a tolerância de material ({num(tol, 1)}%) ficam nas Regras da empresa. Cada célula responde ao ponteiro e ao teclado.</p></section>
    <section className="bloco"><div className="bloco-topo"><h3>Grupos com excesso ou falta de material</h3></div>
      <div className="rolagem"><table><thead><tr><th>Estacas</th><th>Serviço</th><th className="dir">Avanço</th><th className="dir">Área (m²)</th><th className="dir">Material previsto</th><th className="dir">Material realizado</th><th className="dir">Diferença</th><th className="dir">Desvio</th><th>Situação</th></tr></thead>
        <tbody>{flags.map(({ g, c }) => <tr key={g.ini + c.servico}><td>{num(g.ini, 0)} a {num(g.fim, 0)}</td><td>{c.servico} · {c.nome}</td><td className="dir">{num(c.pct, 1)}%</td><td className="dir">{c.area == null ? '—' : num(c.area, 0)}</td><td className="dir">{num(c.mat_prev)} {c.mat_un}</td><td className="dir">{num(c.mat_real)} {c.mat_un}</td>
          <td className="dir">{num(c.mat_real - c.mat_prev)} {c.mat_un}</td><td className="dir">{num(c.mat_desvio, 1)}%</td><td>{c.mat_sit === 'excesso' ? <Selo tom="alerta">▲ Excesso de material</Selo> : <Selo tom="ruim">▼ Falta de material</Selo>}</td></tr>)}
          {!flags.length && <tr><td colSpan="9" className="vazio">Nenhum grupo fora da tolerância de {num(tol, 1)}% entre os que têm previsto para comparar.</td></tr>}</tbody></table></div>
      <p className="nota">Previsto do grupo = área lançada × espessura de projeto (× densidade, quando o serviço é medido em toneladas) ou área × taxa de projeto da ficha de ligante. A espessura e a densidade de projeto vêm da ficha; sem ficha, do cadastro do serviço na obra. Sem esses dados, o grupo não entra na comparação.</p></section>
  </>)
}

function AbaQualidade({ obra, ini, fim, serv, servicos, eh, aoMudar, painel }) {
  const [nt, setNt] = useState(0)
  const { dados: tipos } = useDados(() => q(sb.from('ensaio_tipos').select('*').order('nome')), [nt])
  if (!tipos) return <Carregando />
  const optS = servicos.map((s) => ({ v: s.codigo, l: `${s.codigo} · ${s.nome}` })); const tipo = (id) => tipos.find((t) => t.id === id)
  const lim = (a, b, un) => (a == null && b == null ? 'sem limite' : [a != null ? 'mín. ' + num(a, 3) : '', b != null ? 'máx. ' + num(b, 3) : ''].filter(Boolean).join(' · ') + (un ? ' ' + un : ''))
  return (<>
    {!tipos.some((t) => t.ativo) && <p className="aviso">Cadastre abaixo ao menos um tipo de ensaio com o limite mínimo ou máximo do projeto. Depois, cada resultado lançado sai como “dentro” ou “fora” do limite.</p>}
    <Crud table="ensaios" titulo={`Ensaios de qualidade · ${dataBR(ini)} a ${dataBR(fim)}`} filter={serv ? { obra_id: obra.id, servico: serv } : { obra_id: obra.id }} consulta={(c) => c.gte('data', ini).lte('data', fim)} chave={ini + fim + serv + nt}
      order="data" asc={false} defaults={{ obra_id: obra.id }} podeEditar={eh('diretor', 'engenheiro', 'controller')} podeCriar={tipos.some((t) => t.ativo)} aoMudar={aoMudar} vazio="Nenhum ensaio lançado neste período."
      cols={[{ k: 'data', label: 'Data', type: 'date', req: true, def: hojeISO }, { k: 'tipo_id', label: 'Ensaio', type: 'select', req: true, options: tipos.filter((t) => t.ativo).map((t) => ({ v: t.id, l: `${t.nome} (${lim(t.minimo, t.maximo, t.unidade)})` })), fmt: (v) => tipo(v)?.nome || '—' },
        { k: 'servico', label: 'Serviço', type: 'select', options: optS, fmt: (v) => v || '—', dica: 'Em branco: o serviço do tipo de ensaio.' }, { k: 'estaca', label: 'Estaca', type: 'number' }, { k: 'lado', label: 'Lado', lista: ['LD', 'LE', 'Eixo'] }, { k: 'local', label: 'Local ou camada', hide: true },
        { k: 'resultado', label: 'Resultado', type: 'number', req: true, fmt: (v, r) => `${num(v, 3)} ${tipo(r.tipo_id)?.unidade || ''}` },
        { k: 'minimo', label: 'Limite mínimo', type: 'number', hide: true, dica: 'Em branco: o limite do tipo de ensaio na data do lançamento.' }, { k: 'maximo', label: 'Limite máximo', type: 'number', hide: true },
        { k: 'limite', label: 'Limite', ro: true, fmt: (_, r) => lim(r.minimo, r.maximo) }, { k: 'situacao', label: 'Situação', ro: true, fmt: (v) => (v === 'fora' ? <Selo tom="ruim">Fora do limite</Selo> : <Selo tom="ok">Dentro do limite</Selo>) },
        { k: 'laboratorio', label: 'Laboratório ou responsável', hide: true }, { k: 'obs', label: 'Observação', type: 'textarea', hide: true }, { k: 'por', label: 'Lançado por', ro: true }]} />
    {painel && painel.ensaios.total > 0 && <p className="nota">No período: {painel.ensaios.ok} de {painel.ensaios.total} ensaios dentro do limite ({pct(painel.ensaios.ok / painel.ensaios.total * 100)}).</p>}
    <Crud table="ensaio_tipos" titulo="Tipos de ensaio e limites de projeto" order="nome" podeEditar={eh('diretor', 'engenheiro')} podeExcluir={false} aoMudar={() => setNt((x) => x + 1)} vazio="Nenhum tipo de ensaio cadastrado."
      cols={[{ k: 'nome', label: 'Ensaio', req: true }, { k: 'servico', label: 'Serviço', type: 'select', options: optS, fmt: (v) => v || 'qualquer' }, { k: 'unidade', label: 'Unidade' },
        { k: 'minimo', label: 'Limite mínimo', type: 'number', fmt: (v) => (v == null ? '—' : num(v, 3)) }, { k: 'maximo', label: 'Limite máximo', type: 'number', fmt: (v) => (v == null ? '—' : num(v, 3)) }, { k: 'ativo', label: 'Ativo', type: 'bool', def: true }]} />
    <p className="nota">O resultado guarda o limite que valia no lançamento: mudar o limite do tipo não altera a situação dos ensaios já lançados. Os tipos e limites valem para todas as obras; o limite de um resultado pode ser ajustado no próprio lançamento.</p>
  </>)
}

// texto do período para e-mail ou mensagem; o Excel vai como anexo, baixado pelo botão ao lado
// Divergências: o que a foto trazia × o que foi lançado, e o que foi lançado × o que o sistema calcula com os outros dados do mesmo registro.
// Nada aqui bloqueia lançamento: cada linha é para alguém olhar, corrigir na tela de origem ou marcar como revisada com uma nota.
const TELAS_DIV = { fichas: 'Fichas de campo', producao: 'Produção', equipamentos: 'Equipamentos e diesel', estoque: 'Materiais e estoque', compras: 'Compras e NF' }
function AbaDivergencias({ obra, ini, fim, periodoTxt, regra }) {
  const [grupo, setGrupo] = useState(''); const [rev, setRev] = useState(false); const [n, setN] = useState(0)
  const { dados, erro } = useDados(() => q(sb.rpc('divergencias', { p_obra: obra.id, p_ini: ini, p_fim: fim })), [obra.id, ini, fim, n])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const abertas = dados.filter((d) => !d.revisada); const foto = abertas.filter((d) => d.grupo === 'foto'), calc = abertas.filter((d) => d.grupo === 'calculo')
  const vis = dados.filter((d) => (rev || !d.revisada) && (!grupo || d.grupo === grupo)).sort((a, b) => (a.data < b.data ? 1 : a.data > b.data ? -1 : a.tipo.localeCompare(b.tipo)))
  const tipos = Object.entries(abertas.reduce((m, d) => { m[d.tipo] = (m[d.tipo] || 0) + 1; return m }, {})).sort((a, b) => b[1] - a[1])
  const revisar = async (d) => { const r = await perguntar('Marcar como revisada', [{ k: 'nota', label: 'O que foi verificado', type: 'textarea', req: true }], { msg: `${d.tipo} · ${d.referencia} · ${d.campo}: lançado ${d.lancado ?? '—'}, ${d.comparado_com} ${d.comparado ?? '—'}. A nota fica registrada com o seu nome; a divergência sai da lista de abertas, sem alterar o lançamento.`, ok: 'Marcar como revisada' })
    r && tentar(() => q(sb.rpc('divergencia_revisar', { p_obra: obra.id, p_chave: d.chave, p_nota: r.nota })), () => setN((x) => x + 1), 'Divergência marcada como revisada.') }
  const reabrir = async (d) => { if (await confirmar(`A divergência volta para a lista de abertas. Nota registrada por ${d.revisao_por || '—'}: “${d.revisao_nota}”.`, { titulo: 'Reabrir divergência?', ok: 'Reabrir' })) tentar(() => q(sb.rpc('divergencia_reabrir', { p_obra: obra.id, p_chave: d.chave })), () => setN((x) => x + 1)) }
  const valor = (v) => (v == null || v === '' ? '—' : /^-?\d+(\.\d+)?$/.test(String(v)) ? num(Number(v), 4).replace(/,?0+$/, '') || '0' : String(v))
  const tolPct = regra ? regra('divergencia_tolerancia_pct', 5) : 5; const jornada = Number(regra ? regra('equip_jornada_h', 0) : 0)
  return (<>
    <div className="cartoes rel-kpis">
      <div className={'kpi' + (abertas.length ? ' destaque' : '')}><span>Divergências em aberto</span><b>{abertas.length}</b><small>{periodoTxt}</small></div>
      <div className="kpi"><span>Foto × lançamento</span><b>{foto.length}</b><small>campo lido na foto diferente do que está gravado</small></div>
      <div className="kpi"><span>Lançamento × calculado</span><b>{calc.length}</b><small>valor digitado diferente do que as outras informações indicam</small></div>
      <div className="kpi"><span>Revisadas</span><b>{dados.length - abertas.length}</b><small>com nota de quem verificou</small></div>
    </div>
    <section className="bloco"><div className="bloco-topo"><h3>Divergências do período</h3>
      <span className="linha"><select value={grupo} onChange={(e) => setGrupo(e.target.value)} aria-label="Tipo de comparação"><option value="">Todas as comparações</option><option value="foto">Foto × lançamento</option><option value="calculo">Lançamento × calculado</option></select>
        <label className="linha"><input type="checkbox" checked={rev} onChange={(e) => setRev(e.target.checked)} /> mostrar revisadas</label></span></div>
      <p className="nota">Foto × lançamento compara o que a leitura automática encontrou na foto com o que está gravado hoje, campo a campo. Lançamento × calculado confere a espessura com o projeto, a quantidade com as dimensões (tolerância de {num(tolPct, 1)}%), as horas com o horímetro{jornada > 0 ? ` e a jornada de ${num(jornada, 1)} h` : ''}, os litros com o encerrante, o aplicado com a pesagem da usina e a nota com os tickets. Tolerâncias em Regras da empresa.</p>
      {tipos.length > 0 && <p className="linha" style={{ flexWrap: 'wrap' }}>{tipos.map(([t, q2]) => <Selo key={t} tom="alerta">{t}: {q2}</Selo>)}</p>}
      <div className="rolagem"><table><thead><tr><th>Data</th><th>Comparação e referência</th><th>Campo</th><th className="dir">Lançado</th><th className="dir">Comparado com</th><th className="dir">Diferença</th><th>Onde corrigir</th><th /></tr></thead>
        <tbody>{vis.map((d) => <tr key={d.chave} className={d.revisada ? 'apagado' : ''}><td>{dataBR(d.data)}</td><td><b>{d.tipo}</b><br /><small>{d.referencia}</small></td><td>{d.campo}</td><td className="dir">{valor(d.lancado)}</td>
          <td className="dir">{valor(d.comparado)}<br /><small style={{ whiteSpace: 'nowrap' }}>{d.comparado_com}</small></td><td className="dir">{d.diferenca == null ? '—' : (d.diferenca > 0 ? '+' : '') + num(d.diferenca, 4).replace(/,?0+$/, '')}</td>
          <td>{telaLigada(d.tela) ? <a href={'#' + d.tela}>{TELAS_DIV[d.tela] || d.tela}</a> : TELAS_DIV[d.tela] || d.tela}</td>
          <td className="acoes" style={{ whiteSpace: 'normal', minWidth: 110, maxWidth: 240 }}>{d.revisada ? <><Selo tom="ok">revisada</Selo><br /><small>{d.revisao_por || '—'}: {d.revisao_nota}</small><br /><button data-grava className="link" onClick={() => reabrir(d)}>Reabrir</button></> : <button data-grava className="link" onClick={() => revisar(d)} aria-label={`Marcar como revisada: ${d.tipo}, ${d.campo}`}>Revisar</button>}</td></tr>)}
          {!vis.length && <tr><td colSpan="8" className="vazio">{dados.length ? 'Nenhuma divergência em aberto com estes filtros.' : 'Nenhuma divergência no período.'}</td></tr>}</tbody></table></div>
    </section></>)
}

function textoRelatorio(obra, prod, painel, periodoTxt, filtrosTxt) {
  const L = [`Relatório de produção · ${obra.codigo}${obra.nome ? ' · ' + obra.nome : ''}`, `Período: ${periodoTxt}${filtrosTxt ? ' · ' + filtrosTxt : ''}`, '']
  if (painel) { const D = painel.dias, F = painel.frota
    L.push(`Dias trabalhados: ${D.trabalhados + D.parciais} de ${D.corridos} corridos · impraticáveis: ${D.impraticaveis}`)
    if (painel.cbuq && Number(painel.cbuq.t) > 0) L.push(`CBUQ: ${num(painel.cbuq.t, 1)} t aplicadas · ${num(painel.cbuq.t / painel.cbuq.dias, 1)} t por dia com asfalto${Number(painel.cbuq.prevista) > 0 ? ` · variação de massa ${pct((painel.cbuq.t_com_projeto / painel.cbuq.prevista - 1) * 100)}` : ''}`)
    L.push(`Equipamentos: disponibilidade ${F.disponibilidade == null ? '—' : pct(F.disponibilidade)} · utilização ${F.utilizacao == null ? '—' : pct(F.utilizacao)} · diesel ${num(F.litros, 0)} L`, '') }
  for (const l of prod.linhas.filter((x) => Number(x.no_periodo) || Number(x.acumulado))) {
    L.push(`${l.servico} · ${l.nome}: ${num(l.no_periodo)} ${l.unidade} no período; acumulado ${num(l.acumulado)}${l.projeto != null ? ` de ${num(l.projeto)} (${pct(l.acumulado / l.projeto * 100)}), saldo ${num(l.saldo)}` : ''}; média por dia trabalhado ${l.media_trabalhado == null ? '—' : num(l.media_trabalhado)}${l.previsao ? `; previsão de término ${dataBR(l.previsao)}` : ''}.`) }
  if (painel) { const ps = PEND.filter(([k]) => painel.pendencias[k] > 0).map(([k, l]) => `${l}: ${painel.pendencias[k]}`); if (ps.length) L.push('', 'Pendências a revisar: ' + ps.join('; ') + '.') }
  return L.join('\n')
}

function Envio({ obra, prod, painel, periodoTxt, filtrosTxt, exportar, onClose }) {
  const { dados: dest } = useDados(() => q(sb.from('resumo_destinatarios').select('nome, email').eq('obra_id', obra.id).eq('ativo', true).order('nome')).catch(() => []), [obra.id])
  const [txt, setTxt] = useState(() => textoRelatorio(obra, prod, painel, periodoTxt, filtrosTxt)); const [para, setPara] = useState(null)
  const emails = para ?? (dest || []).map((d) => d.email).join(', ')
  const lista = emails.split(/[,;\s]+/).filter((e) => /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(e))
  const mailto = `mailto:${lista.map(encodeURIComponent).join(',')}?subject=${encodeURIComponent(`Relatório de produção · ${obra.codigo} · ${periodoTxt}`)}&body=${encodeURIComponent(txt)}`
  const copiar = async () => { try { await navigator.clipboard.writeText(txt); avisar('Texto copiado.', 'ok') } catch { avisar('Não foi possível copiar: selecione o texto e copie manualmente.', 'alerta') } }
  return (<Modal titulo="Enviar relatório" onClose={onClose} largo>
    <p className="nota">O texto abaixo resume o período e pode ser ajustado antes do envio. Para mandar as tabelas, baixe o Excel da aba aberta e anexe à mensagem.</p>
    <div className="form"><label className="cheio">Destinatários<input value={emails} onChange={(e) => setPara(e.target.value)} placeholder="nome@empresa.com.br, outro@empresa.com.br" aria-label="Destinatários" /></label>
    <p className="nota cheio">{dest && dest.length ? 'Preenchido com os destinatários ativos do resumo diário desta obra.' : 'Nenhum destinatário do resumo diário cadastrado nesta obra: digite os e-mails ou cadastre em “Diário e resumo do dia”.'}</p>
    <label className="cheio">Mensagem<textarea rows="12" value={txt} onChange={(e) => setTxt(e.target.value)} aria-label="Mensagem" /></label></div>
    <div className="form-acoes"><button className="sec" onClick={exportar}>Baixar Excel desta aba</button><button className="sec" onClick={copiar}>Copiar texto</button>
      <a className={'botao' + (lista.length ? '' : ' desativado')} href={lista.length ? mailto : undefined}>Abrir no programa de e-mail</a></div>
  </Modal>)
}
