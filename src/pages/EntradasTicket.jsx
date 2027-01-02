import { useState } from 'react'
import { sb, q } from '../lib/sb'
import { Crud } from '../lib/Crud'
import { Anexos } from '../lib/Anexos'
import { useDados, Erro, Carregando, Selo, num, brl, dataBR, hojeISO, fimDoMes, tentar, avisar, perguntar, confirmar } from '../lib/util'
import { useApp } from '../App'
import { LeituraIA, aplicarLeitura } from '../lib/LeituraIA'
import { ligada } from '../lib/ferramentas'

// campos do ticket lidos pela foto: as chaves iguais às colunas do lançamento entram na comparação foto × lançado
const TICKET_CAB = [{ k: 'ticket', l: 'Número do ticket' }, { k: 'data', l: 'Data', t: 'd' }, { k: 'quantidade', l: 'Quantidade (peso líquido ou volume)', t: 'n', d: 'o valor líquido, na unidade impressa no ticket' },
  { k: 'placa', l: 'Placa do caminhão' }, { k: 'motorista', l: 'Motorista' }, { k: 'fornecedor', l: 'Fornecedor (quem emitiu o ticket)' }, { k: 'material', l: 'Material' }]
const semAcento = (s) => String(s || '').toLowerCase().normalize('NFD').replace(/[^a-z0-9]/g, '')

const TRANSP = [{ v: 'fornecedor', l: 'Do fornecedor (material posto na obra)' }, { v: 'obra', l: 'Contratado pela obra (frete à parte)' }]
const MODAL = { momento: 'quantidade × km', viagem: 'por viagem', diaria: 'por diária', hora: 'por hora' }

// Entrada de material por ticket: a nota chega no fechamento e os tickets são juntados a ela.
// O ticket dá a entrada no estoque na data da entrega; a nota que recebeu tickets não entra de novo no saldo.
export function EntradasTicket({ obra, deps, ins, aoMudar }) {
  const { eh, servicos } = useApp()
  const pode = eh('diretor', 'engenheiro', 'controller', 'adm', 'adm_equip'), veValor = eh('diretor', 'engenheiro', 'controller', 'financeiro')
  const [mes, setMes] = useState(hojeISO().slice(0, 7)); const [n, setN] = useState(0); const [tk, setTk] = useState('')
  const ini = mes + '-01', fim = fimDoMes(ini)
  const mudou = () => { setN((x) => x + 1); aoMudar && aoMudar() }
  const [ia, setIa] = useState(false); const [pre, setPre] = useState(null); const [lidos, setLidos] = useState({})
  const { dados, erro } = useDados(async () => {
    const [forn, vts, eqs, pend, conf, frete, notas, doMes, sm] = await Promise.all([
      q(sb.from('fornecedores').select('id, razao').order('razao')),
      sb.from('veiculos_terceiros').select('placa, ativo').then((r) => r.data || []),
      sb.from('equipamentos').select('placa').eq('obra_id', obra.id).not('placa', 'is', null).then((r) => r.data || []),
      q(sb.from('entradas_material').select('id, data, fornecedor_id, insumo_id, quantidade').eq('obra_id', obra.id).is('compra_id', null).order('data')),
      q(sb.rpc('entradas_nota_conferencia', { p_obra: obra.id })),
      veValor ? q(sb.rpc('entradas_frete_resumo', { p_obra: obra.id, p_ini: ini, p_fim: fim })) : [],
      sb.from('compras').select('id, tipo_doc, numero, data_emissao, fornecedor_id, compra_itens(insumo_id, quantidade)').eq('obra_id', obra.id).not('status', 'in', '(cancelada)').order('data_emissao', { ascending: false }).limit(300).then((r) => r.data || []),
      q(sb.from('entradas_material').select('id, data, ticket').eq('obra_id', obra.id).gte('data', ini).lte('data', fim).order('data', { ascending: false })),
      sb.from('servico_materiais').select('servico, insumo_id').then((r) => r.data || [])])
    return { forn, vts, eqs, pend, conf, frete, notas, doMes, sm }
  }, [obra.id, mes, n])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const nomeF = (id) => dados.forn.find((f) => f.id === id)?.razao || '—'
  const insumo = (id) => ins.find((i) => i.id === id) || {}
  const un = (id) => insumo(id).unidade_consumo || insumo(id).unidade || ''
  // só os materiais ligados ao serviço escolhido e só os serviços que usam o material escolhido (Cadastros → Serviços); sem vínculo, a lista continua completa
  const matDe = (serv) => dados.sm.filter((x) => x.servico === serv).map((x) => x.insumo_id), servDe = (id) => dados.sm.filter((x) => x.insumo_id === id).map((x) => x.servico)
  const optIns = ins.map((i) => ({ v: i.id, l: `${i.codigo} · ${i.descricao} (${i.unidade_consumo || i.unidade})` })), optServ = servicos.map((s) => ({ v: s.codigo, l: s.codigo }))
  const trocaLista = (e, set, todos) => <button type="button" className="link" onClick={() => set({ ...e, __todosMat: !e.__todosMat })}>{todos ? 'Mostrar só os ligados' : 'Mostrar todos'}</button>
  const doc = (id) => { const c = dados.notas.find((x) => x.id === id); return c ? `${c.tipo_doc} ${c.numero}` : 'nota' }
  const placas = [...new Set([...dados.vts.filter((v) => v.ativo).map((v) => v.placa), ...dados.eqs.map((e) => e.placa)].filter(Boolean))].sort()
  // tickets ainda sem nota, por fornecedor e material
  const grupos = Object.values(dados.pend.reduce((a, t) => { const k = t.fornecedor_id + t.insumo_id; a[k] = a[k] || { fornecedor_id: t.fornecedor_id, insumo_id: t.insumo_id, n: 0, qtd: 0, de: t.data, ate: t.data }
    a[k].n++; a[k].qtd += Number(t.quantidade); if (t.data > a[k].ate) a[k].ate = t.data; return a }, {}))
  const juntar = async (g) => {
    const ns = dados.notas.filter((c) => c.fornecedor_id === g.fornecedor_id && (c.compra_itens || []).some((i) => i.insumo_id === g.insumo_id))
    if (!ns.length) return avisar('Não há nota deste fornecedor com este material. Lance a nota em “Compras e NF” e volte aqui para juntar os tickets.', 'erro')
    const r = await perguntar('Juntar tickets à nota', [{ k: 'compra', label: 'Nota', req: true, options: ns.map((c) => ({ v: c.id, l: `${c.tipo_doc} ${c.numero} · ${dataBR(c.data_emissao)}` })) }, { k: 'ate', label: 'Tickets entregues até', type: 'date', req: true, def: g.ate }],
      { msg: `${g.n} ticket(s) de ${insumo(g.insumo_id).descricao || 'material'} · ${nomeF(g.fornecedor_id)}: ${num(g.qtd, 4)} ${un(g.insumo_id)}. O custo vem da nota; a entrada no estoque continua na data de cada ticket.`, ok: 'Juntar' })
    r && tentar(() => q(sb.from('entradas_material').update({ compra_id: r.compra }).eq('obra_id', obra.id).eq('fornecedor_id', g.fornecedor_id).eq('insumo_id', g.insumo_id).is('compra_id', null).lte('data', r.ate)), mudou, 'Tickets juntados. Confira a diferença no quadro de notas.')
  }
  const soltar = async (c) => { if (await confirmar(`Soltar os ${c.tickets} ticket(s) de ${c.insumo} da ${c.documento}? A nota volta a dar a entrada no estoque na data de emissão.`, { titulo: 'Soltar tickets da nota', ok: 'Soltar' }))
    tentar(() => q(sb.from('entradas_material').update({ compra_id: null }).eq('compra_id', c.compra_id).eq('insumo_id', c.insumo_id)), mudou, 'Tickets soltos da nota.') }
  const soltarUm = (r) => tentar(() => q(sb.from('entradas_material').update({ compra_id: null }).eq('id', r.id)), mudou, 'Ticket solto da nota.')
  const distancia = (v, r) => (v == null ? '—' : <span title={r.dist_manual ? 'Distância informada à mão' : `Fornecedor até o trecho ${num(r.dist_forn_km, 2)} km + percurso no trecho ${num(r.dist_trecho_km, 3)} km + afastamento do depósito ${num(r.dist_afast_km, 3)} km`}>{num(v, 2)} km{r.dist_manual ? ' (informada)' : ''}</span>)
  const frete = (v, r) => (r.transporte !== 'obra' ? 'do fornecedor' : v != null ? brl(v) : ['diaria', 'hora'].includes(r.frete_modalidade) ? MODAL[r.frete_modalidade] : <Selo tom="alerta">sem preço</Selo>)
  // leitura do ticket por foto: abre o formulário já preenchido; fornecedor e material só são escolhidos quando o nome lido bate com o cadastro
  const usarLeitura = (d, leituraId, arquivo) => { const x = d.campos || {}; const fo = semAcento(x.fornecedor), ma = semAcento(x.material)
    const forn = fo ? dados.forn.find((f) => semAcento(f.razao) === fo) || dados.forn.find((f) => semAcento(f.razao).includes(fo) || fo.includes(semAcento(f.razao))) : null
    const mat = ma ? ins.find((i) => semAcento(i.descricao) === ma) || ins.find((i) => semAcento(i.descricao).includes(ma) || ma.includes(semAcento(i.descricao))) : null
    setLidos((l) => ({ ...l, [leituraId]: { dados: d, arquivo } })); setIa(false)
    if (x.data && x.data.slice(0, 7) !== mes) setMes(x.data.slice(0, 7))
    setPre({ n: Date.now(), valores: { ...(x.data ? { data: x.data } : {}), ticket: x.ticket || '', quantidade: x.quantidade || '', placa: String(x.placa || '').toUpperCase(), motorista: x.motorista || '', fornecedor_id: forn?.id || '', insumo_id: mat?.id || '', __leitura: leituraId } })
    avisar('Leitura aplicada. Confira os dados, complete o depósito e o serviço e salve.', 'ok') }
  // ticket gravado a partir de uma leitura: liga a leitura ao lançamento e guarda a foto junto do ticket
  const aposInserir = async (row, ed) => { const l = ed.__leitura && lidos[ed.__leitura]; if (!l) return
    await aplicarLeitura(ed.__leitura, l.dados, 'entradas_material', row.id)
    if (l.arquivo) { const p = `${obra.id}/entrada_ticket/${row.id}/${Date.now()}-${l.arquivo.name.replace(/[^\w.\-]/g, '_')}`
      const { error } = await sb.storage.from('anexos').upload(p, l.arquivo)
      const r = error ? { error } : await sb.from('anexos_doc').insert({ obra_id: obra.id, tipo: 'entrada_ticket', ref_id: row.id, descricao: 'Foto do ticket (lida automaticamente)', path: p })
      if (r.error) avisar('Ticket gravado, mas a foto não foi anexada. Anexe em “Arquivos do ticket”.', 'alerta') } }
  return (<>
    <div className="linha"><label className="linha">Mês <input type="month" value={mes} onChange={(e) => e.target.value && setMes(e.target.value)} aria-label="Mês das entradas" /></label>
      {pode && ligada('recurso:leitura_foto') && <button data-grava className="sec" onClick={() => setIa(true)}>Ler ticket por foto</button>}</div>
    {ia && <LeituraIA tipo="ticket" titulo="Leitura do ticket por foto" campos={TICKET_CAB} onUsar={usarLeitura} onClose={() => setIa(false)} />}
    <Crud table="entradas_material" importavel={false} titulo={'Entradas por ticket de ' + obra.codigo} filter={{ obra_id: obra.id }} defaults={{ obra_id: obra.id }} consulta={(c) => c.gte('data', ini).lte('data', fim)} chave={mes + '·' + n}
      order="data" asc={false} podeEditar={pode} podeCriar={pode} podeExcluir={pode} aoMudar={mudou} vazio="Nenhuma entrada por ticket neste mês." novoCom={pre} aposInserir={aposInserir}
      acoes={(r) => pode && r.compra_id && <button data-grava className="link" onClick={() => soltarUm(r)}>Soltar da nota</button>}
      cols={[{ k: 'data', label: 'Data', type: 'date', req: true, def: hojeISO() }, { k: 'ticket', label: 'Ticket', req: true },
        { k: 'fornecedor_id', label: 'Fornecedor', type: 'select', req: true, options: dados.forn.map((f) => ({ v: f.id, l: f.razao })), fmt: nomeF },
        { k: 'insumo_id', label: 'Material', type: 'select', req: true, options: optIns, fmt: (v) => insumo(v).descricao || '—',
          optionsDe: (e) => { const ids = matDe(e.servico); return !ids.length || e.__todosMat ? optIns : optIns.filter((o) => ids.includes(o.v) || o.v === e.insumo_id) },
          dicaDe: (e, set) => matDe(e.servico).length > 0 && <small>{e.__todosMat ? 'Mostrando todos os materiais. ' : `Mostrando só os materiais do serviço ${e.servico}. `}{trocaLista(e, set, e.__todosMat)}</small> },
        { k: 'quantidade', label: 'Quantidade', type: 'number', req: true, fmt: (v, r) => `${num(v, 4)} ${un(r.insumo_id)}`, dica: 'Na unidade de consumo do material (t, m³, L), como está no ticket da balança.' },
        { k: 'deposito_id', label: 'Depósito de destino', type: 'select', req: true, options: deps.filter((d) => d.ativo).map((d) => ({ v: d.id, l: d.nome })), fmt: (v) => deps.find((d) => d.id === v)?.nome || '—' },
        { k: 'servico', label: 'Serviço', type: 'select', req: true, options: optServ,
          optionsDe: (e) => { const ss = servDe(e.insumo_id); return !ss.length || e.__todosMat ? optServ : optServ.filter((o) => ss.includes(o.v) || o.v === e.servico) },
          dicaDe: (e, set) => !e.servico && servDe(e.insumo_id).length > 0 && <small>{e.__todosMat ? 'Mostrando todos os serviços. ' : 'Mostrando só os serviços que usam este material. '}{trocaLista(e, set, e.__todosMat)}</small> },
        { k: 'placa', label: 'Caminhão (placa)', lista: placas, dica: 'A placa de um veículo de terceiro cadastrado identifica o transportador e a forma de pagamento do frete.' }, { k: 'motorista', label: 'Motorista', hide: true },
        { k: 'transporte', label: 'Transporte', type: 'select', req: true, def: 'fornecedor', options: TRANSP, fmt: (v) => (v === 'obra' ? 'da obra' : 'do fornecedor') },
        { k: 'transportador_id', label: 'Transportador (quando contratado pela obra)', type: 'select', hide: true, options: dados.forn.map((f) => ({ v: f.id, l: f.razao })), dica: 'Em branco, vale o dono do veículo no cadastro de veículos de terceiros.' },
        { k: 'distancia_km', label: 'Distância (km)', type: 'number', fmt: distancia, dica: 'Em branco, o sistema calcula: fornecedor até o trecho + percurso no trecho (diferença de estacas × comprimento da estaca) + afastamento do depósito.' },
        ...(veValor ? [{ k: 'preco_km', label: 'Preço do frete (R$ por unidade × km)', type: 'number', hide: true, dica: 'Em branco, vem do veículo, do material no cadastro do fornecedor, da rota de frete ou do transportador.' },
          { k: 'valor_frete', label: 'Valor da viagem', ro: true, fmt: frete }] : []),
        { k: 'compra_id', label: 'Nota', ro: true, fmt: (v) => (v ? doc(v) : <Selo tom="alerta">sem nota</Selo>) }, { k: 'obs', label: 'Observação', hide: true }, { k: 'por', label: 'Lançado por', ro: true }]} />
    <p className="nota">Use o ticket quando o material chega antes da nota. Valor da viagem = quantidade × distância × preço do frete; veículo contratado por viagem usa o preço da viagem. Distância e preço vêm de Cadastros › Fornecedores (material por fornecedor) e do local do depósito na data da entrega.</p>

    <section className="bloco"><div className="bloco-topo"><h3>Tickets sem nota</h3></div>
      <table><thead><tr><th>Fornecedor</th><th>Material</th><th className="dir">Tickets</th><th className="dir">Quantidade</th><th>Período</th><th></th></tr></thead><tbody>
        {grupos.map((g) => <tr key={g.fornecedor_id + g.insumo_id}><td>{nomeF(g.fornecedor_id)}</td><td>{insumo(g.insumo_id).descricao || '—'}</td><td className="dir">{g.n}</td><td className="dir">{num(g.qtd, 4)} {un(g.insumo_id)}</td>
          <td>{dataBR(g.de)}{g.ate !== g.de ? ' a ' + dataBR(g.ate) : ''}</td><td className="acoes">{pode && <button data-grava className="link" onClick={() => juntar(g)}>Juntar à nota</button>}</td></tr>)}
        {!grupos.length && <tr><td colSpan="6" className="vazio">Todos os tickets já estão juntados a uma nota.</td></tr>}</tbody></table></section>

    {dados.conf.length > 0 && <section className="bloco"><div className="bloco-topo"><h3>Notas com tickets juntados</h3></div>
      <table><thead><tr><th>Nota</th><th>Emissão</th><th>Fornecedor</th><th>Material</th><th className="dir">Quantidade da nota</th><th className="dir">Soma dos tickets</th><th className="dir">Diferença</th><th></th></tr></thead><tbody>
        {dados.conf.map((c) => { const dif = Number(c.qtd_nota || 0) - Number(c.qtd_tickets); const fora = Math.abs(dif) > Math.max(Number(c.qtd_nota || 0) * 0.005, 0.0005)
          return <tr key={c.compra_id + c.insumo_id}><td>{c.documento}</td><td>{dataBR(c.data_emissao)}</td><td>{c.fornecedor}</td><td>{c.insumo}</td><td className="dir">{num(c.qtd_nota, 4)} {c.unidade}</td><td className="dir">{num(c.qtd_tickets, 4)} ({c.tickets})</td>
            <td className={'dir ' + (fora ? 'neg' : '')}>{fora ? <b>{num(dif, 4)}</b> : 'confere'}</td><td className="acoes">{pode && <button data-grava className="link" onClick={() => soltar(c)}>Soltar tickets</button>}</td></tr> })}</tbody></table>
      <p className="nota">Diferença = quantidade da nota − soma dos tickets. Acima de 0,5% fica em vermelho: falta ticket lançado ou a nota cobra quantidade diferente da entregue.</p></section>}

    {veValor && <section className="bloco"><div className="bloco-topo"><h3>Frete das entradas contratado pela obra no mês</h3></div>
      <table><thead><tr><th>Transportador</th><th>Caminhão</th><th>Pagamento</th><th className="dir">Viagens</th><th className="dir">Quantidade</th><th className="dir">Quantidade × km</th><th className="dir">Valor</th></tr></thead><tbody>
        {dados.frete.map((f, i) => <tr key={i}><td>{f.transportador}</td><td>{f.placa}</td><td>{MODAL[f.modalidade] || f.modalidade}</td><td className="dir">{f.viagens}</td><td className="dir">{num(f.quantidade, 2)}</td><td className="dir">{num(f.momento, 2)}</td>
          <td className="dir"><b>{brl(f.valor)}</b>{f.sem_valor > 0 && <> <Selo tom="alerta">{f.sem_valor} sem valor</Selo></>}</td></tr>)}
        {!dados.frete.length && <tr><td colSpan="7" className="vazio">Nenhuma entrada com transporte contratado pela obra neste mês.</td></tr>}</tbody></table>
      <p className="nota">Só entram os tickets com transporte contratado pela obra. Entrega por conta do fornecedor não gera frete a pagar. Veículo pago por diária ou hora aparece sem valor por viagem.</p></section>}

    {dados.doMes.length > 0 && <><section className="bloco"><div className="bloco-topo"><h3>Foto ou cópia do ticket</h3>
      <select value={tk} onChange={(e) => setTk(e.target.value)} aria-label="Ticket"><option value="">Escolha o ticket…</option>{dados.doMes.map((t) => <option key={t.id} value={t.id}>{dataBR(t.data)} · {t.ticket}</option>)}</select></div>
      {!tk && <p className="nota">Escolha um ticket do mês para ver ou anexar a foto.</p>}</section>
      {tk && <Anexos tipo="entrada_ticket" refId={tk} obraId={obra.id} titulo="Arquivos do ticket" podeAnexar={pode} podeRemover={false} sugestao="Foto do ticket da balança" />}</>}
  </>)
}

// Consumo previsto no planejamento × material comprado, entregue e aplicado, acumulado até o mês
export function PrevistoComprado({ obra, ate }) {
  const { dados, erro } = useDados(() => q(sb.rpc('material_previsto_comprado', { p_obra: obra.id, p_ate: ate })), [obra.id, ate])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const n = (v, c = 2) => (v == null ? '—' : num(v, c))
  return (<section className="bloco"><div className="bloco-topo"><h3>Consumo previsto × material comprado, acumulado até {dataBR(ate)}</h3></div>
    <table><thead><tr><th>Material</th><th>Un</th><th className="dir">Previsto na obra</th><th className="dir">Previsto para o executado</th><th className="dir">Comprado (notas)</th><th className="dir">Entregue sem nota</th><th className="dir">Aplicado</th><th className="dir">Falta comprar</th><th className="dir">Aplicado − previsto</th></tr></thead><tbody>
      {dados.map((x) => { const ent = Number(x.comprado) + Number(x.a_faturar); const falta = x.previsto == null ? null : Number(x.previsto) - ent; const desvio = x.previsto_executado == null ? null : Number(x.aplicado) - Number(x.previsto_executado)
        return <tr key={x.insumo_id}><td>{x.insumo}</td><td>{x.unidade}</td><td className="dir">{n(x.previsto)}</td><td className="dir">{n(x.previsto_executado)}</td><td className="dir">{n(x.comprado)}</td><td className="dir">{Number(x.a_faturar) ? n(x.a_faturar) : '—'}</td><td className="dir">{n(x.aplicado)}</td>
          <td className={'dir ' + (falta != null && falta < 0 ? 'neg' : '')}>{falta == null ? '—' : falta < 0 ? <b>{n(falta)}</b> : n(falta)}</td><td className={'dir ' + (desvio != null && desvio > 0 ? 'neg' : '')}>{n(desvio)}</td></tr> })}
      {!dados.length && <tr><td colSpan="9" className="vazio">Sem material previsto, comprado ou aplicado até este mês.</td></tr>}</tbody></table>
    <p className="nota">Previsto na obra = quantidade planejada de cada serviço × taxa de consumo do planejamento aprovado. Previsto para o executado = produção lançada × a mesma taxa. Falta comprar negativo quer dizer que já entrou mais material do que o planejamento previa. Sem planejamento aprovado com o material vinculado, as colunas de previsto ficam em branco.</p></section>)
}

// Produção de serviço que usa material de estoque, lançada sem informar o consumo: o saldo do depósito não baixou
export function SemBaixa({ obra, ini, fim }) {
  const { dados } = useDados(() => q(sb.rpc('producao_sem_baixa', { p_obra: obra.id, p_ini: ini, p_fim: fim })).catch(() => []), [obra.id, ini])
  if (!dados || !dados.length) return null
  return (<section className="bloco"><div className="bloco-topo"><h3>Produção sem baixa de material no mês</h3><Selo tom="alerta">{dados.length} lançamento(s)</Selo></div>
    <p className="aviso">Estes lançamentos são de serviços que usam material de estoque, mas não informaram o consumo. O saldo do depósito não baixou e o “aplicado” do mês está menor que o real. Corrija em Produção, informando material, quantidade e depósito.</p>
    <div className="rolagem"><table><thead><tr><th>Data</th><th>Serviço</th><th>Frente</th><th className="dir">Produção</th><th>Material esperado</th></tr></thead><tbody>
      {dados.slice(0, 60).map((p) => <tr key={p.producao_id}><td>{dataBR(p.data)}</td><td>{p.servico}</td><td>{p.frente || '—'}</td><td className="dir">{num(p.quantidade, 2)} {p.unidade}</td><td>{p.materiais}</td></tr>)}</tbody></table></div></section>)
}
