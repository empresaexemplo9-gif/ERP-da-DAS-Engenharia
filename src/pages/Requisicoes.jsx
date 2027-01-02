import { useState } from 'react'
import { sb, q } from '../lib/sb'
import { Anexos } from '../lib/Anexos'
import { pedirMotivo } from '../lib/Crud'
import { useDados, Erro, Carregando, Selo, Modal, brl, dataBR, dataHora, mesBR, hojeISO, fimDoMes, soma, tentar, avisar, confirmar, perguntar } from '../lib/util'
import { useApp } from '../App'
import { abasDe, abaValida } from '../lib/ferramentas'

export const TIPOS = {
  adiantamento: ['Adiantamento', 'a obra paga o fornecedor e o valor é abatido na medição do terceiro'],
  fornecimento: ['Fornecimento sem desconto', 'compra por conta da obra: não altera a medição de ninguém'],
  manutencao: ['Manutenção preventiva', 'manutenção por conta da obra'],
  credito: ['Crédito', 'valor a favor do terceiro: soma na medição dele'],
}
const ST = { solicitada: ['Aguardando aprovação', 'alerta'], aprovada: ['Aprovada', 'ok'], atendida: ['Atendida', 'azul'], recusada: ['Recusada', 'ruim'], cancelada: ['Cancelada', ''] }
const ST_MED = { rascunho: 'em preenchimento', devolvida: 'devolvida', aguardando_engenheiro: 'aguardando engenheiro', aguardando_diretor: 'aguardando diretor', aprovada: 'aprovada', cancelada: 'cancelada' }
const numero = (r) => 'R-' + String(r.numero).padStart(4, '0')
const nn = (x) => (x === '' || x == null ? null : Number(String(x).replace(/\./g, (p, i, s) => (s.includes(',') ? '' : p)).replace(',', '.')))
const esc = (x) => String(x ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]))
const aberta = (r) => ['aprovada', 'atendida'].includes(r.status) && r.tipo !== 'credito' && !r.fechamento_id
const imprimir = (titulo, corpo) => { const w = window.open('', '_blank'); if (!w) { avisar('O navegador bloqueou a janela de impressão. Permita pop-ups para este site.', 'ruim'); return }
  w.document.write(`<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><title>${esc(titulo)}</title><style>
    body{font:13px Arial,sans-serif;margin:28px;color:#000} h1{font-size:17px;margin:0 0 2px} h2{font-size:13px;font-weight:normal;margin:0 0 14px} .n{font-size:22px;font-weight:bold;float:right}
    table{width:100%;border-collapse:collapse;margin-top:8px} th,td{border:1px solid #000;padding:6px;text-align:left;vertical-align:top} th{background:#eee;font-size:11px;width:26%} td.v,th.v{text-align:right}
    .valor{font-size:20px;font-weight:bold} .av{border:1px solid #000;padding:8px;margin-top:12px;font-weight:bold} .ass{display:grid;grid-template-columns:repeat(3,1fr);gap:30px;margin-top:56px;text-align:center} .ass div{border-top:1px solid #000;padding-top:4px;font-size:11px}
    tfoot td{font-weight:bold} .lista th{width:auto}
  </style></head><body>${corpo}<script>window.onload=()=>window.print()</script></body></html>`); w.document.close() }

// Requisições de compra: solicitação, aprovação e autorização com valor exato; classificação com efeito automático na medição do terceiro; fechamento mensal por fornecedor.
export default function Requisicoes() {
  const { obra, servicos, ccs, eh, regra } = useApp()
  const abas = abasDe('requisicoes'); const [abaEsc, setAba] = useState('req'); const aba = abaValida(abas, abaEsc); const [mes, setMes] = useState(hojeISO().slice(0, 7)); const [n, setN] = useState(0); const mudou = () => setN((x) => x + 1)
  const [form, setForm] = useState(null); const [ver, setVer] = useState(null); const [fechar, setFechar] = useState(null)
  const [busca, setBusca] = useState(''); const [fTipo, setFTipo] = useState(''); const [fSt, setFSt] = useState('')
  const comp = mes + '-01'; const fim = fimDoMes(comp)
  const pede = eh('diretor', 'engenheiro', 'controller', 'adm', 'adm_equip'); const aprova = eh('diretor', 'engenheiro'); const fecha = eh('diretor', 'engenheiro', 'controller')
  const soDiretor = regra('req_aprova', 'engenheiro') === 'diretor'; const limite = regra('req_limite_engenheiro', null)
  const { dados, erro } = useDados(async () => {
    const [lista, fech, forn, op] = await Promise.all([q(sb.rpc('requisicoes_lista', { p_obra: obra.id, p_ini: comp, p_fim: fim })), q(sb.rpc('req_fechamentos_lista', { p_obra: obra.id, p_ini: comp, p_fim: fim })),
      q(sb.from('fornecedores').select('id, razao, cnpj').order('razao')), q(sb.rpc('req_opcoes', { p_obra: obra.id }))])
    return { lista, fech, forn, eqs: op?.equipamentos || [], contratos: op?.contratos || [] } }, [obra.id, mes, n])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const { lista, fech, forn, eqs, contratos } = dados
  const doMes = lista.filter((r) => r.data >= comp && r.data <= fim); const vivas = doMes.filter((r) => !['recusada', 'cancelada'].includes(r.status))
  const aguardando = lista.filter((r) => r.status === 'solicitada'); const aAtender = lista.filter((r) => r.status === 'aprovada' && r.tipo !== 'credito')
  const semMedicao = lista.filter((r) => ['aprovada', 'atendida'].includes(r.status) && ['desconta', 'soma'].includes(r.efeito) && (!r.medicao_id || r.medicao_status === 'cancelada'))
  const b = busca.trim().toLowerCase()
  const vis = lista.filter((r) => (!fTipo || r.tipo === fTipo) && (!fSt || r.status === fSt) && (!b || [numero(r), r.fornecedor, r.terceiro, r.descricao, r.equipamento, r.contrato, r.solicitado_por].some((x) => (x || '').toLowerCase().includes(b))))
  const podeAprovar = (r) => aprova && r.status === 'solicitada' && (!soDiretor || eh('diretor')) && (limite == null || Number(r.valor) <= Number(limite) || eh('diretor'))
  const agir = async (r, acao) => {
    if (acao === 'aprovar') { if (!(await confirmar(`${numero(r)} · ${TIPOS[r.tipo][0]} · ${r.fornecedor || r.terceiro}\n${r.descricao}\n\nValor exato autorizado: ${brl(r.valor)}. ${efeitoTexto(r, regra)}`, { titulo: 'Aprovar requisição', ok: 'Aprovar' }))) return
      return tentar(() => q(sb.rpc('requisicao_transicao', { p_id: r.id, p_acao: 'aprovar' })), mudou, r.tipo === 'credito' ? 'Crédito aprovado.' : 'Requisição aprovada. A autorização de compra já pode ser impressa.') }
    if (acao === 'atender') { const d = await perguntar(`Atendimento de ${numero(r)}`, [{ k: 'documento', label: 'Número da nota, do cupom ou do recibo do fornecedor', dica: 'Pode ficar em branco e ser informado no fechamento do mês.' }, { k: 'data', label: 'Data da entrega', type: 'date', def: hojeISO(), req: true }], { ok: 'Marcar como atendida' })
      if (!d) return; return tentar(() => q(sb.rpc('requisicao_transicao', { p_id: r.id, p_acao: 'atender', p_dados: { documento: d.documento || '', data: d.data } })), mudou, 'Requisição atendida.') }
    if (acao === 'reincluir') return tentar(() => q(sb.rpc('requisicao_transicao', { p_id: r.id, p_acao: 'reincluir' })), mudou, 'A requisição volta a entrar na medição em aberto do terceiro.')
    const m = await pedirMotivo(acao === 'recusar' ? `${numero(r)} será recusada e o solicitante avisado.` : `${numero(r)} será cancelada${r.medicao_id ? ' e sai da medição em aberto' : ''}.`, acao === 'recusar' ? 'Recusar requisição' : 'Cancelar requisição', acao === 'recusar' ? 'Recusar' : 'Cancelar requisição')
    if (m) tentar(() => q(sb.rpc('requisicao_transicao', { p_id: r.id, p_acao: acao, p_motivo: m })), mudou) }
  return (<>
    <div className="linha" style={{ justifyContent: 'space-between' }}>
      <div className="abas" role="tablist">{abas.map(([k, l]) => <button key={k} role="tab" aria-selected={aba === k} className={aba === k ? 'ativo' : ''} onClick={() => setAba(k)}>{l}</button>)}</div>
      <label className="linha">Mês <input type="month" value={mes} onChange={(e) => e.target.value && setMes(e.target.value)} aria-label="Mês" /></label></div>
    {aba === 'req' && <>
      <div className="cartoes">
        <div className="kpi"><span>Aguardando aprovação</span><b>{aguardando.length}</b><small>{brl(soma(aguardando, (r) => Number(r.valor)))}</small></div>
        <div className="kpi"><span>Aprovadas, a atender</span><b>{aAtender.length}</b><small>{brl(soma(aAtender, (r) => Number(r.valor)))}</small></div>
        <div className="kpi"><span>Requisitado em {mesBR(comp)}</span><b>{brl(soma(vivas.filter((r) => r.tipo !== 'credito'), (r) => Number(r.valor)))}</b><small>{vivas.filter((r) => r.tipo !== 'credito').length} requisição(ões) a fornecedores</small></div>
        <div className="kpi"><span>A descontar de terceiros</span><b>{brl(soma(vivas.filter((r) => r.efeito === 'desconta'), (r) => Number(r.valor)))}</b><small>adiantamentos aprovados no mês</small></div>
        <div className="kpi"><span>Créditos a terceiros</span><b>{brl(soma(vivas.filter((r) => r.efeito === 'soma'), (r) => Number(r.valor)))}</b><small>aprovados no mês</small></div>
      </div>
      {semMedicao.length > 0 && <p className="aviso">{semMedicao.length} requisição(ões) aprovada(s), no total de {brl(soma(semMedicao, (r) => Number(r.valor)))}, ainda sem medição do terceiro: entram sozinhas quando a medição do mês for aberta.</p>}
      <section className="bloco"><div className="bloco-topo"><h3>Requisições de {mesBR(comp)} e pendentes · {obra.codigo}</h3>
        <div className="linha"><input className="busca" placeholder="Buscar número, fornecedor, equipamento…" value={busca} onChange={(e) => setBusca(e.target.value)} aria-label="Buscar requisição" />
          <select value={fTipo} onChange={(e) => setFTipo(e.target.value)} aria-label="Filtrar por tipo"><option value="">Todos os tipos</option>{Object.entries(TIPOS).map(([k, v]) => <option key={k} value={k}>{v[0]}</option>)}</select>
          <select value={fSt} onChange={(e) => setFSt(e.target.value)} aria-label="Filtrar por situação"><option value="">Todas as situações</option>{Object.entries(ST).map(([k, v]) => <option key={k} value={k}>{v[0]}</option>)}</select>
          {pede && <button data-grava onClick={() => setForm({})}>+ Nova requisição</button>}</div></div>
        <div className="rolagem"><table><thead><tr><th>Nº e data</th><th>Tipo</th><th>Fornecedor</th><th>Equipamento e terceiro</th><th>Descrição</th><th className="dir">Valor</th><th>Efeito na medição</th><th>Situação</th><th /></tr></thead>
          <tbody>{vis.length === 0 && <tr><td colSpan={9} className="vazio">{lista.length ? 'Nenhuma requisição com esse filtro.' : 'Nenhuma requisição neste mês. Use “+ Nova requisição” para pedir uma compra.'}</td></tr>}
            {vis.map((r) => <tr key={r.id} style={r.status === 'cancelada' || r.status === 'recusada' ? { opacity: 0.6 } : null}>
              <td style={{ whiteSpace: 'nowrap' }}><button className="link" onClick={() => setVer(r)} aria-label={'Abrir ' + numero(r)}><b>{numero(r)}</b></button><br />{dataBR(r.data)}<br /><small className="nota">{r.solicitado_por || '—'}{r.anexos > 0 ? ` · ${r.anexos} anexo(s)` : ''}</small></td>
              <td><Selo tom={r.tipo === 'credito' ? 'ok' : r.tipo === 'adiantamento' ? 'alerta' : ''}>{TIPOS[r.tipo][0]}</Selo></td>
              <td style={{ minWidth: 130 }}>{r.fornecedor || '—'}{r.doc_fornecedor && <><br /><small className="nota">{r.doc_fornecedor}</small></>}</td>
              <td>{r.equipamento || '—'}{r.terceiro && <><br /><small className="nota">{r.terceiro}{r.contrato ? ' · ' + r.contrato : ''}</small></>}</td>
              <td style={{ minWidth: 170 }}>{r.descricao}{r.motivo && <><br /><small className="nota">Motivo: {r.motivo}</small></>}</td>
              <td className="dir" style={{ whiteSpace: 'nowrap' }}><b>{brl(r.valor)}</b></td>
              <td style={{ minWidth: 140 }}>{efeitoCelula(r, regra)}</td>
              <td><Selo tom={ST[r.status][1]}>{ST[r.status][0]}</Selo>{r.aprovado_por && r.status !== 'solicitada' && <><br /><small className="nota">{r.status === 'recusada' ? 'por ' : ''}{r.aprovado_por}</small></>}{r.fechamento_id && <><br /><small className="nota">fechada em {mesBR(r.fechamento_comp)}</small></>}</td>
              <td className="acoes" style={{ whiteSpace: 'normal', minWidth: 96 }}>
                {podeAprovar(r) && <button data-grava className="link" onClick={() => agir(r, 'aprovar')}>Aprovar</button>}
                {aprova && r.status === 'solicitada' && (!soDiretor || eh('diretor')) && <button data-grava className="link perigo" onClick={() => agir(r, 'recusar')}>Recusar</button>}
                {r.status === 'solicitada' && pede && (r.minha || fecha) && <button data-grava className="link" onClick={() => setForm(r)}>Editar</button>}
                {['aprovada', 'atendida'].includes(r.status) && r.tipo !== 'credito' && <button className="link" onClick={() => autorizacao(r, obra)}>Autorização</button>}
                {r.status === 'aprovada' && r.tipo !== 'credito' && pede && <button data-grava className="link" onClick={() => agir(r, 'atender')}>Atendida</button>}
                {((r.status === 'solicitada' && pede && (r.minha || fecha)) || (['aprovada', 'atendida'].includes(r.status) && aprova && !r.fechamento_id)) && <button data-grava className="link perigo" onClick={() => agir(r, 'cancelar')}>Cancelar</button>}
              </td></tr>)}</tbody>
          {vis.length > 0 && <tfoot><tr><td colSpan={5}>{vis.length} requisição(ões) na lista</td><td className="dir">{brl(soma(vis.filter((r) => !['recusada', 'cancelada'].includes(r.status)), (r) => Number(r.valor)))}</td><td colSpan={3} /></tr></tfoot>}</table></div>
        <p className="nota">Adiantamento abate e crédito soma na medição do terceiro, sem digitar de novo. Fornecimento sem desconto e manutenção preventiva são custo da obra{regra('req_manutencao_efeito', 'nada') === 'desconta' ? ' (pela regra da empresa, a manutenção em equipamento de terceiro é descontada dele)' : ''}.
          {soDiretor ? ' Pela regra da empresa, só o diretor aprova.' : limite != null ? ` Acima de ${brl(limite)}, a aprovação é do diretor.` : ''}</p>
      </section>
    </>}
    {aba === 'fech' && <Fechamento lista={lista} fech={fech} comp={comp} fecha={fecha} aprova={aprova} obra={obra} abrir={setFechar} mudou={mudou} />}
    {form && <Formulario r={form} obra={obra} forn={forn} eqs={eqs} contratos={contratos} servicos={servicos} ccs={ccs} regra={regra} onClose={() => setForm(null)} salvo={() => { setForm(null); mudou() }} />}
    {ver && <Detalhe r={ver} obra={obra} pede={pede} aprova={aprova} fecha={fecha} agir={(a) => { setVer(null); agir(ver, a) }} onClose={() => { setVer(null); mudou() }} />}
    {fechar && <Fechar g={fechar} comp={comp} obra={obra} onClose={() => setFechar(null)} salvo={() => { setFechar(null); mudou() }} />}
  </>)
}

function efeitoTexto(r, regra) {
  if (r.tipo === 'adiantamento') return `O valor será abatido na medição de ${r.terceiro || 'o terceiro'}.`
  if (r.tipo === 'credito') return `O valor será somado na medição de ${r.terceiro || 'o terceiro'}.`
  if (r.tipo === 'manutencao' && r.terceiro && regra('req_manutencao_efeito', 'nada') === 'desconta') return `Pela regra da empresa, o valor será abatido na medição de ${r.terceiro}.`
  return 'Não altera a medição de terceiros: é custo da obra.'
}
function efeitoCelula(r, regra) {
  const ef = r.efeito || (r.status === 'solicitada' ? (r.tipo === 'adiantamento' ? 'desconta' : r.tipo === 'credito' ? 'soma' : r.tipo === 'manutencao' && r.terceiro && regra('req_manutencao_efeito', 'nada') === 'desconta' ? 'desconta' : 'nenhum') : null)
  if (!ef || ['recusada', 'cancelada'].includes(r.status)) return '—'
  if (ef === 'nenhum') return <small className="nota">não altera · custo da obra</small>
  const onde = r.status === 'solicitada' ? 'depois de aprovada'
    : r.medicao_id && r.medicao_status !== 'cancelada' ? `${r.medicao_tipo === 'locacao' ? 'locação' : 'medição'} de ${mesBR(r.medicao_comp)} · ${ST_MED[r.medicao_status] || r.medicao_status}`
      : r.medir_apos ? `deixada para a medição depois de ${dataBR(r.medir_apos)}` : 'aguarda a medição do terceiro'
  return <><b style={{ whiteSpace: 'nowrap' }}>{ef === 'soma' ? '+ ' : '− '}{brl(r.valor)}</b><br /><small className="nota">{onde}</small></>
}

// a mesma autorização em texto, para mandar ao fornecedor pelo WhatsApp ou por e-mail sem imprimir
const textoAutorizacao = (r, obra) => [`Autorização de compra ${numero(r)} · EAR · DAS Engenharia · ${obra.codigo} · ${obra.nome}`, `Fornecedor: ${r.fornecedor}${r.fornecedor_cnpj ? ' · CNPJ ' + r.fornecedor_cnpj : ''}`, `Item autorizado: ${r.descricao}`,
  ...(r.equipamento ? [`Equipamento: ${r.equipamento}`] : []), `Valor exato autorizado: ${brl(r.valor)}`, ...(r.validade ? [`Válida até ${dataBR(r.validade)}`] : []), `Autorizado por ${r.aprovado_por || '—'}${r.aprovado_em ? ' em ' + dataHora(r.aprovado_em) : ''}`,
  `Esta autorização vale somente para o item e o valor acima. Anote o número ${numero(r)} na nota ou no cupom.`].join('\n')

function autorizacao(r, obra) {
  imprimir(`Autorização de compra ${numero(r)}`, `<div class="n">${numero(r)}</div><h1>Autorização de compra</h1><h2>EAR · DAS Engenharia · ${esc(obra.codigo)} · ${esc(obra.nome)}</h2>
    <table><tr><th>Fornecedor</th><td>${esc(r.fornecedor)}${r.fornecedor_cnpj ? ' · CNPJ ' + esc(r.fornecedor_cnpj) : ''}</td></tr>
    <tr><th>Data da requisição</th><td>${dataBR(r.data)}${r.validade ? ' · válida até ' + dataBR(r.validade) : ''}</td></tr>
    <tr><th>Tipo</th><td>${esc(TIPOS[r.tipo][0])}</td></tr>
    <tr><th>Item autorizado</th><td>${esc(r.descricao)}</td></tr>
    ${r.equipamento ? `<tr><th>Equipamento</th><td>${esc(r.equipamento)}${r.equip_desc ? ' · ' + esc(r.equip_desc) : ''}</td></tr>` : ''}
    ${r.terceiro ? `<tr><th>Por conta de</th><td>${esc(r.terceiro)}${r.contrato ? ' · contrato ' + esc(r.contrato) : ''}</td></tr>` : ''}
    <tr><th>Valor exato autorizado</th><td class="valor">${esc(brl(r.valor))}</td></tr>
    <tr><th>Solicitado por</th><td>${esc(r.solicitado_por || '—')}</td></tr>
    <tr><th>Autorizado por</th><td>${esc(r.aprovado_por || '—')}${r.aprovado_em ? ' em ' + esc(dataHora(r.aprovado_em)) : ''}</td></tr></table>
    <div class="av">Esta autorização vale somente para o item e o valor acima. Valor diferente exige nova autorização. Entregue a nota ou o cupom com o número ${numero(r)} anotado: sem ele a compra não entra no fechamento do mês.</div>
    <div class="ass"><div>Solicitante</div><div>Aprovação da obra</div><div>Fornecedor (recebido)</div></div>`)
}

// `gravar`: usado pela tela de campo para guardar a requisição no aparelho em vez de enviar na hora
export function Formulario({ r, obra, forn, eqs, contratos, servicos, ccs, regra, onClose, salvo, gravar }) {
  const [f, setF] = useState({ data: r.data || hojeISO(), tipo: r.tipo || 'fornecimento', fornecedor_id: r.fornecedor_id || '', equipamento_id: r.equipamento_id || '', contrato_id: r.contrato_id || '', terceiro_id: r.terceiro_id || '',
    descricao: r.descricao || '', valor: r.valor != null ? String(r.valor).replace('.', ',') : '', servico: r.servico || '', cc: r.cc || '', validade: r.validade || '' })
  const [erro, setErro] = useState(null)
  const eq = eqs.find((e) => e.id === f.equipamento_id); const ct = contratos.find((c) => c.id === f.contrato_id)
  const doEq = f.tipo !== 'fornecimento' && eq ? contratos.filter((c) => c.equipamento_id === eq.id) : []
  const terceiro = ct ? ct.fornecedor_id : doEq.length === 1 ? doEq[0].fornecedor_id : eq?.locador_id || f.terceiro_id
  const nomeF = (id) => forn.find((x) => x.id === id)?.razao
  const precisaTerc = ['adiantamento', 'credito'].includes(f.tipo); const custoObra = f.tipo === 'fornecimento' || (f.tipo === 'manutencao' && !(terceiro && regra('req_manutencao_efeito', 'nada') === 'desconta'))
  const escolheEq = (id) => { const e = eqs.find((x) => x.id === id); setF((x) => ({ ...x, equipamento_id: id, servico: e?.servico || x.servico, cc: e?.cc || x.cc, contrato_id: contratos.some((c) => c.id === x.contrato_id && (!c.equipamento_id || c.equipamento_id === id)) ? x.contrato_id : '' })) }
  const v = nn(f.valor)
  const salvar = (e) => { e.preventDefault(); setErro(null)
    if (!(v > 0)) return setErro('Informe o valor exato da compra.')
    if (precisaTerc && !terceiro) return setErro('Escolha o contrato, um equipamento alugado ou o terceiro: é na medição dele que o valor entra.')
    if (custoObra && (!(f.servico || eq?.servico) || !(f.cc || eq?.cc))) return setErro('Informe o serviço e o centro de custo: esta compra é custo da obra.')
    const linha = { data: f.data, tipo: f.tipo, fornecedor_id: f.tipo === 'credito' ? null : f.fornecedor_id || null, equipamento_id: f.equipamento_id || null, contrato_id: f.contrato_id || null, terceiro_id: ct || eq?.locador_id ? null : f.terceiro_id || null,
      descricao: f.descricao.trim(), valor: v, servico: f.servico || null, cc: f.cc || null, validade: f.tipo === 'credito' ? null : f.validade || null }
    if (gravar) return tentar(() => gravar(linha), salvo)
    tentar(() => q(r.id ? sb.from('requisicoes').update(linha).eq('id', r.id) : sb.from('requisicoes').insert({ ...linha, obra_id: obra.id })), salvo, r.id ? 'Requisição alterada.' : 'Requisição enviada para aprovação.') }
  const campo = (k) => ({ value: f[k], onChange: (e) => setF({ ...f, [k]: e.target.value }) })
  return (<Modal titulo={r.id ? `Editar ${numero(r)}` : 'Nova requisição de compra'} onClose={onClose} largo>
    <form className="form" onSubmit={salvar}>
      <label><span>Data *</span><input type="date" required max={hojeISO()} {...campo('data')} /></label>
      <label><span>Tipo *</span><select required {...campo('tipo')} aria-label="Tipo da requisição">{Object.entries(TIPOS).map(([k, t]) => <option key={k} value={k}>{t[0]}</option>)}</select><small>{TIPOS[f.tipo][1]}</small></label>
      {f.tipo !== 'credito' && <label className="cheio"><span>Fornecedor local *</span><select required {...campo('fornecedor_id')} aria-label="Fornecedor local"><option value="">Escolha quem vai entregar…</option>{forn.map((x) => <option key={x.id} value={x.id}>{x.razao}{x.cnpj ? ' · ' + x.cnpj : ''}</option>)}</select>
        <small>{gravar ? 'A lista é a que estava no aparelho na última vez com internet.' : 'Fornecedor novo é cadastrado em Cadastros › Fornecedores.'}</small></label>}
      <label><span>Equipamento</span><select value={f.equipamento_id} onChange={(e) => escolheEq(e.target.value)} aria-label="Equipamento"><option value="">Sem equipamento</option>{eqs.map((e) => <option key={e.id} value={e.id}>{[e.codigo, e.placa].filter(Boolean).join(' · ')} · {e.descricao}{e.propriedade === 'alugado' ? ' (alugado)' : ''}</option>)}</select></label>
      <label><span>Contrato do terceiro</span><select {...campo('contrato_id')} aria-label="Contrato do terceiro" disabled={f.tipo === 'fornecimento'}><option value="">{doEq.length === 1 && !f.contrato_id ? 'Pelo equipamento: ' + [doEq[0].numero, doEq[0].objeto].filter(Boolean).join(' · ') : 'Sem contrato'}</option>
        {contratos.filter((c) => !eq || !c.equipamento_id || c.equipamento_id === eq.id).map((c) => <option key={c.id} value={c.id}>{[c.numero, c.objeto].filter(Boolean).join(' · ')} · {nomeF(c.fornecedor_id) || ''}</option>)}</select>
        <small>{f.tipo === 'fornecimento' ? 'Fornecimento sem desconto não se liga a contrato.' : 'Só contratos aprovados.'}</small></label>
      {precisaTerc && !ct && doEq.length !== 1 && !eq?.locador_id && <label className="cheio"><span>Terceiro *</span><select required {...campo('terceiro_id')} aria-label="Terceiro"><option value="">Escolha de quem é o {f.tipo === 'credito' ? 'crédito' : 'desconto'}…</option>{forn.map((x) => <option key={x.id} value={x.id}>{x.razao}</option>)}</select></label>}
      <label className="cheio"><span>Descrição do item ou serviço *</span><input required maxLength={200} placeholder={f.tipo === 'credito' ? 'Ex.: diferença de frete da medição anterior' : 'Ex.: 2 pneus 1000x20, troca de óleo e filtros'} {...campo('descricao')} /></label>
      <label><span>Valor exato (R$) *</span><input required inputMode="decimal" placeholder="0,00" {...campo('valor')} aria-label="Valor exato" /><small>É o valor que sai na autorização de compra.</small></label>
      {f.tipo !== 'credito' && <label><span>Autorização válida até</span><input type="date" min={f.data} {...campo('validade')} /><small>Em branco: {regra('req_validade_dias', 7)} dias a partir da aprovação.</small></label>}
      {custoObra && <><label><span>Serviço *</span><select required {...campo('servico')} aria-label="Serviço"><option value="">Escolha…</option>{servicos.map((s) => <option key={s.codigo} value={s.codigo}>{s.codigo} · {s.nome}</option>)}</select></label>
        <label><span>Centro de custo *</span><select required {...campo('cc')} aria-label="Centro de custo"><option value="">Escolha…</option>{ccs.map((c) => <option key={c.codigo} value={c.codigo}>{c.codigo} · {c.nome}</option>)}</select></label></>}
      <p className={'cheio ' + (precisaTerc || !custoObra ? 'aviso' : 'nota')}>{f.tipo === 'credito' ? `Efeito: ${v > 0 ? brl(v) : 'o valor'} soma na medição ${nomeF(terceiro) ? 'de ' + nomeF(terceiro) : 'do terceiro'}. Crédito não gera compra nem autorização.`
        : !custoObra ? `Efeito: ${v > 0 ? brl(v) : 'o valor'} é pago ao fornecedor no fechamento do mês e abatido na medição ${nomeF(terceiro) ? 'de ' + nomeF(terceiro) : 'do terceiro'}. Não é custo da obra.`
          : `Efeito: não altera a medição de terceiros. ${v > 0 ? brl(v) : 'O valor'} entra como custo da obra no fechamento do mês do fornecedor.`}</p>
      {erro && <p className="erro cheio">{erro}</p>}
      <div className="form-acoes cheio"><button type="button" className="sec" onClick={onClose}>Voltar</button><button data-grava>{gravar ? 'Guardar no aparelho e enviar' : r.id ? 'Salvar' : 'Enviar para aprovação'}</button></div>
    </form></Modal>)
}

function Detalhe({ r, obra, pede, aprova, fecha, agir, onClose }) {
  const L = ({ t, children }) => <div className="kpi"><span>{t}</span><b style={{ fontSize: 15 }}>{children}</b></div>
  return (<Modal titulo={`${numero(r)} · ${TIPOS[r.tipo][0]}`} onClose={onClose} largo>
    <div className="cartoes">
      <L t="Situação"><Selo tom={ST[r.status][1]}>{ST[r.status][0]}</Selo></L><L t="Valor exato">{brl(r.valor)}</L><L t="Data">{dataBR(r.data)}</L>
      {r.fornecedor && <L t="Fornecedor">{r.fornecedor}</L>}{r.terceiro && <L t="Terceiro">{r.terceiro}</L>}{r.equipamento && <L t="Equipamento">{r.equipamento}</L>}
    </div>
    <p><b>{r.descricao}</b></p>
    <p className="nota">Solicitada por {r.solicitado_por || '—'} em {dataHora(r.solicitado_em)}.{r.aprovado_por ? ` ${r.status === 'recusada' ? 'Recusada' : 'Aprovada'} por ${r.aprovado_por} em ${dataHora(r.aprovado_em)}.` : ''}
      {r.atendida_em ? ` Atendida em ${dataBR(r.atendida_em)}${r.doc_fornecedor ? ' · ' + r.doc_fornecedor : ''}.` : ''}{r.motivo ? ` Motivo: ${r.motivo}.` : ''}{r.servico ? ` Custo em ${r.servico} · ${r.cc}.` : ''}{r.validade && r.status === 'aprovada' ? ` Autorização válida até ${dataBR(r.validade)}.` : ''}</p>
    {r.medir_apos && !r.medicao_id && ['aprovada', 'atendida'].includes(r.status) && <p className="aviso">Foi retirada da medição de {mesBR(r.medir_apos)} e ficou para a seguinte.{fecha && <> <button data-grava className="link" onClick={() => agir('reincluir')}>Voltar para a medição em aberto</button></>}</p>}
    {r.status !== 'solicitada' && r.tipo !== 'credito' && <Anexos tipo="requisicao" refId={r.id} obraId={obra.id} titulo="Nota, cupom ou foto da entrega" podeAnexar={pede && !['recusada', 'cancelada'].includes(r.status)} podeRemover={aprova} sugestao={`Comprovante da ${numero(r)}`} />}
    <div className="form-acoes">{['aprovada', 'atendida'].includes(r.status) && r.tipo !== 'credito' && <><a className="botao sec" href={`https://wa.me/?text=${encodeURIComponent(textoAutorizacao(r, obra))}`} target="_blank" rel="noopener noreferrer">Enviar por WhatsApp</a>
      <a className="botao sec" href={`mailto:?subject=${encodeURIComponent('Autorização de compra ' + numero(r))}&body=${encodeURIComponent(textoAutorizacao(r, obra))}`}>Enviar por e-mail</a>
      <button className="sec" onClick={() => autorizacao(r, obra)}>Imprimir autorização</button></>}<button onClick={onClose}>Fechar</button></div>
  </Modal>)
}

// Fechamento mensal: por fornecedor, confere as requisições aprovadas e gera as contas a pagar de uma vez
function Fechamento({ lista, fech, comp, fecha, aprova, obra, abrir, mudou }) {
  const fim = fimDoMes(comp); const abertas = lista.filter((r) => aberta(r) && r.data <= fim)
  const grupos = Object.values(abertas.reduce((a, r) => { (a[r.fornecedor_id] ||= { id: r.fornecedor_id, nome: r.fornecedor, cnpj: r.fornecedor_cnpj, itens: [] }).itens.push(r); return a }, {})).sort((a, b) => a.nome.localeCompare(b.nome))
  const cancelar = async (f) => { const m = await pedirMotivo(`O fechamento de ${f.fornecedor} (${brl(f.total)}) será cancelado: os títulos e o custo gerados são cancelados e as requisições voltam a ficar em aberto.`, 'Cancelar fechamento', 'Cancelar fechamento')
    if (m) tentar(() => q(sb.rpc('req_fechamento_cancelar', { p_id: f.id, p_motivo: m })), mudou, 'Fechamento cancelado.') }
  const extrato = (f) => { const itens = lista.filter((r) => r.fechamento_id === f.id).sort((a, b) => a.numero - b.numero)
    imprimir(`Fechamento de requisições ${mesBR(f.competencia)}`, `<h1>Fechamento mensal de requisições · ${esc(mesBR(f.competencia))}</h1><h2>EAR · DAS Engenharia · ${esc(obra.codigo)} · ${esc(obra.nome)}</h2>
      <table><tr><th>Fornecedor</th><td>${esc(f.fornecedor)}</td></tr><tr><th>Documento</th><td>${esc(f.documento || '—')}</td></tr><tr><th>Vencimento</th><td>${dataBR(f.vencimento)}</td></tr>
      <tr><th>Fechado por</th><td>${esc(f.fechado_por || '—')} em ${esc(dataHora(f.fechado_em))}</td></tr>${f.obs ? `<tr><th>Observação</th><td>${esc(f.obs)}</td></tr>` : ''}</table>
      <table class="lista"><thead><tr><th>Nº</th><th>Data</th><th>Tipo</th><th>Equipamento</th><th>Descrição</th><th>Nota ou cupom</th><th class="v">Valor</th></tr></thead><tbody>
      ${itens.map((r) => `<tr><td>${numero(r)}</td><td>${dataBR(r.data)}</td><td>${esc(TIPOS[r.tipo][0])}</td><td>${esc(r.equipamento || '—')}</td><td>${esc(r.descricao)}</td><td>${esc(r.doc_fornecedor || '—')}</td><td class="v">${esc(brl(r.valor))}</td></tr>`).join('')}</tbody>
      <tfoot><tr><td colspan="6">Total a pagar ao fornecedor (${f.n} requisição(ões))</td><td class="v">${esc(brl(f.total))}</td></tr>
      <tr><td colspan="6">Custo da obra</td><td class="v">${esc(brl(f.custo))}</td></tr><tr><td colspan="6">Por conta de terceiros (abatido na medição deles)</td><td class="v">${esc(brl(f.adiantamentos))}</td></tr></tfoot></table>
      <div class="ass"><div>Conferido por</div><div>Aprovação da obra</div><div>Fornecedor</div></div>`) }
  return (<>
    <div className="cartoes">
      <div className="kpi"><span>Fornecedores com requisição em aberto</span><b>{grupos.length}</b><small>até {dataBR(fim)}</small></div>
      <div className="kpi"><span>A fechar</span><b>{brl(soma(abertas, (r) => Number(r.valor)))}</b><small>{abertas.length} requisição(ões) aprovada(s)</small></div>
      <div className="kpi"><span>Fechado em {mesBR(comp)}</span><b>{brl(soma(fech.filter((f) => !f.cancelado), (f) => Number(f.total)))}</b><small>{fech.filter((f) => !f.cancelado).length} fechamento(s)</small></div>
    </div>
    <section className="bloco"><div className="bloco-topo"><h3>A fechar com cada fornecedor · {mesBR(comp)}</h3></div>
      <div className="rolagem"><table><thead><tr><th>Fornecedor</th><th className="dir">Requisições</th><th className="dir">Ainda não atendidas</th><th className="dir">Custo da obra</th><th className="dir">Por conta de terceiros</th><th className="dir">Total</th><th /></tr></thead>
        <tbody>{grupos.length === 0 && <tr><td colSpan={7} className="vazio">Nenhuma requisição aprovada em aberto até {dataBR(fim)}.</td></tr>}
          {grupos.map((g) => <tr key={g.id}><td><b>{g.nome}</b>{g.cnpj && <><br /><small className="nota">{g.cnpj}</small></>}</td><td className="dir">{g.itens.length}</td><td className="dir">{g.itens.filter((r) => r.status === 'aprovada').length || '—'}</td>
            <td className="dir">{brl(soma(g.itens.filter((r) => r.efeito === 'nenhum'), (r) => Number(r.valor)))}</td><td className="dir">{brl(soma(g.itens.filter((r) => r.efeito === 'desconta'), (r) => Number(r.valor)))}</td>
            <td className="dir"><b>{brl(soma(g.itens, (r) => Number(r.valor)))}</b></td><td className="acoes">{fecha ? <button data-grava className="link" onClick={() => abrir(g)} aria-label={'Conferir e fechar ' + g.nome}>Conferir e fechar</button> : <small className="nota">fecha o controller</small>}</td></tr>)}</tbody></table></div>
      <p className="nota">O fechamento junta as requisições do fornecedor em um pagamento só. O que é custo da obra entra em “Terceiros, caixa e ajustes” já aprovado; o que foi por conta de terceiros vira título de adiantamento, sem custo. Os dois aparecem no Financeiro.</p>
    </section>
    <section className="bloco"><div className="bloco-topo"><h3>Fechamentos de {mesBR(comp)}</h3></div>
      <div className="rolagem"><table><thead><tr><th>Fornecedor</th><th>Documento</th><th>Vencimento</th><th>Requisições</th><th className="dir">Custo da obra</th><th className="dir">Por conta de terceiros</th><th className="dir">Total</th><th>Fechado por</th><th /></tr></thead>
        <tbody>{fech.length === 0 && <tr><td colSpan={9} className="vazio">Nenhum fechamento neste mês.</td></tr>}
          {fech.map((f) => <tr key={f.id} style={f.cancelado ? { opacity: 0.6 } : null}><td><b>{f.fornecedor}</b>{f.cancelado && <><br /><Selo tom="ruim">Cancelado</Selo> <small className="nota">{f.cancelado_motivo}</small></>}</td><td>{f.documento || '—'}</td><td>{dataBR(f.vencimento)}</td>
            <td>{f.n}{f.requisicoes && <><br /><small className="nota">{f.requisicoes}</small></>}</td><td className="dir">{brl(f.custo)}</td><td className="dir">{brl(f.adiantamentos)}</td><td className="dir"><b>{brl(f.total)}</b></td>
            <td>{f.fechado_por || '—'}<br /><small className="nota">{dataHora(f.fechado_em)}</small></td>
            <td className="acoes">{!f.cancelado && <button className="link" onClick={() => extrato(f)}>Imprimir</button>}{!f.cancelado && aprova && <button data-grava className="link perigo" onClick={() => cancelar(f)}>Cancelar</button>}</td></tr>)}</tbody></table></div>
    </section>
  </>)
}

function Fechar({ g, comp, obra, onClose, salvo }) {
  const [marc, setMarc] = useState(() => Object.fromEntries(g.itens.map((r) => [r.id, true]))); const [f, setF] = useState({ documento: '', vencimento: '', obs: '' })
  const sel = g.itens.filter((r) => marc[r.id]); const total = soma(sel, (r) => Number(r.valor)); const naoAt = sel.filter((r) => r.status === 'aprovada').length
  const salvar = (e) => { e.preventDefault(); if (!sel.length) return avisar('Marque ao menos uma requisição.', 'ruim')
    tentar(() => q(sb.rpc('req_fechar', { p_obra: obra.id, p_fornecedor: g.id, p_comp: comp, p_ids: sel.map((r) => r.id), p_documento: f.documento, p_vencimento: f.vencimento, p_obs: f.obs || null })), salvo, 'Fechamento gravado. Os títulos já estão no Financeiro.') }
  return (<Modal titulo={`Fechamento de ${mesBR(comp)} · ${g.nome}`} onClose={onClose} largo>
    <form onSubmit={salvar}>
      <p className="nota">Confira com a nota, o boleto ou a relação do fornecedor. Desmarque o que ele não está cobrando agora: fica para o próximo fechamento.</p>
      <div className="rolagem"><table><thead><tr><th /><th>Nº</th><th>Data</th><th>Tipo</th><th>Equipamento</th><th>Descrição</th><th>Nota ou cupom</th><th className="dir">Valor</th></tr></thead>
        <tbody>{g.itens.map((r) => <tr key={r.id}><td><input type="checkbox" checked={!!marc[r.id]} onChange={(e) => setMarc({ ...marc, [r.id]: e.target.checked })} aria-label={'Incluir ' + numero(r)} /></td><td>{numero(r)}</td><td>{dataBR(r.data)}</td>
          <td>{TIPOS[r.tipo][0]}</td><td>{r.equipamento || '—'}</td><td>{r.descricao}</td><td>{r.doc_fornecedor || (r.status === 'aprovada' ? <Selo tom="alerta">não atendida</Selo> : '—')}</td><td className="dir">{brl(r.valor)}</td></tr>)}</tbody>
        <tfoot><tr><td colSpan={7}>{sel.length} requisição(ões) marcada(s)</td><td className="dir">{brl(total)}</td></tr></tfoot></table></div>
      {naoAt > 0 && <p className="aviso">{naoAt} requisição(ões) marcada(s) ainda não foi(ram) dada(s) como atendida(s): ao fechar, passam a atendidas.</p>}
      <div className="cartoes"><div className="kpi"><span>Custo da obra</span><b>{brl(soma(sel.filter((r) => r.efeito === 'nenhum'), (r) => Number(r.valor)))}</b><small>fornecimento e manutenção</small></div>
        <div className="kpi"><span>Por conta de terceiros</span><b>{brl(soma(sel.filter((r) => r.efeito === 'desconta'), (r) => Number(r.valor)))}</b><small>abatido na medição deles; não é custo</small></div>
        <div className="kpi"><span>Total a pagar ao fornecedor</span><b>{brl(total)}</b><small /></div></div>
      <div className="form">
        <label><span>Nota, boleto ou fatura do fornecedor</span><input value={f.documento} onChange={(e) => setF({ ...f, documento: e.target.value })} placeholder="Ex.: NF 1234" aria-label="Documento do fornecedor" /></label>
        <label><span>Vencimento *</span><input type="date" required value={f.vencimento} onChange={(e) => setF({ ...f, vencimento: e.target.value })} aria-label="Vencimento" /></label>
        <label className="cheio"><span>Observação</span><input value={f.obs} onChange={(e) => setF({ ...f, obs: e.target.value })} /></label>
        <div className="form-acoes cheio"><button type="button" className="sec" onClick={onClose}>Voltar</button><button data-grava>Fechar e gerar contas a pagar</button></div>
      </div>
    </form></Modal>)
}
