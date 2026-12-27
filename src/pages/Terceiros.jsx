import { useEffect, useState } from 'react'
import { Crud } from '../lib/Crud'
import { sb, q } from '../lib/sb'
import { useDados, Erro, brl, num, mesBR, dataBR, hojeISO, soma, Selo, tentar, avisar, Carregando, confirmar, perguntar, Modal } from '../lib/util'
import { useApp } from '../App'
import { Anexos } from '../lib/Anexos'
import { MedicoesPeriodo, Reuniao, Assinatura, novaMedicao, imprimirMedicao, periodoBR, SIT_ASSIN } from './MedTerceiro'

export const FORMAS = { mensal: 'Mensal', diaria: 'Diária', transporte: 'Transporte', producao: 'Produção' }
const optForma = Object.entries(FORMAS).map(([v, l]) => ({ v, l }))

const ST_C = { rascunho: ['Rascunho', ''], aprovado: ['Aprovado', 'ok'], encerrado: ['Encerrado', ''] }
const AJ = { credito: ['Crédito', 'soma no valor a pagar'], adiantamento: ['Adiantamento', 'já pago, abate do valor a pagar'], desconto: ['Desconto', 'abate do valor a pagar'] }
// valor a pagar = apurado − retenções + créditos − adiantamentos − descontos
const acerto = (aj, t) => soma((aj || []).filter((a) => a.tipo === t), (a) => Number(a.valor))
const ST_M = { rascunho: ['Rascunho', ''], aguardando_engenheiro: ['Aguardando engenheiro', 'alerta'], aguardando_diretor: ['Aguardando diretor', 'alerta'], aprovada: ['Aprovada', 'ok'], devolvida: ['Devolvida', 'ruim'], cancelada: ['Cancelada', ''] }

// Subempreiteiros e carreteiros: contrato com itens e retenções, medição mensal com aprovação em dois níveis
export default function Terceiros() {
  const { obra, servicos, ccs, eh } = useApp()
  const [sel, setSel] = useState(null)
  const [v, setV] = useState(0)
  const [aba, setAba] = useState('contratos'); const [abrirMed, setAbrirMed] = useState(null)
  const abrir = (contratoId, medicaoId) => { setSel(contratoId); setAbrirMed(medicaoId || null); setAba('contratos') }
  const escreve = eh('diretor', 'engenheiro', 'controller')
  const { dados: forn } = useDados(() => q(sb.from('fornecedores').select('id, razao').order('razao')), [])
  const { dados: contratos, erro, recarregar } = useDados(() => q(sb.from('terc_contratos').select('*').eq('obra_id', obra.id).order('criado_em', { ascending: false })), [obra.id, v])
  const { dados: eqs } = useDados(() => (eh('diretor', 'engenheiro', 'controller') ? q(sb.from('equipamentos').select('id, codigo, descricao, placa').eq('obra_id', obra.id).order('codigo')) : []), [obra.id])
  const optEq = (eqs || []).map((e) => ({ v: e.id, l: `${e.codigo} · ${e.descricao}` }))
  const nomeEq = (id) => (eqs || []).find((e) => e.id === id)?.codigo
  const nomeF = (id) => (forn || []).find((f) => f.id === id)?.razao || '—'
  const c = (contratos || []).find((x) => x.id === sel)
  const novo = async () => {
    const r = await perguntar('Novo contrato de terceiro', [
      { k: 'fornecedor', label: 'Subempreiteiro ou carreteiro (razão social, como no cadastro de fornecedores)', req: true },
      { k: 'numero', label: 'Número do contrato' }, { k: 'objeto', label: 'Objeto do contrato', req: true },
      { k: 'forma', label: 'Forma de pagamento', options: optForma, dica: 'Em branco: conforme a origem de cada item do contrato.' },
      { k: 'equip', label: 'Equipamento do contrato (quando o pagamento é de um equipamento)', options: optEq }, { k: 'inicio', label: 'Início', type: 'date', req: true, def: hojeISO() }, { k: 'fim', label: 'Fim (em branco = sem prazo)', type: 'date' },
      { k: 'iss', label: 'Retenção de ISS (%)', def: '0' }, { k: 'inss', label: 'Retenção de INSS (%)', def: '0' }, { k: 'caucao', label: 'Caução retida (%)', def: '0' }])
    if (!r) return
    const f = (forn || []).find((x) => x.razao.toLowerCase() === r.fornecedor.toLowerCase()) || (forn || []).find((x) => x.razao.toLowerCase().includes(r.fornecedor.toLowerCase()))
    const pc = (x) => Number(String(x || 0).replace(',', '.')) || 0
    tentar(async () => {
      if (!f) throw new Error('Fornecedor não encontrado. Cadastre o terceiro em Cadastros › Fornecedores e tente de novo.')
      const [n] = await q(sb.from('terc_contratos').insert({ obra_id: obra.id, fornecedor_id: f.id, numero: r.numero || null, forma_pagamento: r.forma || null, equipamento_id: r.equip || null, objeto: r.objeto, inicio: r.inicio, fim: r.fim || null, ret_iss_pct: pc(r.iss), ret_inss_pct: pc(r.inss), caucao_pct: pc(r.caucao) }).select())
      setSel(n.id)
    }, recarregar, 'Contrato criado como rascunho. Inclua os itens e peça a aprovação do diretor.')
  }
  const editar = async () => {
    const r = await perguntar('Dados do contrato', [
      { k: 'numero', label: 'Número do contrato', def: c.numero || '' }, { k: 'objeto', label: 'Objeto do contrato', req: true, def: c.objeto },
      { k: 'forma', label: 'Forma de pagamento', options: optForma, def: c.forma_pagamento || '', dica: 'Em branco: conforme a origem de cada item do contrato.' },
      { k: 'equip', label: 'Equipamento do contrato', options: optEq, def: c.equipamento_id || '' },
      { k: 'inicio', label: 'Início', type: 'date', req: true, def: c.inicio }, { k: 'fim', label: 'Fim (em branco = sem prazo)', type: 'date', def: c.fim || '' },
      { k: 'iss', label: 'Retenção de ISS (%)', def: String(c.ret_iss_pct ?? 0).replace('.', ',') }, { k: 'inss', label: 'Retenção de INSS (%)', def: String(c.ret_inss_pct ?? 0).replace('.', ',') }, { k: 'caucao', label: 'Caução retida (%)', def: String(c.caucao_pct ?? 0).replace('.', ',') }],
      { msg: 'Enquanto o contrato está em rascunho, dados e retenções podem ser corrigidos. Depois de aprovado pelo diretor, nada disso muda mais.', ok: 'Gravar' })
    if (!r) return
    const pc = (x) => Number(String(x || 0).replace(',', '.')); const ret = [pc(r.iss), pc(r.inss), pc(r.caucao)]
    if (ret.some((x) => !Number.isFinite(x) || x < 0 || x > 100) || ret[0] + ret[1] + ret[2] > 100) return avisar('Retenções: informe percentuais entre 0 e 100, que somados não passem de 100%.', 'erro')
    tentar(() => q(sb.from('terc_contratos').update({ numero: r.numero || null, objeto: r.objeto, forma_pagamento: r.forma || null, equipamento_id: r.equip || null, inicio: r.inicio, fim: r.fim || null, ret_iss_pct: ret[0], ret_inss_pct: ret[1], caucao_pct: ret[2] }).eq('id', c.id)), recarregar, 'Dados do contrato gravados.')
  }
  const acao = async (a) => (await confirmar(a === 'aprovar' ? 'Depois de aprovado, itens, preços e retenções não mudam mais. Para alterar será preciso encerrar e fazer um novo contrato.' : 'Contrato encerrado não aceita novas medições.',
    { titulo: a === 'aprovar' ? 'Aprovar contrato' : 'Encerrar contrato', ok: a === 'aprovar' ? 'Aprovar' : 'Encerrar', perigo: a !== 'aprovar' }))
    && tentar(() => q(sb.rpc('terc_contrato_acao', { p_id: c.id, p_acao: a })), recarregar)
  const excluir = async () => { const r = await perguntar('Excluir rascunho', [{ k: 'm', label: 'Motivo da exclusão', type: 'textarea', req: true }], { msg: 'O rascunho do contrato e seus itens serão excluídos. O motivo fica na auditoria.', ok: 'Excluir', perigo: true })
    r && tentar(() => q(sb.rpc('excluir_com_motivo', { p_tabela: 'terc_contratos', p_id: c.id, p_motivo: r.m })), () => { setSel(null); recarregar() }) }
  if (erro) return <Erro msg={erro} />
  if (!contratos) return <Carregando />
  return (
    <>
      <div className="abas" role="tablist"><button role="tab" aria-selected={aba === 'contratos'} className={aba === 'contratos' ? 'ativo' : ''} onClick={() => setAba('contratos')}>Contratos</button>
        <button role="tab" aria-selected={aba === 'periodo'} className={aba === 'periodo' ? 'ativo' : ''} onClick={() => setAba('periodo')}>Medições do período</button></div>
      {aba === 'periodo' && <MedicoesPeriodo contratos={contratos} eqs={eqs} nomeF={nomeF} escreve={escreve} v={v} abrir={abrir} />}
      {aba === 'contratos' && <>
      <p className="nota">Contrato de subempreiteiro ou carreteiro com itens, preços e retenções. A medição é gerada por contrato ou por equipamento, no período de fechamento que a obra escolher, já com as quantidades reunidas dos apontamentos; o terceiro confere e assina pelo link, o engenheiro e o diretor aprovam e a conta a pagar nasce pelo valor líquido, sem novo lançamento. O saldo do contrato trava medições acima do contratado.</p>
      <section className="bloco"><div className="bloco-topo"><h3>Contratos de terceiros</h3>{escreve && <button data-grava onClick={novo}>+ Novo contrato</button>}</div>
      <div className="rolagem"><table><thead><tr><th>Nº</th><th>Terceiro</th><th>Objeto</th><th>Pagamento</th><th>Vigência</th><th className="dir">Retenções</th><th>Situação</th><th /></tr></thead>
        <tbody>{contratos.length === 0 && <tr><td colSpan={8} className="vazio">Nenhum contrato de terceiro nesta obra.</td></tr>}
          {contratos.map((x) => <tr key={x.id}>
            <td>{x.numero || '—'}</td><td>{nomeF(x.fornecedor_id)}</td><td>{x.objeto}{x.equipamento_id && nomeEq(x.equipamento_id) ? <><br /><small className="nota">equipamento {nomeEq(x.equipamento_id)}</small></> : null}</td><td>{FORMAS[x.forma_pagamento] || 'conforme os itens'}</td><td>{dataBR(x.inicio)} a {x.fim ? dataBR(x.fim) : 'sem prazo'}</td>
            <td className="dir">{num(Number(x.ret_iss_pct) + Number(x.ret_inss_pct) + Number(x.caucao_pct))}%</td>
            <td><Selo tom={ST_C[x.status][1]}>{ST_C[x.status][0]}</Selo>{x.aprovado_por && <><br /><small className="nota">{x.aprovado_por}</small></>}</td>
            <td className="acoes"><button className="link" onClick={() => setSel(x.id === sel ? null : x.id)}>{x.id === sel ? 'Fechar' : 'Abrir'}</button></td></tr>)}</tbody></table></div></section>
      {c && <>
        <section className="bloco"><div className="bloco-topo"><h3>{nomeF(c.fornecedor_id)} · {c.objeto}</h3>
          <span className="linha">{c.status === 'rascunho' && eh('diretor') && <button data-grava onClick={() => acao('aprovar')}>Aprovar contrato</button>}
            {c.status === 'rascunho' && escreve && <button data-grava className="sec" onClick={editar}>Editar dados</button>}
            {c.status === 'rascunho' && escreve && <button data-grava className="sec perigo" onClick={excluir}>Excluir rascunho</button>}
            {c.status === 'aprovado' && eh('diretor') && <button data-grava className="sec" onClick={() => acao('encerrar')}>Encerrar contrato</button>}</span></div>
        <p className="nota">{c.numero ? 'Contrato nº ' + c.numero + ' · ' : ''}pagamento: {(FORMAS[c.forma_pagamento] || 'conforme os itens').toLowerCase()}{c.equipamento_id && nomeEq(c.equipamento_id) ? ' · equipamento ' + nomeEq(c.equipamento_id) : ''} · ISS {num(c.ret_iss_pct)}% · INSS {num(c.ret_inss_pct)}% · caução {num(c.caucao_pct)}%{c.status === 'rascunho' && ' · aguardando aprovação do diretor: inclua os itens abaixo'}</p></section>
        {c.status === 'rascunho'
          ? <Crud table="terc_itens" titulo="Itens do contrato" filter={{ contrato_id: c.id }} order="descricao" podeEditar={escreve} aoMudar={() => setV((n) => n + 1)} cols={[
            { k: 'descricao', label: 'Item', req: true }, { k: 'unidade', label: 'Unidade', req: true, def: 'un' },
            { k: 'quantidade', label: 'Quantidade', type: 'number', req: true }, { k: 'preco', label: 'Preço unitário', type: 'money', req: true },
            { k: 'servico', label: 'Serviço', type: 'select', req: true, options: servicos.map((s) => ({ v: s.codigo, l: s.codigo })) },
            { k: 'cc', label: 'CC', type: 'select', req: true, options: ccs.map((x) => ({ v: x.codigo, l: `${x.codigo} · ${x.nome}` })), fmt: (x) => x },
            { k: 'base', label: 'Quantidade da medição vem de', type: 'select', options: [['viagens', 'Viagens das fichas (carreteiro)'], ['momento', 'Momento de transporte das fichas'], ['volume', 'Volume transportado das fichas'], ['diarias', 'Dias com viagem (diária)'], ['horas', 'Horas trabalhadas das fichas'], ['producao', 'Produção do mês no serviço (mesma unidade)'], ['producao_volume', 'Produção em m³: largura × espessura × extensão (recicladora)'], ['ticket_momento', 'Entradas por ticket: quantidade × distância'], ['ticket_viagens', 'Entradas por ticket: número de viagens'], ['mensal', 'Valor mensal (proporcional aos dias de vigência no mês)']].map(([v, l]) => ({ v, l })), dica: 'Em branco: digitada na medição. Com origem definida, a medição sugere a quantidade do mês. Com equipamento no contrato, a produção conta só os lançamentos dele.', fmt: (x) => x || 'digitada' }]} />
          : <Saldos contrato={c} v={v} />}
        <Anexos tipo="terc_contrato" refId={c.id} obraId={obra.id} titulo="Documento do contrato" podeAnexar={escreve} podeRemover={eh('diretor')} sugestao="Contrato assinado" />
        {c.status !== 'rascunho' && <MedicoesTerc contrato={c} escreve={escreve} aoMudar={() => setV((n) => n + 1)} v={v} contratos={contratos} eqs={eqs} nomeF={nomeF} abrirId={abrirMed} aoAbrir={() => setAbrirMed(null)} />}
      </>}
      </>}
    </>
  )
}

function Saldos({ contrato, v }) {
  const { dados, erro } = useDados(() => q(sb.rpc('terc_saldos', { p_contrato: contrato.id })), [contrato.id, v])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  return (<section className="bloco"><div className="bloco-topo"><h3>Saldo do contrato</h3></div>
    <div className="rolagem"><table><thead><tr><th>Item</th><th>Un.</th><th className="dir">Preço</th><th className="dir">Contratado</th><th className="dir">Medido</th><th className="dir">Em aprovação</th><th className="dir">Saldo</th><th className="dir">Saldo (R$)</th></tr></thead>
      <tbody>{dados.map((s) => <tr key={s.item_id}><td>{s.descricao}</td><td>{s.unidade}</td><td className="dir">{brl(s.preco)}</td><td className="dir">{num(s.contratado)}</td><td className="dir">{num(s.medido)}</td>
        <td className="dir">{num(s.em_aprovacao)}</td><td className="dir"><b>{num(s.saldo)}</b></td><td className="dir">{brl(s.saldo * s.preco)}</td></tr>)}</tbody>
      <tfoot><tr><td colSpan={3}>Total</td><td className="dir">{brl(soma(dados, (s) => s.contratado * s.preco))}</td><td className="dir">{brl(soma(dados, (s) => s.medido * s.preco))}</td>
        <td className="dir">{brl(soma(dados, (s) => s.em_aprovacao * s.preco))}</td><td /><td className="dir">{brl(soma(dados, (s) => s.saldo * s.preco))}</td></tr></tfoot></table></div></section>)
}

function MedicoesTerc({ contrato, escreve, aoMudar, v, contratos, eqs, nomeF, abrirId, aoAbrir }) {
  const { obra, eh } = useApp()
  const [ab, setAb] = useState(null)
  const { dados, erro, recarregar } = useDados(() => q(sb.from('terc_medicoes').select('*, terc_medicao_itens(item_id, quantidade), terc_medicao_ajustes(tipo, valor)').eq('contrato_id', contrato.id).order('competencia', { ascending: false }).order('criado_em', { ascending: false })), [contrato.id, v])
  const { dados: itens } = useDados(() => q(sb.rpc('terc_saldos', { p_contrato: contrato.id })), [contrato.id, v])
  const mudou = () => { recarregar(); aoMudar() }
  // situação da assinatura do terceiro e link, calculados no servidor (a assinatura só vale para a versão assinada)
  const { dados: lista } = useDados(() => q(sb.rpc('terc_medicoes_lista', { p_obra: obra.id, p_ini: '2000-01-01', p_fim: '2100-01-01' })), [obra.id, contrato.id, v])
  const assin = Object.fromEntries((lista || []).map((x) => [x.id, x]))
  // veio da lista do período: abre a medição escolhida
  useEffect(() => { if (!abrirId || !dados) return; const m = dados.find((x) => x.id === abrirId); if (m && ['rascunho', 'devolvida'].includes(m.status)) setAb(m); aoAbrir() /* eslint-disable-next-line */ }, [abrirId, dados])
  const nova = async () => {
    const ult = (dados || []).filter((m) => m.status !== 'cancelada').map((m) => m.fim).sort().pop()
    const n = await novaMedicao({ obra, contratos, eqs, nomeF, contrato, ultimoFim: ult }); if (n) { mudou(); setAb(n) }
  }
  const documento = (m) => tentar(async () => imprimirMedicao(await q(sb.rpc('terc_medicao_memoria', { p_id: m.id }))))
  const transicao = async (m, a) => {
    let motivo = null
    if (a === 'devolver' || a === 'cancelar') { const r = await perguntar(a === 'devolver' ? 'Devolver a medição' : 'Cancelar a medição', [{ k: 'motivo', label: 'Motivo', type: 'textarea', req: true }], { perigo: a === 'cancelar' }); if (!r) return; motivo = r.motivo }
    else if (a === 'aprovar' && !(await confirmar(m.status === 'aguardando_diretor' ? 'A aprovação lança o custo na obra e gera a conta a pagar pelo líquido.' : 'A medição segue para a aprovação do diretor.', { titulo: 'Aprovar medição', ok: 'Aprovar' }))) return
    tentar(() => q(sb.rpc('terc_medicao_transicao', { p_id: m.id, p_acao: a, p_motivo: motivo })), mudou)
  }
  const abrirAnexo = (m) => tentar(async () => { const { data, error } = await sb.storage.from('anexos').createSignedUrl(m.anexo_path, 300); if (error) throw new Error(error.message); window.open(data.signedUrl, '_blank', 'noopener') })
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const pode = (m, a) => (a === 'enviar' ? escreve && ['rascunho', 'devolvida'].includes(m.status)
    : a === 'cancelar' ? escreve && ['rascunho', 'devolvida'].includes(m.status)
      : (m.status === 'aguardando_engenheiro' && eh('engenheiro', 'diretor')) || (m.status === 'aguardando_diretor' && eh('diretor')))
  return (<section className="bloco">
    <div className="bloco-topo"><h3>Medições do terceiro</h3>{escreve && contrato.status === 'aprovado' && <button data-grava onClick={nova}>+ Nova medição</button>}</div>
    <div className="rolagem"><table><thead><tr><th>Período</th><th>Documento</th><th className="dir">Apurado</th><th className="dir">Retenções</th><th className="dir">Créditos</th><th className="dir" title="Adiantamentos e descontos">Abatimentos</th><th className="dir">A pagar</th><th>Situação e assinatura</th><th /></tr></thead>
      <tbody>{dados.length === 0 && <tr><td colSpan={9} className="vazio">Nenhuma medição neste contrato.</td></tr>}
        {dados.map((m) => { const L = m.status === 'cancelada' ? null : assin[m.id]   // valores do servidor, com o mesmo arredondamento do documento e do título
          const bruto = m.status === 'aprovada' ? m.bruto : L ? Number(L.bruto) : soma(m.terc_medicao_itens, (i) => i.quantidade * ((itens || []).find((s) => s.item_id === i.item_id)?.preco || 0))
          const ret = m.status === 'aprovada' ? m.retencoes : L ? Number(L.retencoes) : Math.round(bruto * (Number(contrato.ret_iss_pct) + Number(contrato.ret_inss_pct) + Number(contrato.caucao_pct))) / 100
          const cred = acerto(m.terc_medicao_ajustes, 'credito'), menos = acerto(m.terc_medicao_ajustes, 'adiantamento') + acerto(m.terc_medicao_ajustes, 'desconto')
          const sa = m.status === 'cancelada' ? null : assin[m.id]?.assinatura
          return <tr key={m.id}><td style={{ whiteSpace: 'nowrap' }}>{periodoBR(m.ini, m.fim)}<br /><small className="nota">competência {mesBR(m.competencia)}{assin[m.id]?.sobreposta ? ' · período sobreposto a outra medição' : ''}</small></td><td>{m.documento || '—'}{m.anexo_path && <><br /><button className="link" onClick={() => abrirAnexo(m)}>Abrir documento</button></>}</td>
            <td className="dir">{brl(bruto)}</td><td className="dir">{brl(ret)}</td><td className="dir">{cred ? brl(cred) : '—'}</td><td className="dir">{menos ? brl(menos) : '—'}</td><td className="dir"><b>{brl(bruto - ret + cred - menos)}</b></td>
            <td><Selo tom={ST_M[m.status][1]}>{ST_M[m.status][0]}</Selo>{sa && <>{' '}<Selo tom={SIT_ASSIN[sa][1]}>{SIT_ASSIN[sa][0]}</Selo>{sa === 'aceita' && m.aceite_nome && <><br /><small className="nota">{m.aceite_nome}</small></>}</>}{m.motivo && <><br /><small className="nota">{m.motivo}</small></>}{m.aprovado_por && <><br /><small className="nota">{m.aprovado_por}</small></>}</td>
            <td className="acoes" style={{ whiteSpace: 'normal' }}>{m.status !== 'cancelada' && <button className="link" onClick={() => documento(m)}>Documento</button>}{escreve && ['rascunho', 'devolvida'].includes(m.status) && <button data-grava className="link" onClick={() => setAb(m)}>Preencher</button>}
              {pode(m, 'enviar') && <button data-grava className="link" onClick={() => transicao(m, 'enviar')}>Enviar</button>}
              {pode(m, 'aprovar') && <><button data-grava className="link" onClick={() => transicao(m, 'aprovar')}>Aprovar</button><button data-grava className="link" onClick={() => transicao(m, 'devolver')}>Devolver</button></>}
              {pode(m, 'cancelar') && <button data-grava className="link perigo" onClick={() => transicao(m, 'cancelar')}>Cancelar</button>}</td></tr> })}</tbody></table></div>
    {ab && <Preencher m={ab} itens={itens || []} obra={obra} contrato={contrato} onClose={() => { setAb(null); mudou() }} />}
    <p className="nota">Valor a pagar = apurado − retenções + créditos − adiantamentos e descontos. É este valor que vai para o contas a pagar quando o diretor aprova. Para enviar à aprovação, a medição precisa da assinatura do terceiro pelo link ou do documento dele anexado.</p>
  </section>)
}

function Preencher({ m, itens, obra, contrato, onClose }) {
  const [qt, setQt] = useState(() => Object.fromEntries((m.terc_medicao_itens || []).map((i) => [i.item_id, String(i.quantidade)])))
  const { eh } = useApp()
  const [anexo, setAnexo] = useState(m.anexo_path); const [vr, setVr] = useState(0)
  const n = (x) => Number(String(x || '').replace(',', '.')) || 0
  const { dados: aj, recarregar: recAj } = useDados(() => q(sb.from('terc_medicao_ajustes').select('*').eq('medicao_id', m.id).order('em')), [m.id])
  const novoAj = async (tipo) => { const r = await perguntar(AJ[tipo][0] + ' na medição', [{ k: 'descricao', label: 'Descrição', req: true, dica: tipo === 'adiantamento' ? 'Ex.: adiantamento pago em 10/12' : tipo === 'desconto' ? 'Ex.: diesel fornecido pela obra, peça, multa' : 'Ex.: reembolso, serviço extra combinado' },
      { k: 'valor', label: 'Valor (R$)', type: 'number', req: true }, { k: 'data', label: 'Data do fato', type: 'date' }])
    if (!r) return
    if (!(n(r.valor) > 0)) return avisar('Informe um valor maior que zero.', 'alerta')
    tentar(() => q(sb.from('terc_medicao_ajustes').insert({ medicao_id: m.id, tipo, descricao: r.descricao, valor: n(r.valor), data: r.data || null })), recAj) }
  const tirarAj = async (a) => { if (await confirmar(a.origem === 'requisicao' ? `${a.descricao} (${brl(a.valor)}) sai desta medição e entra sozinha na medição seguinte. Para desistir do acerto, cancele a requisição.` : `Remover ${AJ[a.tipo][0].toLowerCase()} "${a.descricao}" de ${brl(a.valor)}?`, { titulo: a.origem === 'requisicao' ? 'Deixar para a próxima medição' : 'Remover da medição', ok: a.origem === 'requisicao' ? 'Deixar para a próxima' : 'Remover' })) tentar(() => q(sb.from('terc_medicao_ajustes').delete().eq('id', a.id)), () => { recAj(); setVr((x) => x + 1) }) }
  const bruto = soma(itens, (s) => Math.round(n(qt[s.item_id]) * s.preco * 100) / 100)
  const ret = Math.round(bruto * (Number(contrato.ret_iss_pct) + Number(contrato.ret_inss_pct) + Number(contrato.caucao_pct))) / 100
  const cred = acerto(aj, 'credito'), adi = acerto(aj, 'adiantamento'), desc = acerto(aj, 'desconto'), liq = bruto - ret + cred - adi - desc
  const gravar = async () => {
    for (const s of itens) if (n(qt[s.item_id]) > Number(s.saldo) - Number(s.em_aprovacao)) throw new Error(`"${s.descricao}": a quantidade passa do saldo do contrato (${num(Number(s.saldo) - Number(s.em_aprovacao))} ${s.unidade}).`)
    // troca as quantidades numa transação só: se a conexão cair, a medição fica como estava
    await q(sb.rpc('terc_medicao_gravar', { p_medicao: m.id, p_itens: itens.filter((s) => n(qt[s.item_id]) > 0).map((s) => ({ item_id: s.item_id, quantidade: n(qt[s.item_id]) })) }))
  }
  const salvar = () => tentar(gravar, onClose, 'Medição salva.')
  const periodo = async () => { const r = await perguntar('Período da medição', [{ k: 'ini', label: 'Início', type: 'date', req: true, def: m.ini }, { k: 'fim', label: 'Fim', type: 'date', req: true, def: m.fim }], { msg: 'Depois de mudar o período, use “Sugerir” para reunir as quantidades de novo.', ok: 'Gravar' })
    r && tentar(() => q(sb.from('terc_medicoes').update({ ini: r.ini, fim: r.fim, competencia: r.fim.slice(0, 7) + '-01' }).eq('id', m.id)), onClose, 'Período alterado. Abra a medição de novo para conferir.') }
  // quantidade do mês puxada das fichas de viagens conferidas e da produção, para os itens que têm origem definida no contrato
  const sugerir = () => tentar(async () => { const sg = await q(sb.rpc('terc_sugestao', { p_medicao: m.id }))
    if (!sg.length) return avisar('Nenhum item deste contrato tem origem de quantidade definida. Informe “Quantidade da medição vem de” nos itens do contrato (em rascunho) ou digite.', 'alerta')
    setQt((a) => ({ ...a, ...Object.fromEntries(sg.map((x) => [x.item_id, String(x.quantidade)])) })); avisar('Quantidades sugeridas pelos apontamentos do equipamento, pelas fichas de viagens, pelas entradas por ticket e pela produção do período. Confira antes de salvar.', 'ok') })
  const anexar = (arq) => arq && tentar(async () => {
    const caminho = `${obra.id}/terceiros/${m.id}/${Date.now()}-${arq.name.replace(/[^\w.\-]/g, '_')}`; const { error } = await sb.storage.from('anexos').upload(caminho, arq); if (error) throw new Error(error.message)
    await q(sb.from('terc_medicoes').update({ anexo_path: caminho }).eq('id', m.id)); setAnexo(caminho) }, null, 'Documento anexado.')
  return (
    <Modal titulo={'Medição de ' + periodoBR(m.ini, m.fim)} onClose={onClose} largo>
      <p className="nota">Período de {periodoBR(m.ini, m.fim)} · competência {mesBR(m.competencia)} (mês em que o custo entra). <button data-grava type="button" className="link" onClick={periodo}>Alterar período</button></p>
      <div className="rolagem"><table><thead><tr><th>Item</th><th>Un.</th><th className="dir">Preço</th><th className="dir">Saldo disponível</th><th className="dir">Quantidade do mês</th><th className="dir">Valor</th></tr></thead>
        <tbody>{itens.map((s) => <tr key={s.item_id}><td>{s.descricao}</td><td>{s.unidade}</td><td className="dir">{brl(s.preco)}</td><td className="dir">{num(Number(s.saldo) - Number(s.em_aprovacao))}</td>
          <td className="dir"><input data-edita style={{ width: 110, textAlign: 'right' }} inputMode="decimal" value={qt[s.item_id] || ''} onChange={(e) => setQt({ ...qt, [s.item_id]: e.target.value })} aria-label={'Quantidade de ' + s.descricao} /></td>
          <td className="dir">{brl(n(qt[s.item_id]) * s.preco)}</td></tr>)}</tbody>
        <tfoot><tr><td colSpan={5}>Valor apurado</td><td className="dir">{brl(bruto)}</td></tr></tfoot></table></div>
      <section className="bloco" style={{ marginTop: 12 }}><div className="bloco-topo"><h3>Créditos, adiantamentos e descontos</h3><small className="nota">As requisições aprovadas deste terceiro entram aqui sozinhas; diesel e manutenção fornecidos pela obra são descontados no quadro “Reunido no período”.</small>
        <div className="linha"><button data-grava type="button" className="sec" onClick={() => novoAj('credito')}>+ Crédito</button><button data-grava type="button" className="sec" onClick={() => novoAj('adiantamento')}>+ Adiantamento</button><button data-grava type="button" className="sec" onClick={() => novoAj('desconto')}>+ Desconto</button></div></div>
        <div className="rolagem"><table><thead><tr><th>Tipo</th><th>Descrição</th><th>Data</th><th className="dir">Valor</th><th /></tr></thead>
          <tbody>{(aj || []).length === 0 && <tr><td colSpan={5} className="vazio">Nenhum crédito, adiantamento ou desconto nesta medição.</td></tr>}
            {(aj || []).map((a) => <tr key={a.id}><td><Selo tom={a.tipo === 'credito' ? 'ok' : 'alerta'}>{AJ[a.tipo][0]}</Selo><br /><small className="nota">{AJ[a.tipo][1]}</small></td><td>{a.descricao}{(a.por || a.origem === 'requisicao') && <><br /><small className="nota">{[a.origem === 'requisicao' ? 'veio da requisição aprovada' : null, a.por].filter(Boolean).join(' · ')}</small></>}</td><td>{a.data ? dataBR(a.data) : '—'}</td>
              <td className="dir">{a.tipo === 'credito' ? '+ ' : '− '}{brl(a.valor)}</td><td className="acoes"><button data-grava type="button" className="link perigo" onClick={() => tirarAj(a)}>{a.origem === 'requisicao' ? 'Deixar para a próxima' : 'Remover'}</button></td></tr>)}</tbody></table></div>
        <div className="cartoes" aria-label="Memória do valor a pagar">
          <div className="kpi"><span>Valor apurado</span><b>{brl(bruto)}</b><small>quantidade × preço do contrato</small></div>
          <div className="kpi"><span>− Retenções</span><b>{brl(ret)}</b><small>ISS, INSS e caução do contrato</small></div>
          <div className="kpi"><span>+ Créditos</span><b>{brl(cred)}</b><small /></div>
          <div className="kpi"><span>− Adiantamentos</span><b>{brl(adi)}</b><small /></div>
          <div className="kpi"><span>− Descontos</span><b>{brl(desc)}</b><small /></div>
          <div className="kpi"><span>= Valor a pagar</span><b className={liq < 0 ? 'neg' : ''}>{brl(liq)}</b><small>vai para o contas a pagar</small></div></div>
        {liq < 0 && <p className="erro">Os adiantamentos e descontos passam do valor a pagar. Deixe a diferença para a próxima medição: a medição não pode ser enviada negativa.</p>}</section>
      <Reuniao medicaoId={m.id} aberta v={vr} aoMudar={recAj} />
      <Assinatura medicaoId={m.id} aberta escreve={eh('diretor', 'engenheiro', 'controller')} antes={gravar} v={vr} />
      <Anexos tipo="terc_medicao" refId={m.id} obraId={obra.id} titulo="Notas, boletins e fotos da medição" podeAnexar podeRemover={eh('diretor', 'engenheiro')} sugestao="Nota fiscal do terceiro" />
      <div className="form" style={{ marginTop: 12 }}><label><span>Medição assinada, NF ou recibo do terceiro {anexo ? '· já anexado' : '· obrigatório para enviar quando não há assinatura pelo link'}</span>
        <input type="file" accept=".pdf,image/*" onChange={(e) => anexar(e.target.files[0])} aria-label="Documento do terceiro" /></label></div>
      <div className="form-acoes"><button type="button" className="sec" onClick={onClose}>Fechar</button><button data-grava type="button" className="sec" onClick={sugerir}>Sugerir pelos apontamentos, viagens, tickets e produção</button><button data-grava type="button" onClick={salvar}>Salvar quantidades</button></div>
    </Modal>
  )
}
