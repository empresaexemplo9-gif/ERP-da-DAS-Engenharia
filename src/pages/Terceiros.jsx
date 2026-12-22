import { useState } from 'react'
import { Crud } from '../lib/Crud'
import { sb, q } from '../lib/sb'
import { useDados, Erro, brl, num, mesBR, dataBR, hojeISO, soma, Selo, tentar, avisar, Carregando, confirmar, perguntar, Modal } from '../lib/util'
import { useApp } from '../App'
import { Anexos } from '../lib/Anexos'

export const FORMAS = { mensal: 'Mensal', diaria: 'Diária', transporte: 'Transporte', producao: 'Produção' }
const optForma = Object.entries(FORMAS).map(([v, l]) => ({ v, l }))

const ST_C = { rascunho: ['Rascunho', ''], aprovado: ['Aprovado', 'ok'], encerrado: ['Encerrado', ''] }
const ST_M = { rascunho: ['Rascunho', ''], aguardando_engenheiro: ['Aguardando engenheiro', 'alerta'], aguardando_diretor: ['Aguardando diretor', 'alerta'], aprovada: ['Aprovada', 'ok'], devolvida: ['Devolvida', 'ruim'], cancelada: ['Cancelada', ''] }

// Subempreiteiros e carreteiros: contrato com itens e retenções, medição mensal com aprovação em dois níveis
export default function Terceiros() {
  const { obra, servicos, ccs, eh } = useApp()
  const [sel, setSel] = useState(null)
  const [v, setV] = useState(0)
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
      { k: 'inicio', label: 'Início', type: 'date', req: true, def: c.inicio }, { k: 'fim', label: 'Fim (em branco = sem prazo)', type: 'date', def: c.fim || '' }], { ok: 'Gravar' })
    r && tentar(() => q(sb.from('terc_contratos').update({ numero: r.numero || null, objeto: r.objeto, forma_pagamento: r.forma || null, equipamento_id: r.equip || null, inicio: r.inicio, fim: r.fim || null }).eq('id', c.id)), recarregar)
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
      <p className="nota">Contrato de subempreiteiro ou carreteiro com itens, preços e retenções. A medição do mês passa pelo engenheiro e pelo diretor; aprovada, lança o custo no serviço e centro de custo de cada item
        e gera uma conta a pagar pelo valor líquido das retenções. O saldo do contrato trava medições acima do contratado.</p>
      <section className="bloco"><div className="bloco-topo"><h3>Contratos de terceiros</h3>{escreve && <button onClick={novo}>+ Novo contrato</button>}</div>
      <div className="rolagem"><table><thead><tr><th>Nº</th><th>Terceiro</th><th>Objeto</th><th>Pagamento</th><th>Vigência</th><th className="dir">Retenções</th><th>Situação</th><th /></tr></thead>
        <tbody>{contratos.length === 0 && <tr><td colSpan={8} className="vazio">Nenhum contrato de terceiro nesta obra.</td></tr>}
          {contratos.map((x) => <tr key={x.id}>
            <td>{x.numero || '—'}</td><td>{nomeF(x.fornecedor_id)}</td><td>{x.objeto}{x.equipamento_id && nomeEq(x.equipamento_id) ? <><br /><small className="nota">equipamento {nomeEq(x.equipamento_id)}</small></> : null}</td><td>{FORMAS[x.forma_pagamento] || 'conforme os itens'}</td><td>{dataBR(x.inicio)} a {x.fim ? dataBR(x.fim) : 'sem prazo'}</td>
            <td className="dir">{num(Number(x.ret_iss_pct) + Number(x.ret_inss_pct) + Number(x.caucao_pct))}%</td>
            <td><Selo tom={ST_C[x.status][1]}>{ST_C[x.status][0]}</Selo>{x.aprovado_por && <><br /><small className="nota">{x.aprovado_por}</small></>}</td>
            <td className="acoes"><button className="link" onClick={() => setSel(x.id === sel ? null : x.id)}>{x.id === sel ? 'Fechar' : 'Abrir'}</button></td></tr>)}</tbody></table></div></section>
      {c && <>
        <section className="bloco"><div className="bloco-topo"><h3>{nomeF(c.fornecedor_id)} · {c.objeto}</h3>
          <span className="linha">{c.status === 'rascunho' && eh('diretor') && <button onClick={() => acao('aprovar')}>Aprovar contrato</button>}
            {c.status === 'rascunho' && escreve && <button className="sec" onClick={editar}>Editar dados</button>}
            {c.status === 'rascunho' && escreve && <button className="sec perigo" onClick={excluir}>Excluir rascunho</button>}
            {c.status === 'aprovado' && eh('diretor') && <button className="sec" onClick={() => acao('encerrar')}>Encerrar contrato</button>}</span></div>
        <p className="nota">{c.numero ? 'Contrato nº ' + c.numero + ' · ' : ''}pagamento: {(FORMAS[c.forma_pagamento] || 'conforme os itens').toLowerCase()}{c.equipamento_id && nomeEq(c.equipamento_id) ? ' · equipamento ' + nomeEq(c.equipamento_id) : ''} · ISS {num(c.ret_iss_pct)}% · INSS {num(c.ret_inss_pct)}% · caução {num(c.caucao_pct)}%{c.status === 'rascunho' && ' · aguardando aprovação do diretor: inclua os itens abaixo'}</p></section>
        {c.status === 'rascunho'
          ? <Crud table="terc_itens" titulo="Itens do contrato" filter={{ contrato_id: c.id }} order="descricao" podeEditar={escreve} aoMudar={() => setV((n) => n + 1)} cols={[
            { k: 'descricao', label: 'Item', req: true }, { k: 'unidade', label: 'Unidade', req: true, def: 'un' },
            { k: 'quantidade', label: 'Quantidade', type: 'number', req: true }, { k: 'preco', label: 'Preço unitário', type: 'money', req: true },
            { k: 'servico', label: 'Serviço', type: 'select', req: true, options: servicos.map((s) => ({ v: s.codigo, l: s.codigo })) },
            { k: 'cc', label: 'CC', type: 'select', req: true, options: ccs.map((x) => ({ v: x.codigo, l: `${x.codigo} · ${x.nome}` })), fmt: (x) => x },
            { k: 'base', label: 'Quantidade da medição vem de', type: 'select', options: [['viagens', 'Viagens das fichas (carreteiro)'], ['momento', 'Momento de transporte das fichas'], ['volume', 'Volume transportado das fichas'], ['diarias', 'Dias com viagem (diária)'], ['horas', 'Horas trabalhadas das fichas'], ['producao', 'Produção do mês no serviço (mesma unidade)'], ['mensal', 'Valor mensal (proporcional aos dias de vigência no mês)']].map(([v, l]) => ({ v, l })), dica: 'Em branco: digitada na medição. Com origem definida, a medição sugere a quantidade do mês.', fmt: (x) => x || 'digitada' }]} />
          : <Saldos contrato={c} v={v} />}
        <Anexos tipo="terc_contrato" refId={c.id} obraId={obra.id} titulo="Documento do contrato" podeAnexar={escreve} podeRemover={eh('diretor')} sugestao="Contrato assinado" />
        {c.status !== 'rascunho' && <MedicoesTerc contrato={c} escreve={escreve} aoMudar={() => setV((n) => n + 1)} v={v} />}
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

function MedicoesTerc({ contrato, escreve, aoMudar, v }) {
  const { obra, eh } = useApp()
  const [ab, setAb] = useState(null)
  const { dados, erro, recarregar } = useDados(() => q(sb.from('terc_medicoes').select('*, terc_medicao_itens(item_id, quantidade)').eq('contrato_id', contrato.id).order('competencia', { ascending: false }).order('criado_em', { ascending: false })), [contrato.id, v])
  const { dados: itens } = useDados(() => q(sb.rpc('terc_saldos', { p_contrato: contrato.id })), [contrato.id, v])
  const mudou = () => { recarregar(); aoMudar() }
  const nova = async () => {
    const r = await perguntar('Nova medição do terceiro', [{ k: 'mes', label: 'Competência (mês da medição)', type: 'date', req: true, def: hojeISO() }, { k: 'documento', label: 'Número do boletim, NF ou recibo' },
      { k: 'vencimento', label: 'Vencimento (em branco = fim do mês + prazo do fornecedor)', type: 'date' }])
    if (!r) return
    tentar(async () => { const [n] = await q(sb.from('terc_medicoes').insert({ contrato_id: contrato.id, obra_id: obra.id, competencia: r.mes.slice(0, 7) + '-01', documento: r.documento || null, vencimento: r.vencimento || null }).select('*, terc_medicao_itens(item_id, quantidade)')); setAb(n) }, mudou)
  }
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
    <div className="bloco-topo"><h3>Medições do terceiro</h3>{escreve && contrato.status === 'aprovado' && <button onClick={nova}>+ Nova medição</button>}</div>
    <div className="rolagem"><table><thead><tr><th>Competência</th><th>Documento</th><th className="dir">Bruto</th><th className="dir">Retenções</th><th className="dir">Líquido</th><th>Situação</th><th /></tr></thead>
      <tbody>{dados.length === 0 && <tr><td colSpan={7} className="vazio">Nenhuma medição neste contrato.</td></tr>}
        {dados.map((m) => { const bruto = m.status === 'aprovada' ? m.bruto : soma(m.terc_medicao_itens, (i) => i.quantidade * ((itens || []).find((s) => s.item_id === i.item_id)?.preco || 0))
          const ret = m.status === 'aprovada' ? m.retencoes : bruto * (Number(contrato.ret_iss_pct) + Number(contrato.ret_inss_pct) + Number(contrato.caucao_pct)) / 100
          return <tr key={m.id}><td>{mesBR(m.competencia)}</td><td>{m.documento || '—'}{m.anexo_path && <><br /><button className="link" onClick={() => abrirAnexo(m)}>Abrir documento</button></>}</td>
            <td className="dir">{brl(bruto)}</td><td className="dir">{brl(ret)}</td><td className="dir"><b>{brl(bruto - ret)}</b></td>
            <td><Selo tom={ST_M[m.status][1]}>{ST_M[m.status][0]}</Selo>{m.motivo && <><br /><small className="nota">{m.motivo}</small></>}{m.aprovado_por && <><br /><small className="nota">{m.aprovado_por}</small></>}</td>
            <td className="acoes">{escreve && ['rascunho', 'devolvida'].includes(m.status) && <button className="link" onClick={() => setAb(m)}>Preencher</button>}
              {pode(m, 'enviar') && <button className="link" onClick={() => transicao(m, 'enviar')}>Enviar</button>}
              {pode(m, 'aprovar') && <><button className="link" onClick={() => transicao(m, 'aprovar')}>Aprovar</button><button className="link" onClick={() => transicao(m, 'devolver')}>Devolver</button></>}
              {pode(m, 'cancelar') && <button className="link perigo" onClick={() => transicao(m, 'cancelar')}>Cancelar</button>}</td></tr> })}</tbody></table></div>
    {ab && <Preencher m={ab} itens={itens || []} obra={obra} onClose={() => { setAb(null); mudou() }} />}
  </section>)
}

function Preencher({ m, itens, obra, onClose }) {
  const [qt, setQt] = useState(() => Object.fromEntries((m.terc_medicao_itens || []).map((i) => [i.item_id, String(i.quantidade)])))
  const [anexo, setAnexo] = useState(m.anexo_path)
  const n = (x) => Number(String(x || '').replace(',', '.')) || 0
  const salvar = () => tentar(async () => {
    for (const s of itens) if (n(qt[s.item_id]) > Number(s.saldo) - Number(s.em_aprovacao)) throw new Error(`"${s.descricao}": a quantidade passa do saldo do contrato (${num(Number(s.saldo) - Number(s.em_aprovacao))} ${s.unidade}).`)
    // troca as quantidades numa transação só: se a conexão cair, a medição fica como estava
    await q(sb.rpc('terc_medicao_gravar', { p_medicao: m.id, p_itens: itens.filter((s) => n(qt[s.item_id]) > 0).map((s) => ({ item_id: s.item_id, quantidade: n(qt[s.item_id]) })) }))
  }, onClose, 'Medição salva.')
  // quantidade do mês puxada das fichas de viagens conferidas e da produção, para os itens que têm origem definida no contrato
  const sugerir = () => tentar(async () => { const sg = await q(sb.rpc('terc_sugestao', { p_medicao: m.id }))
    if (!sg.length) return avisar('Nenhum item deste contrato tem origem de quantidade definida. Informe “Quantidade da medição vem de” nos itens do contrato (em rascunho) ou digite.', 'alerta')
    setQt((a) => ({ ...a, ...Object.fromEntries(sg.map((x) => [x.item_id, String(x.quantidade)])) })); avisar('Quantidades sugeridas pelas fichas de viagens e pela produção do mês. Confira antes de salvar.', 'ok') })
  const anexar = (arq) => arq && tentar(async () => {
    const caminho = `${obra.id}/terceiros/${m.id}/${Date.now()}-${arq.name.replace(/[^\w.\-]/g, '_')}`; const { error } = await sb.storage.from('anexos').upload(caminho, arq); if (error) throw new Error(error.message)
    await q(sb.from('terc_medicoes').update({ anexo_path: caminho }).eq('id', m.id)); setAnexo(caminho) }, null, 'Documento anexado.')
  return (
    <Modal titulo={'Medição de ' + mesBR(m.competencia)} onClose={onClose} largo>
      <div className="rolagem"><table><thead><tr><th>Item</th><th>Un.</th><th className="dir">Preço</th><th className="dir">Saldo disponível</th><th className="dir">Quantidade do mês</th><th className="dir">Valor</th></tr></thead>
        <tbody>{itens.map((s) => <tr key={s.item_id}><td>{s.descricao}</td><td>{s.unidade}</td><td className="dir">{brl(s.preco)}</td><td className="dir">{num(Number(s.saldo) - Number(s.em_aprovacao))}</td>
          <td className="dir"><input style={{ width: 110, textAlign: 'right' }} inputMode="decimal" value={qt[s.item_id] || ''} onChange={(e) => setQt({ ...qt, [s.item_id]: e.target.value })} aria-label={'Quantidade de ' + s.descricao} /></td>
          <td className="dir">{brl(n(qt[s.item_id]) * s.preco)}</td></tr>)}</tbody>
        <tfoot><tr><td colSpan={5}>Bruto da medição</td><td className="dir">{brl(soma(itens, (s) => n(qt[s.item_id]) * s.preco))}</td></tr></tfoot></table></div>
      <div className="form" style={{ marginTop: 12 }}><label><span>Medição assinada, NF ou recibo do terceiro {anexo ? '· já anexado' : '· obrigatório para enviar'}</span>
        <input type="file" accept=".pdf,image/*" onChange={(e) => anexar(e.target.files[0])} aria-label="Documento do terceiro" /></label></div>
      <div className="form-acoes"><button type="button" className="sec" onClick={onClose}>Fechar</button><button type="button" className="sec" onClick={sugerir}>Sugerir pelas viagens e produção</button><button type="button" onClick={salvar}>Salvar quantidades</button></div>
    </Modal>
  )
}
