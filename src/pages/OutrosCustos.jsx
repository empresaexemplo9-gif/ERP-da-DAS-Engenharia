import { Crud } from '../lib/Crud'
import { sb, q, todos } from '../lib/sb'
import { useState } from 'react'
import { hojeISO, useDados, dataBR, brl, tentar, avisar } from '../lib/util'
import { useApp } from '../App'

export default function OutrosCustos() {
  const { obra, servicos, ccs, eh } = useApp()
  const { dados: forn } = useDados(() => q(sb.from('fornecedores').select('id, razao').order('razao')), [])
  const { dados: cx, recarregar: recx } = useDados(() => q(sb.rpc('caixa_saldo', { p_obra: obra.id })).then((r) => (Array.isArray(r) ? r[0] : r)), [obra.id])
  const { dados: pagas } = useDados(() => q(sb.rpc('caixa_reposicoes_pagas', { p_obra: obra.id })).catch(() => []), [obra.id])
  const [mesAloj, setMesAloj] = useState(hojeISO().slice(0, 7)); const [v, setV] = useState(0)
  const gerarAloj = () => tentar(async () => { const n = await q(sb.rpc('alojamento_gerar', { p_obra: obra.id, p_comp: mesAloj + '-01' })); avisar(n ? `${n} aluguel(éis) lançado(s) no custo e nas contas a pagar.` : 'Nenhum aluguel novo: os imóveis vigentes já foram lançados neste mês.', 'ok') }, () => setV((x) => x + 1))
  const soCaixa = eh('adm')   // o ADM da obra lança só o caixa da obra
  return (
    <>
      {soCaixa && <CustosObra obra={obra} />}
      <p className="nota">Custos que não nascem de NF de fornecedor: folha do mês (resumo por serviço e CC), medições de terceiros, caixa da obra e ajustes. Toda despesa do caixa precisa do comprovante anexado; o saldo em mãos é o que foi entregue ao responsável menos o que foi gasto.
        A medição de equipamentos é gerada na tela “Equipamentos e diesel”. A medição de terceiro e a locação de equipamento alugado viram conta a pagar no financeiro. A competência é a data do lançamento. Correções são feitas por cancelamento (exclusão lógica).</p>
      {cx && <div className="cartoes">
        <div className="kpi"><span>Caixa da obra · entregue</span><b>{brl(cx.entregue)}</b><small>{cx.ultima_reposicao ? 'última entrega ou reposição em ' + dataBR(cx.ultima_reposicao) : 'nenhuma entrega registrada'}{Number(cx.reposto) > 0 ? ' · ' + brl(cx.reposto) + ' em reposições pagas pelo financeiro' : ''}</small></div>
        <div className="kpi"><span>Gasto com comprovante</span><b>{brl(cx.gasto)}</b>{Number(cx.a_repor) > 0.005 || Number(cx.aguardando) > 0.005 ? <small>{[Number(cx.a_repor) > 0.005 && brl(cx.a_repor) + ' a repor', Number(cx.aguardando) > 0.005 && brl(cx.aguardando) + ' de reposição aguardando pagamento'].filter(Boolean).join(' · ')}</small> : null}</div>
        <div className={'kpi' + (Number(cx.saldo) < 0 ? ' destaque' : '')}><span>Saldo em mãos</span><b>{brl(cx.saldo)}</b><small>fundo fixo da obra: {brl(cx.fundo)}</small></div>
      </div>}
      <Crud table="caixa_reposicoes" titulo="Caixa da obra: dinheiro entregue ao responsável" filter={{ obra_id: obra.id }} order="data" asc={false} podeEditar={eh('diretor', 'controller')} aoMudar={recx} vazio="Nenhuma entrega de dinheiro registrada." cols={[
        { k: 'data', label: 'Data', type: 'date', req: true, def: hojeISO }, { k: 'valor', label: 'Valor entregue', type: 'money', req: true }, { k: 'responsavel', label: 'Responsável pelo caixa', req: true },
        { k: 'documento', label: 'Documento (PIX, cheque, recibo)' }, { k: 'obs', label: 'Observação', hide: true }, { k: 'criado_por', label: 'Registrado por', ro: true }]} />
      {pagas && pagas.length > 0 && <section className="bloco"><div className="bloco-topo"><h3>Caixa da obra: reposições pagas pelo financeiro</h3></div>
        <p className="nota">Entram sozinhas no dinheiro entregue quando o título de reposição é pago em contas a pagar. Não registre a mesma entrega de novo no quadro acima: ele é só para o fundo inicial e para entregas feitas fora do contas a pagar.</p>
        <div className="rolagem"><table><thead><tr><th>Pago em</th><th>Título</th><th>Forma</th><th>Conta</th><th className="dir">Valor</th><th>Pago por</th></tr></thead><tbody>
          {pagas.map((x, i) => <tr key={i}><td>{dataBR(x.data)}</td><td>{x.descricao}</td><td>{x.forma || '—'}</td><td>{x.conta || '—'}</td><td className="dir">{brl(x.valor)}</td><td>{x.por || '—'}</td></tr>)}</tbody></table></div>
      </section>}
      {<Crud table="alojamentos" titulo="Alojamentos e imóveis alugados" filter={{ obra_id: obra.id }} order="inicio" asc={false} podeEditar={eh('diretor', 'engenheiro', 'controller', 'adm')} vazio="Nenhum imóvel alugado nesta obra."
        cols={[
        { k: 'descricao', label: 'Imóvel', req: true }, { k: 'endereco', label: 'Endereço', hide: true },
        { k: 'fornecedor_id', label: 'Locador (fornecedor)', type: 'select', req: true, options: (forn || []).map((f) => ({ v: f.id, l: f.razao })) },
        { k: 'valor_mensal', label: 'Aluguel mensal', type: 'money', req: true }, { k: 'dia_vencimento', label: 'Dia do vencimento', type: 'number', req: true, def: 10, dica: 'Do mês seguinte ao de competência.' },
        { k: 'uso', label: 'Uso', lista: ['Alojamento', 'Escritório', 'Canteiro', 'Depósito', 'Refeitório', 'República de encarregados'], dica: 'Para que o imóvel é usado.' }, { k: 'capacidade', label: 'Vagas', type: 'number' }, { k: 'inicio', label: 'Início', type: 'date', req: true, def: hojeISO }, { k: 'fim', label: 'Fim', type: 'date', fmt: (x) => (x ? dataBR(x) : 'em vigor') },
        { k: 'servico', label: 'Serviço', type: 'select', req: true, def: 'C.INDIRETO', hide: true, options: servicos.map((s) => ({ v: s.codigo, l: s.codigo })) },
        { k: 'cc', label: 'CC', type: 'select', req: true, def: 'CC0016', hide: true, options: ccs.map((c) => ({ v: c.codigo, l: `${c.codigo} · ${c.nome}` })) },
        { k: 'contrato_path', label: 'Contrato', type: 'file', bucket: 'anexos', pasta: `${obra.id}/alojamentos` }, { k: 'obs', label: 'Observação', hide: true }]} />}
      {eh('diretor', 'engenheiro', 'controller') && <p className="linha"><span className="nota">Aluguel dos imóveis vigentes em</span> <input type="month" value={mesAloj} onChange={(e) => e.target.value && setMesAloj(e.target.value)} aria-label="Mês do aluguel" />
        <button data-grava className="sec" onClick={gerarAloj}>Lançar aluguel do mês</button><span className="nota">Vai para o custo (centro de custo de aluguéis) e vira conta a pagar ao locador; contrato que começa ou termina no mês entra proporcional.</span></p>}
      <Crud key={v} table="lancamentos_custo" titulo="Lançamentos de custo" acoes={(r, rec) => r.origem === 'terceiro' && !r.cancelado && ((r.aprovacao === 'aguardando_engenheiro' && eh('engenheiro', 'diretor')) || (r.aprovacao === 'aguardando_diretor' && eh('diretor')))
        && <button data-grava className="link" onClick={() => tentar(() => q(sb.rpc('custo_terceiro_aprovar', { p_id: r.id })), () => { rec(); recx && recx() }, 'Custo de terceiro aprovado.')}>Aprovar</button>} filter={{ obra_id: obra.id }} order="data" asc={false} podeExcluir={false} aoMudar={recx}
        travada={(r) => (r.origem === 'equipamento' ? 'Vem da medição de equipamentos: refaça a medição do mês ou lance um ajuste.' : r.origem === 'folha' && /^(FOLHA \d{2}\/\d{4}|DGP [0-9a-f]{8}|EVT [0-9a-f]{8})/.test(r.ref || '') ? 'Gerado pela folha, pelo DGP ou por férias, 13º e rescisão: muda refazendo o documento de origem ou por um ajuste.' : null)} cols={[
        { k: 'data', label: 'Data', type: 'date', req: true, def: hojeISO },
        { k: 'origem', label: 'Origem', type: 'select', req: true, def: soCaixa ? 'caixa' : undefined, options: soCaixa ? [{ v: 'caixa', l: 'Caixa da obra' }] : [{ v: 'folha', l: 'Folha' }, { v: 'terceiro', l: 'Terceiro / subempreiteiro' }, { v: 'caixa', l: 'Caixa da obra' }, { v: 'ajuste', l: 'Ajuste' }],
          fmt: (v) => v },
        { k: 'servico', label: 'Serviço', type: 'select', req: true, options: servicos.map((s) => ({ v: s.codigo, l: s.codigo })) },
        { k: 'cc', label: 'CC', type: 'select', req: true, options: ccs.map((c) => ({ v: c.codigo, l: `${c.codigo} · ${c.nome}` })), fmt: (v) => v },
        { k: 'descricao', label: 'Descrição', req: true }, { k: 'ref', label: 'Documento / referência' },
        { k: 'fornecedor_id', label: 'Terceiro (fornecedor)', type: 'select', hide: true, options: (forn || []).map((f) => ({ v: f.id, l: f.razao })), dica: 'Custo de terceiro vira conta a pagar no financeiro depois de aprovado pelo engenheiro e pelo diretor.' },
        { k: 'vencimento', label: 'Vencimento', type: 'date', hide: true, dica: 'Só para medição de terceiro. Em branco = data + prazo do fornecedor (ou 30 dias).', fmt: (v) => dataBR(v) },
        { k: 'quantidade', label: 'Quantidade', type: 'number', hide: true }, { k: 'valor_unit', label: 'Valor unitário', type: 'money', hide: true },
        { k: 'valor', label: 'Valor', type: 'money', req: true }, { k: 'anexo_path', label: 'Comprovante', type: 'file', bucket: 'anexos', pasta: `${obra.id}/custos`, dica: 'Obrigatório no caixa da obra (nota, cupom ou recibo).' },
        { k: 'responsavel', label: 'Responsável (caixa)', hide: true },
        { k: 'cancelado', label: 'Cancelado', type: 'bool' }, { k: 'cancelado_motivo', label: 'Motivo do cancelamento', hide: true, dica: 'Obrigatório ao cancelar. Fica registrado com o seu nome e a data.' },
        { k: 'aprovacao', label: 'Aprovação (terceiro)', ro: true, fmt: (v, r) => (r.origem !== 'terceiro' || !v ? '—' : v === 'aprovada' ? `aprovado por ${r.aprovado_por || '—'}` : v === 'aguardando_engenheiro' ? 'aguardando engenheiro' : 'aguardando diretor') },
        { k: 'criado_por_nome', label: 'Lançado por', ro: true },
      ]} />
    </>
  )
}

// consulta dos custos da obra para o ADM: o que ele tem permissão de ver (compras e lançamentos, sem a folha), por serviço e centro de custo
function CustosObra({ obra }) {
  const { ccs } = useApp()
  const [mes, setMes] = useState(() => hojeISO().slice(0, 7))
  const { dados } = useDados(() => todos(() => sb.from('v_custos').select('servico, cc, origem, valor, pendente').eq('obra_id', obra.id).eq('competencia', mes + '-01').order('origem').order('id')).catch(() => []), [obra.id, mes])
  if (!dados) return null
  const g = {}; for (const c of dados) { const k = c.servico + '|' + c.cc; g[k] = g[k] || { servico: c.servico, cc: c.cc, v: 0, p: 0 }; g[k].v += Number(c.valor); if (c.pendente) g[k].p += Number(c.valor) }
  const ls = Object.values(g).sort((a, b) => a.servico.localeCompare(b.servico) || a.cc.localeCompare(b.cc))
  return (<section className="bloco"><div className="bloco-topo"><h3>Custos da obra no mês (consulta)</h3><input type="month" value={mes} onChange={(e) => e.target.value && setMes(e.target.value)} aria-label="Mês dos custos" /></div>
    <div className="rolagem" style={{ maxHeight: 380 }}><table><thead><tr><th>Serviço</th><th>Centro de custo</th><th className="dir">Custo lançado</th><th className="dir">Aguardando aprovação</th></tr></thead>
      <tbody>{ls.map((l) => <tr key={l.servico + l.cc}><td>{l.servico}</td><td>{l.cc} · {ccs.find((c) => c.codigo === l.cc)?.nome}</td><td className="dir">{brl(l.v)}</td><td className="dir">{l.p ? brl(l.p) : ''}</td></tr>)}
        {!ls.length && <tr><td colSpan="4" className="vazio">Nenhum custo lançado neste mês.</td></tr>}
        {ls.length > 0 && <tr className="total"><td colSpan="2">Total</td><td className="dir">{brl(ls.reduce((a, l) => a + l.v, 0))}</td><td className="dir">{brl(ls.reduce((a, l) => a + l.p, 0))}</td></tr>}</tbody></table></div>
    <p className="nota">Compras e lançamentos da obra por serviço e centro de custo. A folha de pagamento não aparece para o seu perfil.</p></section>)
}
