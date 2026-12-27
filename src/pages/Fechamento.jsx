import { useState } from 'react'
import { sb, q, todos } from '../lib/sb'
import { useDados, Erro, Modal, brl, num, pct, dataBR, dataHora, mesBR, fimDoMes, soma, Selo, tentar, Carregando, avisar, confirmar, perguntar, MESES, baixarCSV } from '../lib/util'
import { useApp } from '../App'
import { OrigemCustos } from '../lib/Origem'
import RdGrupos from './RdGrupos'
import RdAno, { MedicoesDoMes } from './RdAno'

// enquanto a folha do mês não fecha, mostra a estimativa do custo de pessoal que ainda vai entrar
function EstimativaFolha({ obra, comp }) {
  const { dados } = useDados(() => sb.rpc('folha_estimativa', { p_obra: obra.id, p_comp: comp }).then((r) => r.data), [obra.id, comp])
  if (!dados || dados.folha_fechada || !Number(dados.total)) return null
  return <p className="aviso">A folha deste mês ainda não foi fechada: o custo de pessoal não está no realizado. Estimativa: <b>{brl(dados.total)}</b> ({dados.pessoas} pessoa(s): salários {brl(dados.salarios)} + horas extras do ponto {brl(dados.horas_extras)} + leis sociais de {num(dados.leis_sociais_pct)}% do planejamento, {brl(dados.encargos)}). O valor definitivo entra quando o DP fechar a folha.</p>
}

// justificativa do engenheiro para o ajuste que entrou depois do fechamento do mês
function AjusteJust({ obra, comp, pode }) {
  const { dados, recarregar } = useDados(() => q(sb.from('fechamento_ajuste_just').select('*').eq('obra_id', obra.id).eq('competencia', comp).order('em')), [obra.id, comp])
  const nova = async () => { const r = await perguntar('Justificar ajuste pós-fechamento', [{ k: 't', label: 'Justificativa', type: 'textarea', req: true }], { msg: 'Explique por que o custo deste mês mudou depois de fechado. Fica registrado com o seu nome e a data.', ok: 'Registrar' })
    r && tentar(() => q(sb.from('fechamento_ajuste_just').insert({ obra_id: obra.id, competencia: comp, texto: r.t })), recarregar) }
  return (<div className={dados && !dados.length ? 'aviso' : 'nota'}>
    {(dados || []).map((j) => <div key={j.id}><b>Justificativa do ajuste:</b> {j.texto} <small>· {j.por} · {dataHora(j.em)}</small></div>)}
    {dados && !dados.length && <span>O ajuste pós-fechamento ainda não tem justificativa do engenheiro. </span>}
    {pode && <button data-grava className="link" onClick={nova}>{dados && dados.length ? 'Acrescentar justificativa' : 'Justificar o ajuste'}</button>}</div>)
}

export default function Fechamento() {
  const { obra, eh, servicos, ccs } = useApp()
  const [orig, setOrig] = useState(null)
  const [mes, setMes] = useState(() => { const d = new Date(); d.setDate(0); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}` }) // mês anterior, pela data local
  const [det, setDet] = useState(null); const [txt, setTxt] = useState(''); const [rec, setRec] = useState(null)
  const [fS, setFS] = useState(''); const [fG, setFG] = useState('')   // filtros do quadro: serviço e grupo de custo
  const comp = mes + '-01'; const ano = Number(mes.slice(0, 4))
  const { dados, erro, recarregar } = useDados(async () => {
    const plano = (await q(sb.from('planejamentos').select('*').eq('obra_id', obra.id).eq('ano', ano).eq('status', 'aprovado')))[0]
    const [rd, usaProj, servs, custos, prod, fat, fech, just, precos, anoRd, insumos, equips, funcoes, tercItens] = await Promise.all([
      q(sb.rpc('rd_mes', { p_obra: obra.id, p_comp: comp })),   // mesma conta do RD do ano, das pendências e do quadro por grupo
      sb.rpc('rd_usa_projecao', { p_obra: obra.id, p_comp: comp }).then((r) => r.data === true),
      plano ? q(sb.from('v_plan_servicos').select('*').eq('plan_id', plano.id)) : [],
      todos(() => sb.from('v_custos').select('*').eq('obra_id', obra.id).eq('competencia', comp).order('data').order('origem').order('id')),
      todos(() => sb.from('producao').select('servico, unidade, quantidade, data').eq('obra_id', obra.id).gte('data', comp).lte('data', fimDoMes(comp)).order('id')),
      q(sb.from('v_faturamento').select('*').eq('obra_id', obra.id).eq('competencia', comp)),
      q(sb.from('fechamentos').select('*').eq('obra_id', obra.id).eq('competencia', comp)),
      q(sb.from('justificativas').select('*').eq('obra_id', obra.id).eq('competencia', comp).order('id')),
      q(sb.rpc('rd_precos', { p_obra: obra.id, p_comp: comp })), q(sb.rpc('rd_ano', { p_obra: obra.id, p_ano: ano })),
      q(sb.from('insumos').select('id, codigo, descricao').order('descricao')), q(sb.from('equipamentos').select('id, codigo, descricao').or(`obra_id.eq.${obra.id},obra_id.is.null`).order('codigo')),
      eh('diretor', 'engenheiro') ? q(sb.from('funcoes').select('id, nome').order('nome')) : [],
      sb.from('terc_itens').select('id, descricao, unidade, terc_contratos!inner(obra_id, fornecedores(razao))').eq('terc_contratos.obra_id', obra.id).then((r) => r.data || []),
    ])
    // com a regra “projetado pela projeção”, o faturamento projetado do mês também vem da última projeção salva
    const proj = usaProj ? (await q(sb.from('projecoes').select('numero, projecao_meses(mes, faturamento)').eq('obra_id', obra.id).eq('ano', ano).eq('status', 'salva').order('numero', { ascending: false }).limit(1)))[0] : null
    return { plano, servs, rd, proj, custos, prod, fat: fat[0], fech: fech[0], just, precos: precos || [], anoRd, insumos, equips, funcoes, tercItens }
  }, [obra.id, mes])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const { plano, servs, fech } = dados
  const fechado = fech?.status === 'fechado'

  // ---- produção real × planejada (base do Projetado II)
  const prodReal = (s) => soma(dados.prod.filter((p) => p.servico === s.servico && (p.unidade || '').toLowerCase() === (s.unidade || '').toLowerCase()), (p) => p.quantidade)
  const produtivos = servs.filter((s) => Number(s.producao_dia) > 0)
  const fatUn = (s) => (Number(s.quantidade) ? s.faturamento / s.quantidade : 0)
  const fatReal = Number(dados.fat?.valor || 0)
  const fatProj = dados.proj ? Number(dados.proj.projecao_meses.find((m) => m.mes === Number(mes.slice(5, 7)))?.faturamento || 0) : null
  const fatP1 = fatProj ?? soma(produtivos, (s) => fatUn(s) * s.producao_30d)
  const fatP2 = fatProj ?? soma(produtivos, (s) => fatUn(s) * prodReal(s))

  // ---- linhas serviço × CC: realizado, Projetado I e II calculados no banco (rd_mes); adm. central e impostos são automáticos sobre o faturamento
  const L = {}
  for (const r of dados.rd) L[r.servico + '|' + r.cc] = { servico: r.servico, cc: r.cc, real: Number(r.realizado), pend: 0, p1: Number(r.projetado1), p2: Number(r.projetado2), auto: r.servico === 'C.INDIRETO' && ['CC0028', 'CC0030'].includes(r.cc) }
  for (const c of dados.custos) { const l = L[c.servico + '|' + c.cc]; if (l && c.pendente) l.pend += Number(c.valor) }
  const linhas = Object.values(L)
  const vis = linhas.filter((l) => (!fS || l.servico === fS) && (!fG || (ccs.find((c) => c.codigo === l.cc)?.gcc || 'Sem grupo') === fG))
  // decomposição da diferença (Realizado − Projetado II) de cada linha: Δ custo unitário (preço praticado × preço do plano, onde há análise de preço),
  // Δ produtividade (o que sobra nessas linhas: consumo e eficiência) e Δ indefinido (linhas sem dado físico para explicar). O Δ quantidade é Projetado II − Projetado I.
  const PR = {}; for (const r of dados.precos) if (r.diferenca != null) PR[r.servico + '|' + r.cc] = (PR[r.servico + '|' + r.cc] || 0) + Number(r.diferenca)
  for (const l of linhas) { const d = l.real - l.p2, cu = PR[l.servico + '|' + l.cc]; l.dec = cu != null ? { cu, pr: d - cu, ind: 0 } : { cu: 0, pr: 0, ind: d } }
  const exige = (l) => { const d = l.real - l.p2; return Math.abs(d) > obra.desvio_valor && (l.p2 ? Math.abs(d) / Math.abs(l.p2) * 100 > obra.desvio_pct : true) }
  const justDe = (l) => dados.just.filter((j) => j.servico === l.servico && j.cc === l.cc)
  const faltam = linhas.filter((l) => exige(l) && !justDe(l).length)
  const tot = (arr) => ({ real: soma(arr, (l) => l.real), pend: soma(arr, (l) => l.pend), p1: soma(arr, (l) => l.p1), p2: soma(arr, (l) => l.p2), dec: { cu: soma(arr, (l) => l.dec.cu), pr: soma(arr, (l) => l.dec.pr), ind: soma(arr, (l) => l.dec.ind) } })
  const T = tot(linhas)
  const gccDe = (cc) => ccs.find((c) => c.codigo === cc)?.gcc || 'Sem grupo'
  const ordServ = (s) => servicos.find((x) => x.codigo === s)?.ordem ?? 99

  const Cel = ({ l }) => { const d = l.real - l.p2; return <>
    <td className="dir">{brl(l.real)}{l.pend > 0 && <><br /><Selo tom="alerta">{brl(l.pend)} pendente</Selo></>}</td>
    <td className="dir">{brl(l.p1)}</td><td className="dir">{brl(l.p2)}</td>
    <td className={'dir ' + (d > 0.005 ? 'neg' : d < -0.005 ? 'pos' : '')}>{brl(d)}</td><td className="dir">{l.p2 ? pct(d / l.p2 * 100) : '—'}</td>
    {['cu', 'pr', 'ind'].map((k) => { const v = l.dec?.[k] || 0; return <td key={k} className={'dir ' + (v > 0.005 ? 'neg' : v < -0.005 ? 'pos' : '')}>{Math.abs(v) > 0.005 ? brl(v) : '—'}</td> })}
    <td className="dir">{brl(l.p2 - l.p1)}</td><td className={'dir ' + (l.real - l.p1 > 0.005 ? 'neg' : l.real - l.p1 < -0.005 ? 'pos' : '')}>{brl(l.real - l.p1)}</td></> }

  const fechar = async () => {
    let pend = faltam
    try { pend = await q(sb.rpc('rd_pendencias', { p_obra: obra.id, p_comp: comp })) } catch { /* usa a conta da tela */ }
    if (pend.length) return avisar('Faltam justificativas para: ' + pend.map((l) => `${l.servico} / ${l.cc}`).join('; '))
    // o fechamento vem depois da folha e da medição do cliente: sem elas, só fecha com ressalva justificada
    const falta = await sb.rpc('fechar_pendencias', { p_obra: obra.id, p_comp: comp }).then((r) => r.data || [])
    if (falta.length) { const r = await perguntar('Fechar ' + mesBR(comp) + ' com ressalva', [{ k: 'j', label: 'Por que fechar com estas pendências', type: 'textarea', req: true }], { msg: falta.join(' ') + ' Depois de fechado, lançamentos com data neste mês só entram com o diretor reabrindo o RD.', ok: 'Fechar com ressalva', perigo: true })
      return r && tentar(() => q(sb.rpc('fechar_mes_ciente', { p_obra: obra.id, p_comp: comp, p_justificativa: r.j })), recarregar) }
    ;(await confirmar(`Depois de fechado, nenhum lançamento com data em ${mesBR(comp)} é aceito, exceto pelo diretor com justificativa.`, { titulo: 'Fechar ' + mesBR(comp), ok: 'Fechar o mês' })) &&
      tentar(() => q(sb.rpc('fechar_mes', { p_obra: obra.id, p_comp: comp })), recarregar)
  }
  const reabrir = async () => { const r = await perguntar('Reabrir ' + mesBR(comp), [{ k: 'motivo', label: 'Justificativa da reabertura', type: 'textarea', req: true }], { msg: 'A reabertura fica registrada com o seu nome, a data e esta justificativa.', ok: 'Reabrir o mês' })
    r && tentar(() => q(sb.rpc('reabrir_mes', { p_obra: obra.id, p_comp: comp, p_motivo: r.motivo })), recarregar) }
  const justificar = () => tentar(() => q(sb.from('justificativas').insert({ obra_id: obra.id, competencia: comp, servico: det.servico, cc: det.cc, texto: txt })), () => { setTxt(''); recarregar() })
  const mudarMes = async (c) => { const r = await perguntar('Mudar o mês de custo da compra', [{ k: 'mes', label: 'Novo mês de custo', type: 'month', req: true, def: mes }, { k: 'motivo', label: 'Justificativa', type: 'textarea', req: true }],
    { msg: `${c.fornecedor || ''} · ${c.documento || ''}. A compra inteira (todos os itens) passa a contar no mês escolhido no resultado gerencial. A contabilidade continua pela data do documento. Com mês fechado na origem ou no destino, só o diretor.`, ok: 'Mudar de mês' }); if (!r) return
    tentar(() => q(sb.rpc('compra_competencia', { p_id: c.compra_id, p_comp: r.mes + '-01', p_motivo: r.motivo })), () => { setDet(null); recarregar() }, 'Mês de custo alterado.') }
  const reclassificar = (e) => { e.preventDefault(); tentar(() => q(sb.rpc('reclassificar_item', { p_item: rec.id, p_servico: rec.servico, p_cc: rec.cc, p_motivo: rec.motivo })), () => { setRec(null); setDet(null); recarregar() }) }
  // vínculo do recurso do plano com o cadastro que dá o preço praticado (pode ser feito com o plano já congelado)
  const vincular = async (r) => { const campo = { material: 'insumo_id', equipamento: 'equipamento_id', mao_de_obra: 'funcao_id', terceiro: 'terc_item_id' }[r.tipo]
    const ops = r.tipo === 'material' ? dados.insumos.map((i) => ({ v: i.id, l: `${i.codigo} · ${i.descricao}` })) : r.tipo === 'equipamento' ? dados.equips.map((e) => ({ v: e.id, l: `${e.codigo} · ${e.descricao}` })) : r.tipo === 'terceiro' ? dados.tercItens.map((t) => ({ v: t.id, l: `${t.terc_contratos?.fornecedores?.razao || 'Terceiro'} · ${t.descricao} (${t.unidade})` })) : dados.funcoes.map((f) => ({ v: f.id, l: f.nome }))
    if (!ops.length) return avisar(r.tipo === 'mao_de_obra' ? 'Só o diretor e o engenheiro vinculam funções.' : r.tipo === 'terceiro' ? 'Cadastre o contrato do terceiro e os itens em “Contratos de terceiros” para vincular.' : 'Não há cadastro para vincular.')
    const x = await perguntar('Vincular recurso do planejamento', [{ k: 'id', label: { material: 'Insumo', equipamento: 'Equipamento', mao_de_obra: 'Função', terceiro: 'Item do contrato de terceiro' }[r.tipo], req: true, options: ops }], { msg: `“${r.descricao}” (${r.servico}). O vínculo só serve para achar o preço praticado; o planejamento aprovado não é alterado.`, ok: 'Vincular' })
    x && tentar(() => q(sb.from('plan_recurso_vinculo').upsert({ plan_recurso_id: r.plan_recurso_id, insumo_id: null, equipamento_id: null, funcao_id: null, terc_item_id: null, [campo]: x.id })), recarregar) }
  const exportar = () => { const ord = [...linhas].sort((a, b) => ordServ(a.servico) - ordServ(b.servico) || a.servico.localeCompare(b.servico) || a.cc.localeCompare(b.cc)); const n2 = (v) => Math.round(Number(v) * 100) / 100
    baixarCSV(`rd-${obra.codigo}-${mes}.csv`, ['Serviço', 'Grupo', 'Centro de custo', 'Nome', 'Realizado', 'Projetado I', 'Projetado II', 'Realizado − PII', 'Efeito produção (PII − PI)', 'Realizado − PI', 'Justificativa'],
      [...ord.map((l) => [l.servico, gccDe(l.cc), l.cc, ccs.find((c) => c.codigo === l.cc)?.nome || '', n2(l.real), n2(l.p1), n2(l.p2), n2(l.real - l.p2), n2(l.p2 - l.p1), n2(l.real - l.p1), justDe(l).map((j) => j.texto).join(' | ')]),
        ['Custo total', '', '', '', n2(T.real), n2(T.p1), n2(T.p2), n2(T.real - T.p2), n2(T.p2 - T.p1), n2(T.real - T.p1), ''],
        ['Faturamento', '', '', '', n2(fatReal), n2(fatP1), n2(fatP2), n2(fatReal - fatP2), n2(fatP2 - fatP1), n2(fatReal - fatP1), ''],
        ['Resultado', '', '', '', n2(fatReal - T.real), n2(fatP1 - T.p1), n2(fatP2 - T.p2), '', '', '', '']]) }
  const efeitoPreco = soma(dados.precos, (r) => r.diferenca)
  const A = dados.anoRd; const mesesAno = A?.meses || []
  const servsAno = A ? [...new Set(A.servicos.map((x) => x.servico))].sort((a, b) => ordServ(a) - ordServ(b)) : []
  const custoServ = (sv, m) => A.servicos.find((x) => x.servico === sv && x.mes === m)?.valor
  const lancs = det ? dados.custos.filter((c) => c.servico === det.servico && c.cc === det.cc) : []
  const abrirAnexo = (c) => tentar(async () => { const { data, error } = await sb.storage.from('anexos').createSignedUrl(c.anexo_path, 300); if (error) throw new Error(error.message); window.open(data.signedUrl, '_blank', 'noopener') })
  const custoAtual = T.real; const snap = fech?.snapshot
  const desvios = [...linhas].map((l) => ({ ...l, d: l.real - l.p2 })).filter((l) => Math.abs(l.d) > 0.005)
  const estouros = desvios.filter((l) => l.d > 0).sort((a, b) => b.d - a.d).slice(0, 5); const economias = desvios.filter((l) => l.d < 0).sort((a, b) => a.d - b.d).slice(0, 5)

  return (
    <>
      <section className="bloco">
        <div className="bloco-topo">
          <h3>RD de {mesBR(comp)} {fechado ? <Selo tom={fech.ressalvas ? 'alerta' : 'ok'}>Fechado por {fech.fechado_por}{fech.ressalvas ? ' · com ressalva' : ''}</Selo> : fech ? <Selo tom="alerta">Reaberto por {fech.reaberto_por}</Selo> : <Selo>Aberto</Selo>}</h3>
          <input type="month" value={mes} onChange={(e) => e.target.value && setMes(e.target.value)} aria-label="Mês" />
          {!fechado && eh('diretor', 'engenheiro') && <button data-grava onClick={fechar}>Fechar o mês</button>}
          {fechado && eh('diretor') && <button data-grava className="sec" onClick={reabrir}>Reabrir (diretor)</button>}
          <button className="sec" onClick={() => window.print()}>Imprimir / PDF</button>
          <button className="sec" onClick={exportar}>Excel (CSV)</button>
        </div>
        {!fechado && <EstimativaFolha obra={obra} comp={comp} />}
        {dados.proj && <p className="nota">Pela regra da empresa, o “projetado” deste mês é o custo da projeção nº {dados.proj.numero} (última salva); Projetado I e II ficam iguais.</p>}
        {!plano && <p className="aviso">Não há planejamento aprovado para {ano}: o relatório mostra só o realizado.</p>}
        {fech?.motivo_reabertura && <p className="aviso">Reabertura em {dataHora(fech.reaberto_em)}: {fech.motivo_reabertura}</p>}
        {fech?.ressalvas && fechado && <p className="aviso">Fechado com ressalva: {fech.ressalvas}</p>}
        {snap && Math.abs(Number(snap.custo) - custoAtual) > 0.011 && <p className="aviso">Versão fechada original: custo de {brl(snap.custo)}. Versão atual: {brl(custoAtual)} (ajuste pós-fechamento de {brl(custoAtual - snap.custo)}). O detalhe está na auditoria.</p>}
        {snap && Math.abs(Number(snap.custo) - custoAtual) > 0.011 && <AjusteJust obra={obra} comp={comp} pode={eh('engenheiro', 'diretor')} />}
        {(() => { const dg = dados.custos.filter((c) => String(c.documento || '').startsWith('DGP ')); return dg.length > 0 && <div className="aviso"><b>Ajustes de folha (DGP) lançados neste mês: {brl(soma(dg, (c) => c.valor))}</b>
          <ul style={{ margin: '6px 0 0', paddingLeft: 18 }}>{dg.map((c) => <li key={c.id}>{c.servico} / {c.cc} · {brl(c.valor)} · {c.descricao}{c.lancado_por ? ' · ' + c.lancado_por : ''}</li>)}</ul>
          <small>O DGP entra no mês em que ocorreu o erro, mesmo já fechado; a justificativa é o motivo escrito em cada linha. Clique na linha do serviço e centro de custo para ver junto dos demais lançamentos.</small></div> })()}
        <div className="cartoes">
          <div className="kpi"><span>Faturamento ({dados.fat ? (dados.fat.status === 'aprovada' ? (dados.fat.nf_numero ? 'NF ' + dados.fat.nf_numero : 'medição aprovada, sem NF') : 'prévia') : 'sem medição'})</span><b>{brl(fatReal)}</b></div>
          <div className="kpi"><span>Custo realizado</span><b>{brl(T.real)}</b>{T.pend > 0 && <small> {brl(T.pend)} pendente de aprovação</small>}</div>
          <div className="kpi"><span>Resultado</span><b className={fatReal - T.real >= 0 ? 'pos' : 'neg'}>{brl(fatReal - T.real)}</b><small> {fatReal ? pct((fatReal - T.real) / fatReal * 100) : ''}</small></div>
          <div className={'kpi' + (faltam.length ? ' destaque' : '')}><span>Justificativas pendentes</span><b>{faltam.length}</b><small> desvio &gt; {brl(obra.desvio_valor)} e {num(obra.desvio_pct)}%</small></div>
        </div>
      </section>

      <section className="bloco">
        <div className="bloco-topo"><h3>Realizado × Projetado I × Projetado II</h3>
          <label className="linha">Serviço <select value={fS} onChange={(e) => setFS(e.target.value)} aria-label="Filtrar o quadro por serviço"><option value="">Todos</option>{[...new Set(linhas.map((l) => l.servico))].sort((a, b) => ordServ(a) - ordServ(b)).map((sv) => <option key={sv} value={sv}>{sv} · {servicos.find((x) => x.codigo === sv)?.nome}</option>)}</select></label>
          <label className="linha">Grupo de custo <select value={fG} onChange={(e) => setFG(e.target.value)} aria-label="Filtrar o quadro por grupo de custo"><option value="">Todos</option>{[...new Set(linhas.map((l) => gccDe(l.cc)))].sort().map((g) => <option key={g} value={g}>{g}</option>)}</select></label></div>
        <p className="nota"><b>Projetado I</b>: custo de 30 dias do planejamento (referência de preço). <b>Projetado II</b>: custo que o planejamento teria para produzir o que a obra produziu no mês (eficiência).
          Diferença = Realizado − Projetado II. Clique numa linha para ver os lançamentos e justificar.
          <b> Decomposição:</b> Realizado − Projetado I = efeito produção (Projetado II − Projetado I: produziu-se mais ou menos que 30 dias de plano) + diferença contra o Projetado II (preço, consumo e o que não foi explicado). O efeito de preço por recurso está detalhado mais abaixo.</p>
        <div className="rolagem"><table>
          <thead><tr><th>Serviço → Grupo → Centro de custo</th><th className="dir">Realizado</th><th className="dir">Projetado I</th><th className="dir">Projetado II</th><th className="dir" title="Realizado − Projetado II: o que não se explica pela quantidade produzida (preço, consumo, eficiência e o que ficou sem explicação)">Diferença R$<br /><small>preço, consumo e indefinido</small></th><th className="dir">%</th><th className="dir" title="Preço praticado × preço do plano, vezes a quantidade real: vem da análise de preço logo abaixo">Δ custo unitário</th><th className="dir" title="Nas linhas com análise de preço, o que sobra da diferença depois do preço: consumo e eficiência">Δ produtividade</th><th className="dir" title="Linhas sem dado físico ligado ao plano: a diferença fica sem explicação automática e pede justificativa">Δ indefinido</th><th className="dir" title="Projetado II − Projetado I: quanto do desvio vem de ter produzido mais ou menos que 30 dias de plano">Efeito produção<br /><small>Δ quantidade</small></th><th className="dir" title="Realizado − Projetado I">Realizado − PI</th><th>Justificativa</th></tr></thead>
          <tbody>
            {[...new Set(vis.map((l) => l.servico))].sort((a, b) => ordServ(a) - ordServ(b)).flatMap((sv) => {
              const ls = vis.filter((l) => l.servico === sv)
              return [<tr key={sv} className="nivel0"><td>{sv} · {servicos.find((x) => x.codigo === sv)?.nome}</td><Cel l={tot(ls)} /><td /></tr>,
                ...[...new Set(ls.map((l) => gccDe(l.cc)))].sort().flatMap((g) => {
                  const lg = ls.filter((l) => gccDe(l.cc) === g)
                  return [<tr key={sv + g} className="nivel1"><td>{g}</td><Cel l={tot(lg)} /><td /></tr>,
                    ...lg.sort((a, b) => a.cc.localeCompare(b.cc)).map((l) => <tr key={sv + l.cc} className="nivel2 clicavel" onClick={() => { setDet(l); setTxt('') }}>
                      <td>{l.cc} · {ccs.find((c) => c.codigo === l.cc)?.nome}{l.auto && <small className="nota"> (automático sobre o faturamento)</small>}</td><Cel l={l} />
                      <td>{justDe(l).length ? <Selo tom="ok">justificado</Selo> : exige(l) ? <Selo tom="ruim">exige justificativa</Selo> : ''}</td></tr>)]
                })]
            })}
            {(fS || fG) && <tr className="total"><td>Subtotal do filtro{fS ? ' · ' + fS : ''}{fG ? ' · ' + fG : ''}</td><Cel l={tot(vis)} /><td /></tr>}
            <tr className="total"><td>Custo total{fS || fG ? ' da obra no mês' : ''}</td><Cel l={T} /><td /></tr>
            <tr className="total"><td>Faturamento</td><td className="dir">{brl(fatReal)}</td><td className="dir">{brl(fatP1)}</td><td className="dir">{brl(fatP2)}</td><td className="dir">{brl(fatReal - fatP2)}</td><td /><td /><td /><td /><td className="dir">{brl(fatP2 - fatP1)}</td><td className="dir">{brl(fatReal - fatP1)}</td><td /></tr>
            <tr className="total"><td>Resultado</td><td className="dir">{brl(fatReal - T.real)}</td><td className="dir">{brl(fatP1 - T.p1)}</td><td className="dir">{brl(fatP2 - T.p2)}</td><td /><td /><td /><td /><td /><td /><td /><td /></tr>
            <tr><td>Margem</td><td className="dir">{fatReal ? pct((fatReal - T.real) / fatReal * 100) : '—'}</td><td className="dir">{fatP1 ? pct((fatP1 - T.p1) / fatP1 * 100) : '—'}</td><td className="dir">{fatP2 ? pct((fatP2 - T.p2) / fatP2 * 100) : '—'}</td><td /><td /><td /><td /><td /><td /><td /><td /></tr>
          </tbody>
        </table></div>
      </section>

      <RdGrupos comp={comp} />
      <div className="cartoes" style={{ gridTemplateColumns: 'repeat(auto-fit, minmax(340px, 1fr))' }}>
        <section className="bloco"><div className="bloco-topo"><h3>Produção do mês e dias equivalentes</h3></div>
          <table><thead><tr><th>Serviço</th><th className="dir">Plano/dia</th><th className="dir">Plano em 30 dias</th><th className="dir">Produzido</th><th className="dir">Dias equivalentes</th><th className="dir">Dias com produção</th><th className="dir">Média por dia</th><th className="dir">Eficiência</th><th className="dir">Saldo do plano</th></tr></thead><tbody>
            {produtivos.map((s) => <tr key={s.id}><td>{s.servico}</td><td className="dir">{num(s.producao_dia)} {s.unidade}</td><td className="dir">{num(s.producao_30d)}</td><td className="dir">{num(prodReal(s))}</td>
              <td className="dir">{num(prodReal(s) / s.producao_30d * 30, 2)}</td>{(() => { const dias = new Set(dados.prod.filter((p) => p.servico === s.servico).map((p) => p.data)).size; const med = dias ? prodReal(s) / dias : null; const ef = med != null && Number(s.producao_dia) ? med / s.producao_dia * 100 : null
                return <><td className="dir">{dias}</td><td className="dir">{med == null ? '—' : num(med)}</td><td className="dir">{ef == null ? '—' : <Selo tom={ef >= 100 ? 'ok' : ef >= 85 ? 'alerta' : 'ruim'}>{pct(ef)}</Selo>}</td><td className="dir">{num(Number(s.quantidade) - prodReal(s))}</td></> })()}</tr>)}
            {!produtivos.length && <tr><td colSpan="9" className="vazio">Sem serviços produtivos no planejamento.</td></tr>}
          </tbody></table></section>
        <section className="bloco"><div className="bloco-topo"><h3>Maiores desvios do mês</h3></div>
          {[['Maiores estouros (gastou mais que o Projetado II)', estouros], ['Maiores economias', economias]].map(([t, lista]) => <div key={t}><h4>{t}</h4>
            <table><tbody>{lista.map((l) => <tr key={l.servico + l.cc} className="clicavel" onClick={() => setDet(l)}><td>{l.servico} · {l.cc} {ccs.find((c) => c.codigo === l.cc)?.nome}</td><td className={'dir ' + (l.d > 0 ? 'neg' : 'pos')}>{brl(l.d)}</td></tr>)}
              {!lista.length && <tr><td className="vazio">Nenhum.</td></tr>}</tbody></table></div>)}</section>
      </div>

      <section className="bloco">
        <div className="bloco-topo"><h3>Projetado I · preço planejado × praticado por recurso</h3>{Math.abs(efeitoPreco) > 0.005 && <Selo tom={efeitoPreco > 0 ? 'ruim' : 'ok'}>efeito de preço no mês: {brl(efeitoPreco)}</Selo>}</div>
        <p className="nota">Mostra se a obra está pagando mais ou menos do que o planejado pelo mesmo recurso. Diferença = (preço praticado − preço planejado) × quantidade praticada no mês. O preço praticado vem das compras do insumo, da medição do equipamento e da folha da função; para isso cada recurso do plano precisa estar vinculado ao cadastro.</p>
        <div className="rolagem"><table>
          <thead><tr><th>Serviço</th><th>Recurso do planejamento</th><th>Vinculado a</th><th className="dir">Preço planejado</th><th className="dir">Preço praticado</th><th className="dir">Quantidade praticada</th><th className="dir">Diferença por preço</th><th /></tr></thead>
          <tbody>{dados.precos.map((r) => <tr key={r.plan_recurso_id}><td>{r.servico}</td><td>{r.descricao}<br /><small className="nota">{r.cc}</small></td>
            <td>{r.vinculo || <Selo tom="alerta">sem vínculo</Selo>}</td><td className="dir">{brl(r.preco_plan)}{r.unidade && <small className="nota"> /{r.unidade}</small>}</td>
            <td className="dir">{r.preco_prat != null ? brl(r.preco_prat) : r.vinculo ? <small className="nota">sem movimento no mês</small> : '—'}</td><td className="dir">{r.qtd_prat != null ? num(r.qtd_prat, 2) : '—'}</td>
            <td className={'dir ' + (r.diferenca > 0.005 ? 'neg' : r.diferenca < -0.005 ? 'pos' : '')}>{r.diferenca != null ? <b>{brl(r.diferenca)}</b> : '—'}</td>
            <td className="acoes">{eh('diretor', 'engenheiro', 'controller') && <button data-grava className="link" onClick={() => vincular(r)}>{r.vinculo ? 'Trocar vínculo' : 'Vincular'}</button>}</td></tr>)}
            {!dados.precos.length && <tr><td colSpan="8" className="vazio">{plano ? 'O planejamento não tem recursos de material, equipamento, mão de obra ou terceiros para comparar.' : 'Sem planejamento aprovado neste ano.'}</td></tr>}
            {dados.precos.some((r) => r.diferenca != null) && <tr className="total"><td colSpan="6">Efeito de preço no mês (positivo = pagou mais caro que o plano)</td><td className="dir">{brl(efeitoPreco)}</td><td /></tr>}</tbody>
        </table></div>
        <p className="nota">A mão de obra compara o custo mensal por pessoa da função com o equivalente mensal do plano, e só aparece para o diretor e o engenheiro.</p>
      </section>

      <MedicoesDoMes comp={comp} />
      <RdAno ano={ano} mesAte={Number(mes.slice(5, 7))} />

      {A && <section className="bloco">
        <div className="bloco-topo"><h3>{ano} mês a mês</h3></div>
        <div className="rolagem"><table>
          <thead><tr><th />{MESES.map((m, i) => <th key={m} className="dir">{m}{mesesAno[i]?.fechado ? <> <Selo tom="ok">fechado</Selo></> : ''}</th>)}<th className="dir">Ano</th></tr></thead>
          <tbody>
            <tr className="nivel1"><td>Faturamento</td>{mesesAno.map((x) => <td key={x.mes} className="dir">{Number(x.faturamento) ? num(x.faturamento, 0) : ''}</td>)}<td className="dir">{num(soma(mesesAno, (x) => x.faturamento), 0)}</td></tr>
            {servsAno.map((sv) => <tr key={sv}><td style={{ paddingLeft: 22 }}>{sv}</td>{MESES.map((_, i) => <td key={i} className={'dir' + (custoServ(sv, i + 1) ? ' clicavel' : '')} title={custoServ(sv, i + 1) ? 'Abrir os lançamentos de origem' : undefined} onClick={() => custoServ(sv, i + 1) && setOrig({ titulo: `${sv} · ${MESES[i]} de ${ano}`, servicos: [sv], mes: `${ano}-${String(i + 1).padStart(2, '0')}-01` })}>{custoServ(sv, i + 1) ? num(custoServ(sv, i + 1), 0) : ''}</td>)}<td className="dir">{num(soma(A.servicos.filter((x) => x.servico === sv), (x) => x.valor), 0)}</td></tr>)}
            <tr><td style={{ paddingLeft: 22 }}>Adm. central e impostos</td>{mesesAno.map((x) => <td key={x.mes} className="dir">{Number(x.adm_central) + Number(x.impostos) ? num(Number(x.adm_central) + Number(x.impostos), 0) : ''}</td>)}<td className="dir">{num(soma(mesesAno, (x) => Number(x.adm_central) + Number(x.impostos)), 0)}</td></tr>
            <tr className="nivel1"><td>Custo</td>{mesesAno.map((x) => <td key={x.mes} className="dir">{Number(x.custo) ? num(x.custo, 0) : ''}</td>)}<td className="dir">{num(soma(mesesAno, (x) => x.custo), 0)}</td></tr>
            <tr className="total"><td>Resultado</td>{mesesAno.map((x) => { const r = x.faturamento - x.custo; return <td key={x.mes} className={'dir ' + (r < -0.005 ? 'neg' : '')}>{Number(x.faturamento) || Number(x.custo) ? num(r, 0) : ''}</td> })}<td className="dir">{num(soma(mesesAno, (x) => x.faturamento - x.custo), 0)}</td></tr>
            <tr><td>Margem</td>{mesesAno.map((x) => <td key={x.mes} className="dir">{Number(x.faturamento) ? pct((x.faturamento - x.custo) / x.faturamento * 100) : ''}</td>)}<td className="dir">{soma(mesesAno, (x) => x.faturamento) ? pct(soma(mesesAno, (x) => x.faturamento - x.custo) / soma(mesesAno, (x) => x.faturamento) * 100) : ''}</td></tr>
            <tr><td>Resultado acumulado</td>{(() => { let a = 0; return mesesAno.map((x) => { a += x.faturamento - x.custo; return <td key={x.mes} className={'dir ' + (a < -0.005 ? 'neg' : '')}>{num(a, 0)}</td> }) })()}<td /></tr>
          </tbody>
        </table></div>
        <p className="nota">Valores em reais, sem centavos. O custo de cada mês inclui a taxa de administração central e os impostos sobre o faturamento. Clique no valor de um serviço num mês para ver os lançamentos de origem.</p>
        {orig && <OrigemCustos titulo={orig.titulo} servicos={orig.servicos} obras={[obra.id]} ini={orig.mes} fim={orig.mes} onClose={() => setOrig(null)} />}
      </section>}

      {det && <Modal titulo={`${det.servico} · ${det.cc} ${ccs.find((c) => c.codigo === det.cc)?.nome || ''} · ${mesBR(comp)}`} onClose={() => { setDet(null); setRec(null) }} largo>
        <div className="linha"><span>Realizado <b>{brl(det.real)}</b></span><span>Projetado I <b>{brl(det.p1)}</b></span><span>Projetado II <b>{brl(det.p2)}</b></span><span>Diferença <b>{brl(det.real - det.p2)}</b></span></div>
        <div className="rolagem"><table>
          <thead><tr><th>Data</th><th>Origem</th><th>Fornecedor / documento</th><th>Descrição</th><th className="dir">Qtd</th><th className="dir">Preço</th><th className="dir">Valor</th><th>Lançado por</th><th /></tr></thead>
          <tbody>{lancs.map((c) => <tr key={c.id}><td>{dataBR(c.data)}</td><td>{c.origem}{c.pendente && <> <Selo tom="alerta">pendente</Selo></>}{String(c.documento || '').startsWith('DGP ') && <> <Selo tom="azul">DGP{fechado ? ' · pós-fechamento' : ''}</Selo></>}</td><td>{[c.fornecedor, c.documento].filter(Boolean).join(' · ') || '—'}</td>
            <td>{c.descricao}</td><td className="dir">{num(c.quantidade, 4)}</td><td className="dir">{brl(c.valor_unit)}</td><td className="dir">{brl(c.valor)}</td><td>{c.lancado_por || '—'}</td>
            <td className="acoes">{c.anexo_path && <button className="link" onClick={() => abrirAnexo(c)}>NF</button>}
              {c.origem === 'compra' && eh('diretor', 'engenheiro', 'controller') && <button data-grava className="link" onClick={() => setRec({ id: c.id, servico: c.servico, cc: c.cc, motivo: '' })}>Reclassificar</button>}
              {c.origem === 'compra' && eh('diretor', 'engenheiro', 'controller') && <button data-grava className="link" onClick={() => mudarMes(c)}>Mudar de mês</button>}</td></tr>)}
            {!lancs.length && <tr><td colSpan="9" className="vazio">{det.auto ? 'Linha calculada automaticamente sobre o faturamento do mês: a taxa de administração central pelo planejamento e os impostos pelo módulo de impostos.' : 'Nenhum lançamento nesta linha.'}</td></tr>}</tbody>
        </table></div>
        {rec && <form className="form" onSubmit={reclassificar}>
          <h4 className="cheio">Reclassificar lançamento {fechado && '(mês fechado: só o diretor)'}</h4>
          <label><span>Serviço</span><select value={rec.servico} onChange={(e) => setRec({ ...rec, servico: e.target.value })}>{servicos.map((s) => <option key={s.codigo}>{s.codigo}</option>)}</select></label>
          <label><span>CC</span><select value={rec.cc} onChange={(e) => setRec({ ...rec, cc: e.target.value })}>{ccs.map((c) => <option key={c.codigo} value={c.codigo}>{c.codigo} · {c.nome}</option>)}</select></label>
          <label className="cheio"><span>Justificativa *</span><input required value={rec.motivo} onChange={(e) => setRec({ ...rec, motivo: e.target.value })} /></label>
          <div className="form-acoes"><button type="button" className="sec" onClick={() => setRec(null)}>Cancelar</button><button data-grava>Reclassificar</button></div>
        </form>}
        <h4>Justificativas do mês</h4>
        {justDe(det).map((j) => <p key={j.id}><b>{j.usuario_nome}</b> em {dataHora(j.em)}: {j.texto}</p>)}
        {!justDe(det).length && <p className="nota">Nenhuma justificativa registrada.{exige(det) ? ' Esta linha exige justificativa para fechar o mês.' : ''}</p>}
        {eh('diretor', 'engenheiro') && <div className="linha"><input data-edita style={{ flex: 1 }} placeholder="Ex.: compra acima do consumo para estoque de segurança" value={txt} onChange={(e) => setTxt(e.target.value)} aria-label="Nova justificativa" />
          <button data-grava disabled={!txt.trim()} onClick={justificar}>Registrar justificativa</button></div>}
      </Modal>}
    </>
  )
}
