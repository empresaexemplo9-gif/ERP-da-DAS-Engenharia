import { useEffect, useState } from 'react'
import { sb, q } from '../lib/sb'
import { Crud } from '../lib/Crud'
import { useDados, Erro, Carregando, Selo, Modal, brl, num, pct, dataBR, mesBR, hojeISO, fimDoMes, soma, tentar, perguntar, confirmar } from '../lib/util'
import { baixarExcel } from '../lib/xlsx'
import { useApp } from '../App'
import { todos } from './Colaboradores'
import { abasDe, abaValida } from '../lib/ferramentas'

const REF = { cafe: 'Café', almoco: 'Almoço', lanche: 'Lanche', jantar: 'Jantar' }
const ORD = ['cafe', 'almoco', 'lanche', 'jantar']

// Conferência de alimentação: o que o ponto marcou × o que o fornecedor cobrou na NF.
export default function Alimentacao() {
  const { obra, eh } = useApp()
  const edita = eh('diretor', 'dp', 'adm')
  const abas = abasDe('alimentacao'); const [abaEsc, setAba] = useState('conf'); const aba = abaValida(abas, abaEsc); const [ini, setIni] = useState(''); const [fim, setFim] = useState(''); const [det, setDet] = useState(null)
  useEffect(() => { (async () => {
    try { const c = await q(sb.rpc('ponto_competencia', { p_obra: obra.id, p_data: hojeISO() })); const p = await q(sb.rpc('ponto_periodo', { p_obra: obra.id, p_comp: c })); const r = Array.isArray(p) ? p[0] : p; setIni(r.ini); setFim(r.fim) }
    catch { setIni(hojeISO().slice(0, 8) + '01'); setFim(hojeISO()) } })() }, [obra.id])
  const { dados, erro, recarregar } = useDados(async () => {
    if (!ini || !fim || fim < ini) return null
    const [taxas, mapa, nfs, forn, equipes, just, rateio, cfg] = await Promise.all([
      sb.from('alim_taxas').select('*').eq('obra_id', obra.id).gte('data', ini).lte('data', fim).order('data').then((r) => r.data || []),
      todos(() => sb.rpc('alim_mapa', { p_obra: obra.id, p_ini: ini, p_fim: fim }).order('data').order('refeicao').order('equipe').order('fornecedor_id').order('preco')), q(sb.rpc('alim_nfs', { p_obra: obra.id })),   // o mapa de período longo passa de 1.000 linhas: busca todas
      todos(() => sb.from('fornecedores').select('id, razao').order('razao').order('id')), q(sb.from('equipes').select('id, nome').eq('obra_id', obra.id).order('nome')),
      q(sb.from('alim_nf').select('compra_id, justificativa').eq('obra_id', obra.id)), q(sb.rpc('alim_rateio', { p_obra: obra.id, p_ini: ini, p_fim: fim })),
      q(sb.from('ponto_config').select('alim_tolerancia_pct').eq('obra_id', obra.id).maybeSingle())])
    return { mapa, nfs: nfs.map((n) => ({ ...n, justificativa: just.find((j) => j.compra_id === n.compra_id)?.justificativa })), forn, equipes, rateio, taxas, tol: Number(cfg?.alim_tolerancia_pct ?? 5) }
  }, [obra.id, ini, fim])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />

  // uma linha por fornecedor (ou "sem fornecedor"), com as quantidades por refeição e as NFs que cobrem o período
  const chaves = [...new Set([...dados.mapa.map((m) => m.fornecedor_id || ''), ...dados.nfs.filter((n) => n.ini && n.ini <= fim && n.fim >= ini).map((n) => n.fornecedor_id)])]
  const linhas = chaves.map((id) => {
    const ms = dados.mapa.filter((m) => (m.fornecedor_id || '') === id); const nfs = dados.nfs.filter((n) => n.fornecedor_id === id && n.ini && n.ini <= fim && n.fim >= ini)
    const nome = id ? (ms[0]?.fornecedor || dados.forn.find((f) => f.id === id)?.razao) : null
    const taxa = soma(dados.taxas.filter((t) => t.fornecedor_id === id && t.autorizado_em), (t) => t.valor)
    const esperado = soma(ms, (m) => m.valor) + taxa; const nf = soma(nfs, (n) => n.valor)
    return { id, nome, ms, nfs, qtd: Object.fromEntries(ORD.map((r) => [r, soma(ms.filter((m) => m.refeicao === r), (m) => m.qtd)])), esperado, nf, dif: nf - esperado }
  }).sort((a, b) => (a.id ? 0 : 1) - (b.id ? 0 : 1) || (a.nome || '').localeCompare(b.nome || ''))
  const semForn = linhas.find((l) => !l.id)
  const soltas = dados.nfs.filter((n) => !n.ini)

  const vincular = async (n) => {
    const r = await perguntar(`Período da ${n.documento}`, [{ k: 'ini', label: 'Refeições de', type: 'date', req: true, def: ini }, { k: 'fim', label: 'até', type: 'date', req: true, def: fim }, { k: 'obs', label: 'Observação', type: 'textarea' }],
      { msg: `${n.fornecedor} · emitida em ${dataBR(n.data_emissao)} · ${brl(n.valor)}. Informe o período de refeições que esta nota cobra; ela passa a ser comparada com o que o ponto marcou nesse período.`, ok: 'Vincular' })
    if (!r) return
    tentar(() => q(sb.from('alim_nf').upsert({ compra_id: n.compra_id, obra_id: obra.id, ini: r.ini, fim: r.fim, obs: r.obs || null })), recarregar, 'Nota vinculada ao período.')
  }
  const justificar = async (n) => { const r = await perguntar(`Justificar a ${n.documento}`, [{ k: 'j', label: 'Por que a nota está acima do apurado no ponto', type: 'textarea', req: true, def: n.justificativa || '' }],
    { msg: 'Sem justificativa, a nota acima do apurado (mais a tolerância da obra) não passa na aprovação da compra.', ok: 'Registrar' }); if (!r) return
    tentar(() => q(sb.from('alim_nf').update({ justificativa: r.j }).eq('compra_id', n.compra_id)), recarregar, 'Justificativa registrada.') }
  const novaTaxa = async () => { const r = await perguntar('Taxa de entrega de refeições', [{ k: 'fornecedor_id', label: 'Fornecedor', req: true, options: dados.forn.map((f) => ({ v: f.id, l: f.razao })) }, { k: 'data', label: 'Dia da entrega', type: 'date', req: true, def: fim < hojeISO() ? fim : hojeISO() },
    { k: 'valor', label: 'Valor da taxa (R$)', type: 'number', req: true }, { k: 'motivo', label: 'Motivo', type: 'textarea', req: true }], { msg: 'A taxa só entra no valor esperado da nota depois de autorizada pelo ADM da obra, pelo engenheiro ou pelo diretor.', ok: 'Registrar' }); if (!r) return
    tentar(() => q(sb.from('alim_taxas').insert({ obra_id: obra.id, fornecedor_id: r.fornecedor_id, data: r.data, valor: Number(r.valor), motivo: r.motivo })), recarregar, 'Taxa registrada: aguardando autorização.') }
  const desvincular = async (n) => (await confirmar(`A ${n.documento} deixa de ser comparada com as refeições de ${dataBR(n.ini)} a ${dataBR(n.fim)}.`, { titulo: 'Desfazer vínculo', ok: 'Desfazer' })) &&
    tentar(() => q(sb.from('alim_nf').delete().eq('compra_id', n.compra_id)), recarregar, 'Vínculo desfeito.')
  const exportar = () => baixarExcel(`alimentacao_${obra.codigo}_${ini}_a_${fim}`, ['Fornecedor', 'Data', 'Equipe', 'Refeição', 'Quantidade', 'Preço', 'Valor'],
    [...dados.mapa].sort((a, b) => (a.fornecedor || 'zz').localeCompare(b.fornecedor || 'zz') || a.data.localeCompare(b.data)).map((m) => [m.fornecedor || 'Sem fornecedor definido', dataBR(m.data), m.equipe || 'Sem equipe', REF[m.refeicao], m.qtd, m.preco == null ? '' : Number(m.preco), Number(m.valor)]))
  const optForn = dados.forn.map((f) => ({ v: f.id, l: f.razao })); const optEq = dados.equipes.map((e) => ({ v: e.id, l: e.nome }))

  return (
    <>
      <div className="abas">{abas.map(([id, l]) => <button key={id} className={aba === id ? 'ativo' : ''} onClick={() => setAba(id)}>{l}</button>)}</div>
      {aba === 'conf' && <>
        <section className="bloco">
          <div className="bloco-topo"><h3>Refeições marcadas no ponto × nota do fornecedor · {obra.codigo}</h3>
            <label className="linha">De <input type="date" value={ini} onChange={(e) => e.target.value && setIni(e.target.value)} aria-label="Início do período" /></label>
            <label className="linha">até <input type="date" value={fim} onChange={(e) => e.target.value && setFim(e.target.value)} aria-label="Fim do período" /></label>
            <button className="sec" onClick={exportar} disabled={!dados.mapa.length}>Exportar mapa</button><button className="sec" onClick={() => window.print()}>Imprimir</button></div>
          <div className="cartoes">
            <div className="kpi"><span>Refeições no período</span><b>{soma(dados.mapa, (m) => m.qtd)}</b></div>
            <div className="kpi"><span>Valor pelo ponto</span><b>{brl(soma(linhas, (l) => l.esperado))}</b></div>
            <div className="kpi"><span>Notas vinculadas</span><b>{brl(soma(linhas, (l) => l.nf))}</b></div>
            <div className={'kpi' + (semForn ? ' destaque' : '')}><span>Sem fornecedor definido</span><b>{semForn ? soma(semForn.ms, (m) => m.qtd) : 0}</b><small>refeições</small></div>
          </div>
          {semForn && <p className="aviso">Há refeições marcadas no ponto sem fornecedor e preço definidos para a data e a equipe. Cadastre a regra em “Fornecedores e preços”.</p>}
          <div className="rolagem"><table>
            <thead><tr><th>Fornecedor</th>{ORD.map((r) => <th key={r} className="dir">{REF[r]}</th>)}<th className="dir">Valor pelo ponto</th><th>Notas do período</th><th className="dir">Cobrado</th><th className="dir">Diferença</th><th /></tr></thead>
            <tbody>{linhas.map((l) => <tr key={l.id || 'sem'}>
              <td>{l.nome || <Selo tom="alerta">Sem fornecedor definido</Selo>}</td>{ORD.map((r) => <td key={r} className="dir">{l.qtd[r] || ''}</td>)}
              <td className="dir">{l.id ? brl(l.esperado) : '—'}</td>
              <td>{l.nfs.length ? l.nfs.map((n) => <div key={n.compra_id}>{n.documento} <small className="nota">({dataBR(n.ini).slice(0, 5)} a {dataBR(n.fim).slice(0, 5)})</small>{edita && <> <button data-grava className="link" onClick={() => desvincular(n)}>desfazer</button> <button data-grava className="link" title="Divide os itens da nota entre os serviços pelas refeições do período. Só enquanto a compra não seguiu para aprovação." onClick={() => tentar(async () => { const k = await q(sb.rpc('alim_ratear_nota', { p_compra: n.compra_id })); return k }, recarregar, 'Nota dividida entre os serviços pelas refeições do período.')}>ratear por serviço</button> <button data-grava className="link" onClick={() => justificar(n)}>{n.justificativa ? 'justificada' : 'justificar'}</button></>}{n.justificativa && <><br /><small className="nota">{n.justificativa}</small></>}</div>) : l.id ? <small className="nota">nenhuma nota vinculada</small> : ''}</td>
              <td className="dir">{l.nfs.length ? brl(l.nf) : '—'}</td>
              <td className="dir">{l.nfs.length ? (Math.abs(l.dif) < 0.005 ? <Selo tom="ok">confere</Selo> : <Selo tom={l.dif > 0 ? 'ruim' : 'alerta'}>{l.dif > 0 ? '+' : '−'}{brl(Math.abs(l.dif))}</Selo>) : '—'}</td>
              <td className="acoes"><button className="link" onClick={() => setDet(l)}>Dia a dia</button></td></tr>)}
              {!linhas.length && <tr><td colSpan="10" className="vazio">Nenhuma refeição marcada no ponto neste período.</td></tr>}</tbody>
          </table></div>
          <p className="nota">Diferença positiva = o fornecedor cobrou mais do que o ponto registra. A quantidade vem das marcações de refeição do ponto diário; o preço e o fornecedor, da regra vigente na data para a equipe do colaborador.
            Nota vinculada que passe do apurado em mais de {num(dados.tol)}% só é aprovada em “Compras e NF” com justificativa registrada aqui.</p>
        </section>
        <section className="bloco"><div className="bloco-topo"><h3>Taxas de entrega no período</h3>{edita && <button data-grava className="sec" onClick={novaTaxa}>+ Taxa de entrega</button>}</div>
          <table><thead><tr><th>Dia</th><th>Fornecedor</th><th>Motivo</th><th className="dir">Valor</th><th>Autorização</th><th /></tr></thead>
            <tbody>{dados.taxas.map((t) => <tr key={t.id}><td>{dataBR(t.data)}</td><td>{dados.forn.find((f) => f.id === t.fornecedor_id)?.razao || '—'}</td><td>{t.motivo}<br /><small className="nota">{t.criado_por}</small></td><td className="dir">{brl(t.valor)}</td>
              <td>{t.autorizado_em ? <Selo tom="ok">autorizada por {t.autorizado_por}</Selo> : <Selo tom="alerta">aguardando autorização</Selo>}</td>
              <td className="acoes">{!t.autorizado_em && eh('adm', 'engenheiro', 'diretor') && <button data-grava className="link" onClick={() => tentar(() => q(sb.rpc('alim_taxa_autorizar', { p_id: t.id })), recarregar, 'Taxa autorizada.')}>Autorizar</button>}
                {!t.autorizado_em && edita && <button data-grava className="link perigo" onClick={() => tentar(() => q(sb.rpc('excluir_com_motivo', { p_tabela: 'alim_taxas', p_id: t.id, p_motivo: 'Taxa de entrega lançada por engano (ainda não autorizada)' })), recarregar)}>Excluir</button>}</td></tr>)}
              {!dados.taxas.length && <tr><td colSpan="6" className="vazio">Nenhuma taxa de entrega neste período.</td></tr>}</tbody></table>
          <p className="nota">A taxa autorizada soma ao “valor pelo ponto” do fornecedor e à conta da trava de aprovação da nota.</p>
        </section>
        <section className="bloco"><div className="bloco-topo"><h3>Rateio das refeições do período por serviço</h3></div>
          <div className="rolagem"><table><thead><tr><th>Serviço</th><th className="dir">Refeições</th><th className="dir">Valor</th><th className="dir">% do período</th></tr></thead>
            <tbody>{dados.rateio.map((r) => <tr key={r.servico}><td>{r.servico}</td><td className="dir">{r.qtd}</td><td className="dir">{brl(r.valor)}</td><td className="dir">{pct(r.pct)}</td></tr>)}
              {!dados.rateio.length && <tr><td colSpan="4" className="vazio">Nenhuma refeição marcada no período.</td></tr>}</tbody></table></div>
          <p className="nota">O serviço é aquele em que cada colaborador trabalhou no dia. Na nota vinculada ao período, “ratear por serviço” aplica estes percentuais aos itens da compra enquanto ela ainda não seguiu para aprovação.</p>
        </section>
        <section className="bloco"><div className="bloco-topo"><h3>Notas de alimentação ainda sem período</h3></div>
          <div className="rolagem"><table>
            <thead><tr><th>Documento</th><th>Fornecedor</th><th>Emissão</th><th className="dir">Valor de alimentação</th><th /></tr></thead>
            <tbody>{soltas.map((n) => <tr key={n.compra_id}><td>{n.documento}</td><td>{n.fornecedor}</td><td>{dataBR(n.data_emissao)}</td><td className="dir">{brl(n.valor)}</td>
              <td className="acoes">{edita && <button data-grava className="link" onClick={() => vincular(n)}>Vincular ao período</button>}</td></tr>)}
              {!soltas.length && <tr><td colSpan="5" className="vazio">Todas as notas de alimentação lançadas em “Compras e NF” já estão vinculadas a um período.</td></tr>}</tbody>
          </table></div>
          <p className="nota">Entram aqui as notas com itens nos centros de custo de alimentação. A nota continua seguindo a aprovação normal de compras; o vínculo serve só para a conferência.</p>
        </section>
      </>}
      {aba === 'pedido' && <Pedido obra={obra} edita={edita} />}
      {aba === 'regras' && <>
        <p className="aviso">Diga quem fornece cada refeição, a partir de quando e a que preço. Uma regra com equipe vale só para ela e prevalece sobre a regra geral; ao trocar de fornecedor ou de preço, encerre a regra antiga com a data final e crie outra.</p>
        <Crud table="alim_contratos" titulo={'Fornecedores de refeição de ' + obra.codigo} filter={{ obra_id: obra.id }} order="inicio" asc={false} podeEditar={edita} podeExcluir={edita} aoMudar={recarregar} cols={[
          { k: 'fornecedor_id', label: 'Fornecedor', type: 'select', req: true, options: optForn },
          { k: 'refeicao', label: 'Refeição', type: 'select', req: true, def: 'almoco', options: ORD.map((v) => ({ v, l: REF[v] })) },
          { k: 'equipe_id', label: 'Equipe', type: 'select', options: optEq, fmt: (v) => optEq.find((e) => e.v === v)?.l || 'Todas', dica: 'Em branco = todas as equipes.' },
          { k: 'preco', label: 'Preço unitário (R$)', type: 'money', req: true },
          { k: 'modalidade', label: 'Modalidade', type: 'select', req: true, def: 'marmitex', options: [{ v: 'marmitex', l: 'Marmitex' }, { v: 'mesa', l: 'Mesa (no restaurante)' }] },
          { k: 'sigla', label: 'Sigla', dica: 'Aparece no pedido do dia e na folha de ponto.' },
          { k: 'inicio', label: 'Vale a partir de', type: 'date', req: true }, { k: 'fim', label: 'Até', type: 'date', dica: 'Em branco = em vigor.', fmt: (v) => (v ? dataBR(v) : 'em vigor') }]} />
        <Crud table="alim_excecoes" titulo="Exceções de um dia" filter={{ obra_id: obra.id }} order="data" asc={false} podeEditar={edita} podeExcluir={edita} aoMudar={recarregar} vazio="Nenhuma exceção: vale sempre a regra acima." cols={[
          { k: 'data', label: 'Dia', type: 'date', req: true, def: hojeISO }, { k: 'refeicao', label: 'Refeição', type: 'select', req: true, def: 'almoco', options: ORD.map((v) => ({ v, l: REF[v] })) },
          { k: 'equipe_id', label: 'Equipe', type: 'select', options: optEq, fmt: (v) => optEq.find((e) => e.v === v)?.l || 'Todas', dica: 'Em branco = todas as equipes.' },
          { k: 'fornecedor_id', label: 'Quem fornece neste dia', type: 'select', req: true, options: optForn }, { k: 'preco', label: 'Preço unitário (R$)', type: 'money', req: true },
          { k: 'motivo', label: 'Motivo', req: true }, { k: 'criado_por', label: 'Lançado por', ro: true }]} />
      </>}
      {det && <Modal titulo={`Dia a dia · ${det.nome || 'Sem fornecedor definido'}`} onClose={() => setDet(null)}>
        <p className="nota">{obra.codigo} · {dataBR(ini)} a {dataBR(fim)}</p>
        <table><thead><tr><th>Data</th><th>Equipe</th><th>Refeição</th><th className="dir">Qtd.</th><th className="dir">Preço</th><th className="dir">Valor</th></tr></thead>
          <tbody>{[...det.ms].sort((a, b) => a.data.localeCompare(b.data) || ORD.indexOf(a.refeicao) - ORD.indexOf(b.refeicao)).map((m, i) => <tr key={i}><td>{dataBR(m.data)}</td><td>{m.equipe || '—'}</td><td>{REF[m.refeicao]}</td><td className="dir">{m.qtd}</td><td className="dir">{m.preco == null ? '—' : brl(m.preco)}</td><td className="dir">{m.preco == null ? '—' : brl(m.valor)}</td></tr>)}
            <tr className="total"><td colSpan="3">Total</td><td className="dir">{soma(det.ms, (m) => m.qtd)}</td><td /><td className="dir">{brl(det.esperado)}</td></tr></tbody></table>
        <div className="form-acoes"><button className="sec" onClick={() => window.print()}>Imprimir</button></div>
      </Modal>}
    </>
  )
}

// pedido do dia: quantas refeições pedir a cada fornecedor, por equipe, pronto para imprimir ou mandar
function Pedido({ obra, edita }) {
  const [dia, setDia] = useState(hojeISO())
  const { dados, erro } = useDados(() => q(sb.rpc('alim_pedido', { p_obra: obra.id, p_data: dia })), [obra.id, dia])
  // lista nominal para assinatura: escritório (indiretos) com os nomes; campo por equipe, com o encarregado
  const listaNominal = () => tentar(async () => {
    const [ls, ps] = await Promise.all([q(sb.rpc('alim_lista', { p_obra: obra.id, p_data: dia })), q(sb.rpc('alim_pedido', { p_obra: obra.id, p_data: dia }))])
    if (!ls.length) throw new Error('Nenhum colaborador ativo nesta data.')
    const esc = (x) => String(x ?? '').replace(/[&<>]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' }[c]))
    // uma lista por fornecedor, só com as refeições que ele fornece: escritório (indiretos) nominal à parte e campo por equipe
    const ESC = 'Escritório'; const grupo = (l) => (l.tipo === 'indireto' ? ESC : l.equipe)
    const regra = (eq, r) => ps.find((p) => (p.equipe || 'Sem equipe') === eq && p.refeicao === r)
    const forns = [...new Set(ps.map((p) => p.fornecedor))].sort(); if (ls.some((l) => !ORD.some((r) => regra(l.equipe, r)))) forns.push(null)
    const paginas = []
    for (const fo of forns) { const serve = (l) => (fo == null ? !ORD.some((r) => regra(l.equipe, r)) : ORD.some((r) => regra(l.equipe, r)?.fornecedor === fo))
      const gente = ls.filter(serve); const grupos = [...new Set(gente.map(grupo))].sort((a, b) => (a === ESC ? -1 : b === ESC ? 1 : a.localeCompare(b)))
      for (const g of grupos) { const pes = gente.filter((l) => grupo(l) === g); const refs = fo == null ? ORD : ORD.filter((r) => pes.some((l) => regra(l.equipe, r)?.fornecedor === fo))
        paginas.push({ fo, g, pes, refs, preco: refs.map((r) => { const x = pes.map((l) => regra(l.equipe, r)).find((y) => y && (fo == null || y.fornecedor === fo)); return x ? `${REF[r]} ${brl(x.preco)}` : null }).filter(Boolean).join(' · ') }) } }
    const html = `<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><title>Lista de alimentação</title><style>
      body{font:12px Arial,sans-serif;margin:18px;color:#000} h1{font-size:15px;margin:0 0 2px} h2{font-size:13px;margin:0 0 4px} .pg{page-break-after:always;margin-bottom:24px}
      table{width:100%;border-collapse:collapse;margin-top:6px} th,td{border:1px solid #000;padding:4px;height:24px} th{background:#eee;font-size:11px} td.s{width:120px}
      .av{border:1px solid #000;padding:6px;margin-top:8px;font-weight:bold} .ass{display:grid;grid-template-columns:repeat(2,1fr);gap:40px;margin-top:36px;text-align:center} .ass div{border-top:1px solid #000;padding-top:4px}
    </style></head><body>${paginas.map(({ fo, g, pes, refs, preco }) => `<div class="pg"><h1>EAR · DAS Engenharia · Lista diária de alimentação · ${fo == null ? 'sem fornecedor definido' : 'Fornecedor: ' + esc(fo)}</h1>
      <h2>${esc(obra.codigo)} · ${esc(obra.nome)} · ${dataBR(dia)} · ${g === ESC ? 'Escritório (indiretos)' : 'Equipe: ' + esc(g) + (pes[0].encarregado ? ' · Encarregado: ' + esc(pes[0].encarregado) : '')}</h2>
      <div>Item fornecido e preço combinado: ${preco || 'sem preço combinado para o dia'}</div>
      <table><thead><tr><th>Chapa</th><th>Colaborador</th><th>Função</th>${refs.map((r) => `<th>${REF[r]}<br>(assinatura)</th>`).join('')}</tr></thead><tbody>
      ${pes.map((l) => `<tr><td>${esc(l.chapa)}</td><td>${esc(l.nome)}</td><td>${esc(l.funcao || '')}</td>${refs.map(() => '<td class="s"></td>').join('')}</tr>`).join('')}</tbody></table>
      <div class="av">Atenção: consumo sem o nome e a assinatura do colaborador nesta lista não será pago ao fornecedor. Taxa de entrega só com autorização do ADM da obra.</div>
      <div class="ass"><div>${g === ESC ? 'Responsável do escritório' : 'Encarregado'}</div><div>Fornecedor</div></div></div>`).join('')}<script>window.onload=()=>window.print()</script></body></html>`
    const w = window.open('', '_blank'); if (!w) throw new Error('O navegador bloqueou a janela de impressão. Permita pop-ups para este site.')
    w.document.write(html); w.document.close() })
  const forn = dados ? [...new Set(dados.map((p) => p.fornecedor_id))] : []
  return (<section className="bloco"><div className="bloco-topo"><h3>Pedido de refeições de {dataBR(dia)} · {obra.codigo}</h3>
    <label className="linha">Dia <input type="date" value={dia} onChange={(e) => e.target.value && setDia(e.target.value)} aria-label="Dia do pedido" /></label><button className="sec" onClick={() => window.print()}>Imprimir</button><button className="sec" onClick={listaNominal}>Lista nominal para assinatura</button></div>
    <p className="nota">Quantidade pelo efetivo ativo de cada equipe na data; quem tem férias, afastamento, falta ou folga já lançada no ponto do dia fica fora. Vale a exceção do dia quando houver.</p>
    <Erro msg={erro} />{!dados && !erro && <Carregando />}
    {dados && !dados.length && <p className="vazio">Nenhum fornecedor de refeição definido para este dia. Cadastre em “Fornecedores e preços”.</p>}
    {forn.map((id) => { const ps = dados.filter((p) => p.fornecedor_id === id); const eqs = [...new Set(ps.map((p) => p.equipe || 'Sem equipe'))].sort()
      return <div key={id}><h4 style={{ margin: '10px 0 6px' }}>{ps[0].fornecedor}{ps[0].sigla ? ` (${ps[0].sigla})` : ''} · {ps[0].modalidade === 'mesa' ? 'mesa' : 'marmitex'}</h4>
        <div className="rolagem"><table><thead><tr><th>Equipe</th>{ORD.map((r) => <th key={r} className="dir">{REF[r]}</th>)}</tr></thead>
          <tbody>{eqs.map((e) => <tr key={e}><td>{e}</td>{ORD.map((r) => <td key={r} className="dir">{soma(ps.filter((p) => (p.equipe || 'Sem equipe') === e && p.refeicao === r), (p) => p.qtd) || ''}</td>)}</tr>)}
            <tr className="total"><td>Total</td>{ORD.map((r) => <td key={r} className="dir">{soma(ps.filter((p) => p.refeicao === r), (p) => p.qtd) || ''}</td>)}</tr></tbody></table></div></div> })}
    <Marmitas obra={obra} dia={dia} edita={edita} />
  </section>)
}

// marmitas entregues por equipe no dia (o que o fornecedor deixou) × refeições marcadas no ponto
function Marmitas({ obra, dia, edita }) {
  const { dados, erro, recarregar } = useDados(async () => {
    const [eqs, ms, conf, fechado] = await Promise.all([q(sb.from('equipes').select('id, nome').eq('obra_id', obra.id).eq('ativo', true).order('nome')), q(sb.from('alim_marmitas').select('*').eq('obra_id', obra.id).eq('data', dia)),
      q(sb.rpc('alim_marmitas_conf', { p_obra: obra.id, p_ini: dia, p_fim: dia })), q(sb.rpc('mes_fechado', { o: obra.id, d: dia }))])
    return { eqs, ms, conf, fechado }
  }, [obra.id, dia])
  if (erro) return <Erro msg={erro} />
  if (!dados || !dados.eqs.length) return null
  const reg = (e) => dados.ms.find((m) => m.equipe_id === e.id) || {}
  const marc = (e, r) => dados.conf.find((c) => c.equipe_id === e.id && c.refeicao === r)?.marcadas || 0
  // grava só a coluna digitada: quem passa de um campo ao outro com Tab não perde o valor anterior ainda em gravação
  const gravar = (e, r, v) => tentar(() => q(sb.from('alim_marmitas').upsert({ obra_id: obra.id, equipe_id: e.id, data: dia, [r]: Math.max(0, Math.round(Number(v) || 0)) }, { onConflict: 'equipe_id,data' })), recarregar)
  return (<><h4 style={{ margin: '16px 0 6px' }}>Marmitas entregues por equipe em {dataBR(dia)}</h4>
    <div className="rolagem"><table><thead><tr><th>Equipe</th>{ORD.map((r) => <th key={r} className="dir">{REF[r]}<br /><small>entregues / marcadas no ponto</small></th>)}</tr></thead>
      <tbody>{dados.eqs.map((e) => <tr key={e.id}><td>{e.nome}</td>{ORD.map((r) => { const q0 = reg(e)[r] || 0, m = marc(e, r); return <td key={r} className="dir">
        {edita && !dados.fechado ? <input data-edita type="number" min="0" step="1" style={{ width: 70, textAlign: 'right' }} defaultValue={q0 || ''} key={e.id + r + q0} onBlur={(ev) => Number(ev.target.value || 0) !== q0 && gravar(e, r, ev.target.value)} aria-label={`${REF[r]} ${e.nome}`} /> : q0 || ''}
        {' '}/ {m}{q0 !== m && (q0 > 0 || m > 0) && <> <Selo tom={q0 > m ? 'ruim' : 'alerta'}>{q0 > m ? '+' : '−'}{Math.abs(q0 - m)}</Selo></>}</td> })}</tr>)}</tbody></table></div>
    <p className="nota">{dados.fechado ? 'Mês fechado: as marmitas deste dia não podem mais ser alteradas. Para corrigir, o diretor reabre o mês na tela de fechamento.'
      : 'Lance o que o fornecedor entregou a cada equipe. A diferença para as refeições marcadas no ponto aparece ao lado e precisa ser explicada antes de pagar a nota.'}</p>
    <MapaMarmitas obra={obra} dia={dia} /></>)
}

// mapa de marmitas do mês por fornecedor: entregues × marcadas no ponto, com o valor pelo preço combinado
function MapaMarmitas({ obra, dia }) {
  const ini = dia.slice(0, 8) + '01', fim = fimDoMes(ini)
  const { dados, erro } = useDados(() => q(sb.rpc('alim_marmitas_mapa', { p_obra: obra.id, p_ini: ini, p_fim: fim })).catch((x) => { if (/schema cache|alim_marmitas_mapa/i.test(x.message)) return []; throw x }), [obra.id, ini])
  if (erro) return <Erro msg={erro} />
  if (!dados || !dados.some((r) => r.marmitas > 0)) return null
  return (<><h4 style={{ margin: '16px 0 6px' }}>Mapa de marmitas de {dataBR(ini).slice(3)} por fornecedor</h4>
    <table><thead><tr><th>Fornecedor</th><th>Refeição</th><th className="dir">Marmitas entregues</th><th className="dir">Marcadas no ponto</th><th className="dir">Diferença</th><th className="dir">Valor das marmitas</th><th className="dir">Valor pelo ponto</th></tr></thead>
      <tbody>{dados.map((r, i) => <tr key={i} className={r.marmitas !== r.pelo_ponto ? 'acima' : ''}><td>{r.fornecedor}</td><td>{REF[r.refeicao]}</td><td className="dir">{r.marmitas}</td><td className="dir">{r.pelo_ponto}</td><td className="dir">{r.marmitas - r.pelo_ponto || ''}</td><td className="dir">{brl(r.valor_marmitas)}</td><td className="dir">{brl(r.valor_ponto)}</td></tr>)}
        <tr className="total"><td colSpan="2">Total</td><td className="dir">{soma(dados, (r) => r.marmitas)}</td><td className="dir">{soma(dados, (r) => r.pelo_ponto)}</td><td /><td className="dir">{brl(soma(dados, (r) => r.valor_marmitas))}</td><td className="dir">{brl(soma(dados, (r) => r.valor_ponto))}</td></tr></tbody></table>
    <p className="nota">A nota do fornecedor é conferida pelo valor do ponto (com a tolerância da obra). Quando há marmitas lançadas e o valor delas difere do ponto além da tolerância, a nota do período não é aprovada até o acerto ou a justificativa.</p></>)
}

