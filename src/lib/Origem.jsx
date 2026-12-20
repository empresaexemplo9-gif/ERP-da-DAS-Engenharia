import { sb, q } from './sb'
import { useDados, Erro, Carregando, Modal, Selo, brl, num, dataBR, mesBR, soma, tentar } from './util'

// Lançamentos de origem de uma linha de relatório: os mesmos registros que formam o custo realizado, com o documento e a nota quando há
export function OrigemCustos({ titulo, obras, ini, fim, servicos, ccs, onClose }) {
  const { dados, erro } = useDados(() => { const monta = () => { let c = sb.from('v_custos').select('*').in('obra_id', obras).gte('competencia', ini).lte('competencia', fim)
    if (servicos) c = c.in('servico', servicos); if (ccs) c = c.in('cc', ccs)
    return c.order('data').order('origem').order('id') }
    // o servidor devolve no máximo 1.000 linhas por consulta: busca as 3 primeiras páginas
    return Promise.all([0, 1000, 2000].map((i) => q(monta().range(i, i + 999)))).then((p) => p.flat()) }, [obras.join(','), ini, fim, (servicos || []).join(','), (ccs || []).join(',')])
  const abrir = (c) => tentar(async () => { const { data, error } = await sb.storage.from('anexos').createSignedUrl(c.anexo_path, 300); if (error) throw new Error(error.message); window.open(data.signedUrl, '_blank', 'noopener') })
  return (<Modal titulo={titulo} onClose={onClose} largo>
    {erro ? <Erro msg={erro} /> : !dados ? <Carregando /> : <>
      <div className="linha"><span>{dados.length} lançamento(s){dados.length === 3000 ? ' (mostrando os 3.000 primeiros)' : ''}</span><span>Total <b>{brl(soma(dados, (c) => c.valor))}</b></span></div>
      <div className="rolagem" style={{ maxHeight: 460 }}><table>
        <thead><tr><th>Data</th><th>Origem</th><th>Fornecedor / documento</th><th>Descrição</th><th>Serviço</th><th>CC</th><th className="dir">Qtd</th><th className="dir">Preço</th><th className="dir">Valor</th><th>Lançado por</th><th /></tr></thead>
        <tbody>{dados.map((c) => <tr key={c.id}><td>{dataBR(c.data)}</td><td>{c.origem}{c.pendente && <> <Selo tom="alerta">pendente</Selo></>}</td><td>{[c.fornecedor, c.documento].filter(Boolean).join(' · ') || '—'}</td><td>{c.descricao}</td><td>{c.servico}</td><td>{c.cc}</td>
          <td className="dir">{num(c.quantidade, 4)}</td><td className="dir">{brl(c.valor_unit)}</td><td className="dir">{brl(c.valor)}</td><td>{c.lancado_por || '—'}</td><td className="acoes">{c.anexo_path && <button className="link" onClick={() => abrir(c)}>NF</button>}</td></tr>)}
          {!dados.length && <tr><td colSpan="11" className="vazio">Nenhum lançamento nesta linha. Administração central e impostos sobre o faturamento são calculados e não têm lançamento de origem.</td></tr>}</tbody>
      </table></div></>}
  </Modal>)
}

const FALTA = { falta: true, linhas: [] }
// Documento de origem de um lançamento contábil (compra, custo, medição, movimento bancário ou pagamento)
export function OrigemContabil({ l, onClose }) {
  const [tipo, id] = l.origem === 'pagamento' ? [String(l.origem_id).split(':')[0], String(l.origem_id).split(':').slice(1).join(':')] : [l.origem, l.origem_id]
  const uuid = /^[0-9a-f-]{36}$/i.test(id)
  const { dados, erro } = useDados(async () => {
    if (!uuid) return { linhas: [] }
    if (l.origem === 'compra') { const c = await q(sb.from('compras').select('tipo_doc, numero, data_emissao, status, obs, fornecedores(razao), compra_itens(descricao, quantidade, unidade, valor_unit, valor_total, servico, cc)').eq('id', id).maybeSingle())
      return !c ? FALTA : { linhas: [['Documento', `${c.tipo_doc} ${c.numero}`], ['Fornecedor', c.fornecedores?.razao], ['Emissão', dataBR(c.data_emissao)], ['Situação', c.status], ['Observação', c.obs]], itens: c.compra_itens } }
    if (l.origem === 'pagamento' && tipo === 'compra') { const p = await q(sb.from('compra_parcelas').select('numero, vencimento, valor, compras(tipo_doc, numero, data_emissao, fornecedores(razao))').eq('id', id).maybeSingle())
      return !p ? FALTA : { linhas: [['Documento', `${p.compras?.tipo_doc} ${p.compras?.numero}`], ['Fornecedor', p.compras?.fornecedores?.razao], ['Parcela', p.numero], ['Vencimento', dataBR(p.vencimento)], ['Valor da parcela', brl(p.valor)]] } }
    if (l.origem === 'custo' || (l.origem === 'pagamento' && tipo === 'terceiro')) { const c = await q(sb.from('lancamentos_custo').select('*').eq('id', id).maybeSingle())
      return !c ? FALTA : { linhas: [['Origem', c.origem], ['Data', dataBR(c.data)], ['Descrição', c.descricao], ['Serviço', c.servico], ['Centro de custo', c.cc], ['Documento', c.documento], ['Valor', brl(c.valor)], ['Lançado por', c.lancado_por]] } }
    if (l.origem === 'medicao') { const m = await q(sb.from('medicoes').select('competencia, status, nf_numero, nf_data, nf_valor').eq('id', id).maybeSingle())
      return !m ? FALTA : { linhas: [['Medição', mesBR(m.competencia)], ['Situação', m.status], ['NF', m.nf_numero], ['Data da NF', dataBR(m.nf_data)], ['Valor da NF', m.nf_valor != null ? brl(m.nf_valor) : null]] } }
    if (l.origem === 'movimento') { const m = await q(sb.from('fin_movimentos').select('*').eq('id', id).maybeSingle())
      return !m ? FALTA : { linhas: [['Tipo', m.tipo], ['Data', dataBR(m.data)], ['Descrição', m.descricao], ['Valor', brl(m.valor)], ['Lançado por', m.criado_por]] } }
    return { linhas: [] }
  }, [l.origem, l.origem_id])
  const NOME = { compra: 'Compra', custo: 'Lançamento de custo', medicao: 'Medição', movimento: 'Movimento bancário', pagamento: 'Pagamento de título' }
  return (<Modal titulo={`Origem do lançamento · ${NOME[l.origem] || l.origem}`} onClose={onClose}>
    <table><tbody><tr><td>Lançamento contábil</td><td>{dataBR(l.data)} · {l.evento} · {brl(l.valor)}</td></tr><tr><td>Histórico</td><td>{l.historico}</td></tr><tr><td>Débito / crédito</td><td>{l.debito} / {l.credito}</td></tr>
      {l.origem === 'pagamento' && <tr><td>Título pago</td><td>{tipo}{uuid ? '' : ' · ' + id}</td></tr>}</tbody></table>
    {erro ? <Erro msg={erro} /> : !dados ? <Carregando /> : dados.falta ? <p className="nota">O documento de origem não está mais disponível ou o seu perfil não tem acesso a ele.</p> : <>
      {dados.linhas.length > 0 && <><h4>Documento de origem</h4><table><tbody>{dados.linhas.filter(([, v]) => v != null && v !== '').map(([k, v]) => <tr key={k}><td>{k}</td><td>{v}</td></tr>)}</tbody></table></>}
      {!dados.linhas.length && <p className="nota">Este título (folha, guia, evento ou locação) está no Financeiro; o detalhe por colaborador fica na folha.</p>}
      {dados.itens?.length > 0 && <div className="rolagem"><table><thead><tr><th>Item</th><th className="dir">Qtd</th><th className="dir">Preço</th><th className="dir">Valor</th><th>Serviço</th><th>CC</th></tr></thead>
        <tbody>{dados.itens.map((i, k) => <tr key={k}><td>{i.descricao}</td><td className="dir">{num(i.quantidade, 4)} {i.unidade}</td><td className="dir">{brl(i.valor_unit)}</td><td className="dir">{brl(i.valor_total)}</td><td>{i.servico}</td><td>{i.cc}</td></tr>)}</tbody></table></div>}</>}
  </Modal>)
}
