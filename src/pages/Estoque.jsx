import { useState } from 'react'
import { sb, q, todos } from '../lib/sb'
import { Crud } from '../lib/Crud'
import { useDados, Erro, Carregando, Selo, num, brl, pct, dataBR, hojeISO, fimDoMes, soma, tentar, avisar, perguntar } from '../lib/util'
import { baixarExcel } from '../lib/xlsx'
import { useApp } from '../App'
import { EntradasTicket, PrevistoComprado, SemBaixa } from './EntradasTicket'

const ORIG = { compra: 'Compra', ticket: 'Entrada por ticket', producao: 'Aplicado na produção', requisicao: 'Requisição avulsa', transferencia: 'Transferência', inventario: 'Ajuste de inventário', abastecimento: 'Abastecimento de equipamento', ficha: 'Ficha de campo' }

// pedidos de carga de diesel em aberto e recentes
function PedidosCarga({ obra, n, deps, pode }) {
  const { dados, recarregar } = useDados(() => q(sb.from('diesel_pedidos').select('*').eq('obra_id', obra.id).order('data', { ascending: false }).limit(30)), [obra.id, n])
  if (!dados || !dados.length) return null
  const mudar = (p, status) => tentar(() => q(sb.from('diesel_pedidos').update({ status, atendido_em: status === 'atendido' ? hojeISO() : null }).eq('id', p.id)), recarregar)
  return (<section className="bloco"><div className="bloco-topo"><h3>Pedidos de carga de diesel</h3></div>
    <table><thead><tr><th>Data</th><th>Tanque</th><th className="dir">Litros</th><th>Pedido por</th><th>Observação</th><th>Situação</th><th /></tr></thead>
      <tbody>{dados.map((p) => <tr key={p.id}><td>{dataBR(p.data)}</td><td>{deps.find((d) => d.id === p.deposito_id)?.nome || '—'}</td><td className="dir">{num(p.litros)}</td><td>{p.pedido_por}</td><td>{p.obs || ''}</td>
        <td><Selo tom={p.status === 'pedido' ? 'alerta' : p.status === 'atendido' ? 'ok' : undefined}>{p.status === 'pedido' ? 'aguardando a carga' : p.status === 'atendido' ? `atendido em ${dataBR(p.atendido_em)}` : 'cancelado'}</Selo></td>
        <td className="acoes">{pode && p.status === 'pedido' && <><button data-grava className="link" onClick={() => mudar(p, 'atendido')}>Carga chegou</button><button data-grava className="link perigo" onClick={() => mudar(p, 'cancelado')}>Cancelar</button></>}</td></tr>)}</tbody></table>
    <p className="nota">A entrada do diesel no tanque continua sendo a compra lançada com o depósito de destino; aqui fica o registro de quem pediu, quando e quanto.</p></section>)
}

export default function Estoque() {
  const { obra, eh } = useApp()
  const pode = eh('diretor', 'engenheiro', 'controller', 'adm', 'adm_equip')
  const [aba, setAba] = useState('saldo'); const [ate, setAte] = useState(''); const [mes, setMes] = useState(hojeISO().slice(0, 7)); const [n, setN] = useState(0)
  const { dados, erro, recarregar } = useDados(async () => {
    const iniM = mes + '-01', fimM = fimDoMes(iniM)
    const [just, movs, deps, ins, saldos, saldosMes, movsMes] = await Promise.all([
      sb.from('est_justificativas').select('*').eq('obra_id', obra.id).then((x) => x.data || []),
      q(sb.from('v_estoque_mov').select('*').eq('obra_id', obra.id).order('data', { ascending: false }).limit(1000)), q(sb.from('depositos').select('*').eq('obra_id', obra.id).order('nome')),
      q(sb.from('insumos').select('*').eq('estoque', true).order('descricao')),
      // saldos somados no banco (a lista de movimentos da tela é só a mais recente)
      todos(() => sb.rpc('estoque_saldo', { p_obra: obra.id, p_ate: ate || null }).order('deposito_id').order('insumo_id')), todos(() => sb.rpc('estoque_saldo', { p_obra: obra.id, p_ate: fimM }).order('deposito_id').order('insumo_id')),
      todos(() => sb.from('v_estoque_mov').select('*').eq('obra_id', obra.id).gte('data', iniM).lte('data', fimM).order('data').order('deposito_id').order('insumo_id').order('origem').order('documento').order('quantidade').order('por'))])
    return { movs, deps, ins, just, saldos: saldos.map((x) => ({ ...x, saldo: Number(x.saldo) })), saldosMes, movsMes }
  }, [obra.id, n, ate, mes])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const dep = (id) => dados.deps.find((d) => d.id === id)?.nome || '—'
  // pedido de carga de diesel para o tanque: fica registrado até a carga chegar (a compra dá a entrada no estoque)
  const pedirCarga = async (s) => { const r = await perguntar('Pedido de carga · ' + dep(s.deposito_id), [{ k: 'litros', label: 'Litros pedidos', type: 'number', req: true }, { k: 'data', label: 'Data do pedido', type: 'date', req: true, def: hojeISO() }, { k: 'obs', label: 'Observação (fornecedor, previsão de entrega)' }], { msg: `Saldo atual: ${num(s.saldo)} L${minimoDe(s) != null ? ` · mínimo: ${num(minimoDe(s))} L` : ''}.`, ok: 'Registrar pedido' })
    if (!r) return; if (!(Number(r.litros) > 0)) return avisar('Informe os litros.', 'erro')
    tentar(() => q(sb.from('diesel_pedidos').insert({ obra_id: obra.id, deposito_id: s.deposito_id, litros: Number(r.litros), data: r.data, obs: r.obs || null })), () => setN((x) => x + 1), 'Pedido de carga registrado.') }
  const minimoDe = (s) => { const d = dados.deps.find((x) => x.id === s.deposito_id); return d && d.insumo_id === s.insumo_id && d.minimo != null ? Number(d.minimo) : null }
  const ins = (id) => dados.ins.find((i) => i.id === id) || {}
  const un = (i) => ins(i).unidade_consumo || ins(i).unidade || ''
  const saldos = dados.saldos
    .sort((a, b) => (ins(a.insumo_id).descricao || '').localeCompare(ins(b.insumo_id).descricao || '') || dep(a.deposito_id).localeCompare(dep(b.deposito_id)))
  const optDep = dados.deps.filter((d) => d.ativo).map((d) => ({ v: d.id, l: d.nome })); const optIns = dados.ins.map((i) => ({ v: i.id, l: `${i.codigo} · ${i.descricao} (${i.unidade_consumo || i.unidade})` }))
  const mov = async (tipo, s) => {
    const campos = [{ k: 'dep', label: tipo === 'transferencia' ? 'Depósito de origem' : 'Depósito', req: true, options: optDep, def: s?.deposito_id || '' }, { k: 'ins', label: 'Material', req: true, options: optIns, def: s?.insumo_id || '' },
      ...(tipo === 'transferencia' ? [{ k: 'destino', label: 'Depósito de destino', req: true, options: optDep }] : []),
      { k: 'qtd', label: tipo === 'inventario' ? 'Quantidade contada' : 'Quantidade', type: 'number', req: true }, { k: 'data', label: 'Data', type: 'date', req: true, def: hojeISO() },
      { k: 'obs', label: tipo === 'inventario' ? 'Justificativa da diferença' : tipo === 'requisicao' ? 'Para que é' : 'Observação', type: 'textarea', req: tipo !== 'transferencia' }]
    const r = await perguntar({ requisicao: 'Requisição avulsa (saída)', transferencia: 'Transferência entre depósitos', inventario: 'Inventário físico' }[tipo], campos,
      { msg: tipo === 'inventario' ? `O sistema grava a diferença entre a contagem e o saldo na data informada${s ? ' (hoje o saldo é ' + num(s.saldo, 4) + ')' : ''}. O custo não muda: o material já virou custo na compra.` : 'Movimento só de quantidade; não altera o custo da obra.', ok: 'Gravar' })
    r && tentar(async () => { const d = await q(sb.rpc('est_movimentar', { p_tipo: tipo, p_dep: r.dep, p_ins: r.ins, p_qtd: Number(r.qtd), p_obs: r.obs || null, p_dep_destino: r.destino || null, p_data: r.data }))
      if (tipo === 'inventario' && Number(d) === 0) throw new Error('A contagem é igual ao saldo do sistema: nada a ajustar.') }, recarregar, 'Movimento gravado.') }
  // comprado × aplicado no mês (base da justificativa do fechamento)
  const ini = mes + '-01', fim = fimDoMes(ini)
  const doMes = dados.movsMes
  const cxa = dados.ins.map((i) => { const ms = doMes.filter((m) => m.insumo_id === i.id); const comp = soma(ms.filter((m) => ['compra', 'ticket'].includes(m.origem)), (m) => m.quantidade), apl = -soma(ms.filter((m) => m.origem === 'producao'), (m) => m.quantidade), out = soma(ms.filter((m) => !['compra', 'ticket', 'producao', 'transferencia'].includes(m.origem)), (m) => m.quantidade)
    return { i, comp, apl, out, saldo: soma(dados.saldosMes.filter((m) => m.insumo_id === i.id), (m) => m.saldo) } }).filter((x) => x.comp || x.apl || x.out || x.saldo)

  const justDe = (id) => dados.just.find((j) => j.insumo_id === id && j.competencia === ini)
  const justificar = async (x) => { const j = justDe(x.i.id); const r = await perguntar(`Justificar ${x.i.descricao} em ${mes.split('-').reverse().join('/')}`, [{ k: 't', label: 'Por que o comprado e o aplicado diferem neste mês', type: 'textarea', req: true, def: j?.texto || '' }],
    { msg: `Comprado ${num(x.comp, 4)} · aplicado ${num(x.apl, 4)} · diferença ${num(x.comp - x.apl, 4)} ${x.i.unidade_consumo || x.i.unidade}`, ok: 'Registrar' }); if (!r) return
    tentar(() => q(sb.from('est_justificativas').upsert({ obra_id: obra.id, competencia: ini, insumo_id: x.i.id, texto: r.t })), recarregar, 'Justificativa registrada.') }

  return (
    <>
      <div className="abas">{[['saldo', 'Saldo por depósito'], ['ent', 'Entradas por ticket'], ['mov', 'Movimentos'], ['cxa', 'Comprado × aplicado'], ['dep', 'Depósitos']].map(([id, l]) => <button key={id} className={aba === id ? 'ativo' : ''} onClick={() => setAba(id)}>{l}</button>)}</div>
      <p className="nota">O material vira custo na compra; este controle é só de quantidades. A entrada vem da compra (item com depósito de destino) ou do ticket, quando a nota só chega no fechamento, e a saída do material aplicado na produção. Aqui se lançam requisições avulsas, transferências e inventário.</p>
      {(aba === 'saldo' || aba === 'mov') && pode && <div className="linha"><button data-grava onClick={() => mov('requisicao')}>Requisição avulsa</button><button data-grava className="sec" onClick={() => mov('transferencia')}>Transferência</button><button data-grava className="sec" onClick={() => mov('inventario')}>Inventário físico</button></div>}
      {!dados.deps.length && <p className="aviso">Cadastre ao menos um depósito (usina, pátio, jazida) na aba “Depósitos” e marque os insumos como “controla estoque físico” em Cadastros → Insumos.</p>}

      {aba === 'saldo' && <PedidosCarga obra={obra} n={n} deps={dados.deps} pode={eh('diretor', 'engenheiro', 'adm', 'adm_equip')} />}
      {aba === 'saldo' && <section className="bloco"><div className="bloco-topo"><h3>Saldo físico de {obra.codigo}{ate ? ' em ' + dataBR(ate) : ''}</h3><label className="linha">Saldo em <input type="date" value={ate} onChange={(e) => setAte(e.target.value)} aria-label="Data do saldo" /></label>{ate && <button className="link" onClick={() => setAte('')}>ver o saldo de hoje</button>}<button className="sec" onClick={() => baixarExcel(`estoque-${obra.codigo}`, ['Material', 'Depósito', 'Saldo', 'Unidade', 'Último movimento'], saldos.map((s) => [ins(s.insumo_id).descricao, dep(s.deposito_id), s.saldo, un(s.insumo_id), dataBR(s.ultimo)]))}>Exportar Excel</button></div>
        <div className="rolagem"><table><thead><tr><th>Material</th><th>Depósito</th><th className="dir">Saldo</th><th>Un</th><th>Último movimento</th><th /></tr></thead><tbody>
          {saldos.map((s) => <tr key={s.deposito_id + s.insumo_id}><td>{ins(s.insumo_id).codigo} · {ins(s.insumo_id).descricao}</td><td>{dep(s.deposito_id)}</td><td className={'dir ' + (s.saldo < 0 ? 'neg' : '')}><b>{num(s.saldo, 4)}</b>{s.saldo < 0 && <> <Selo tom="ruim">negativo</Selo></>}{minimoDe(s) != null && s.saldo >= 0 && s.saldo < minimoDe(s) && <> <Selo tom="alerta">abaixo do mínimo de {num(minimoDe(s))}: pedir carga</Selo></>}{minimoDe(s) != null && eh('diretor', 'engenheiro', 'adm', 'adm_equip') && <> <button data-grava className="link" onClick={() => pedirCarga(s)}>Registrar pedido de carga</button></>}</td><td>{un(s.insumo_id)}</td><td>{dataBR(s.ultimo)}</td>
            <td className="acoes">{pode && <><button data-grava className="link" onClick={() => mov('inventario', s)}>Inventário</button><button data-grava className="link" onClick={() => mov('requisicao', s)}>Requisição</button></>}</td></tr>)}
          {!saldos.length && <tr><td colSpan="6" className="vazio">Nenhum material em estoque.</td></tr>}</tbody></table></div>
        <p className="nota">Saldo negativo indica material aplicado sem a entrada correspondente (compra sem depósito de destino) ou contagem pendente.</p></section>}

      {aba === 'mov' && <section className="bloco"><div className="bloco-topo"><h3>Movimentos</h3></div>
        <div className="rolagem"><table><thead><tr><th>Data</th><th>Material</th><th>Depósito</th><th>Origem</th><th className="dir">Quantidade</th><th>Documento / observação</th><th>Por</th></tr></thead><tbody>
          {dados.movs.slice(0, 600).map((m, i) => <tr key={i}><td>{dataBR(m.data)}</td><td>{ins(m.insumo_id).descricao || '—'}</td><td>{dep(m.deposito_id)}</td><td>{ORIG[m.origem]}</td>
            <td className={'dir ' + (m.quantidade < 0 ? 'neg' : 'pos')}>{m.quantidade > 0 ? '+' : ''}{num(m.quantidade, 4)} {un(m.insumo_id)}</td><td style={{ maxWidth: 360 }}>{m.documento || '—'}</td><td>{m.por || '—'}</td></tr>)}
          {!dados.movs.length && <tr><td colSpan="7" className="vazio">Nenhum movimento.</td></tr>}</tbody></table></div></section>}

      {aba === 'cxa' && <section className="bloco"><div className="bloco-topo"><h3>Comprado × aplicado</h3><input type="month" value={mes} onChange={(e) => e.target.value && setMes(e.target.value)} aria-label="Mês" /></div>
        <p className="nota">A diferença entre o que comprou e o que aplicou no mês é justificada aqui, material por material (por exemplo, estoque de segurança de brita). A justificativa fica com quem escreveu; depois do mês fechado, só o diretor altera.</p>
        <table><thead><tr><th>Material</th><th>Un</th><th className="dir">Entrou no mês (notas e tickets)</th><th className="dir">Aplicado no mês</th><th className="dir">Diferença</th><th className="dir">Requisições e ajustes</th><th className="dir">Saldo no fim do mês</th><th>Justificativa</th></tr></thead><tbody>
          {cxa.map((x) => <tr key={x.i.id}><td>{x.i.descricao}</td><td>{x.i.unidade_consumo || x.i.unidade}</td><td className="dir">{num(x.comp, 4)}</td><td className="dir">{num(x.apl, 4)}</td><td className={'dir ' + (x.comp - x.apl < 0 ? 'neg' : '')}><b>{num(x.comp - x.apl, 4)}</b></td><td className="dir">{num(x.out, 4)}</td><td className="dir">{num(x.saldo, 4)}</td>
            <td style={{ maxWidth: 320 }}>{justDe(x.i.id) ? <>{justDe(x.i.id).texto}<br /><small className="nota">{justDe(x.i.id).por}</small> </> : Math.abs(x.comp - x.apl) > 0.00005 ? <Selo tom="alerta">sem justificativa</Selo> : ''}
              {eh('diretor', 'engenheiro', 'controller') && Math.abs(x.comp - x.apl) > 0.00005 && <> <button data-grava className="link" onClick={() => justificar(x)}>{justDe(x.i.id) ? 'Alterar' : 'Justificar'}</button></>}</td></tr>)}
          {!cxa.length && <tr><td colSpan="8" className="vazio">Sem movimento de material até este mês.</td></tr>}</tbody></table></section>}
      {aba === 'ent' && <EntradasTicket obra={obra} deps={dados.deps} ins={dados.ins} aoMudar={() => setN((x) => x + 1)} />}
      {aba === 'cxa' && <SemBaixa obra={obra} ini={ini} fim={fim} />}
      {aba === 'cxa' && eh('diretor', 'engenheiro', 'controller') && <PrevistoComprado obra={obra} ate={fim} />}
      {aba === 'cxa' && eh('diretor', 'engenheiro', 'controller') && <CustoPosto obra={obra} ini={ini} fim={fim} />}

      {aba === 'dep' && <Crud table="depositos" titulo={'Depósitos de ' + obra.codigo} filter={{ obra_id: obra.id }} order="nome" podeEditar={pode} podeExcluir={false} aoMudar={() => setN(n + 1)} cols={[
        { k: 'nome', label: 'Depósito', req: true }, { k: 'tipo', label: 'Tipo', type: 'select', options: ['Usina', 'Pátio', 'Jazida', 'Caixa de empréstimo', 'Areal', 'Almoxarifado', 'Tanque'].map((v) => ({ v, l: v })) },
        { k: 'estaca', label: 'Estaca', type: 'number', dica: 'Estaca da rodovia em que fica o acesso ao depósito.' }, { k: 'afastamento_m', label: 'Afastamento da rodovia (m)', type: 'number', def: 0, req: true, dica: 'Distância do eixo da rodovia até o depósito. Entra na distância de cada viagem.' },
        { k: 'lado', label: 'Lado', type: 'select', hide: true, options: ['LD', 'LE'].map((v) => ({ v, l: v })) },
        { k: 'km', label: 'Km de localização', type: 'number', hide: true }, { k: 'responsavel', label: 'Responsável' },
        { k: 'traco', label: 'Usina: traço da massa', type: 'textarea', hide: true, dica: 'Ex.: faixa C · brita 1 25% · brita 0 30% · pó 40% · CAP 5,0%.' }, { k: 'densidade', label: 'Usina: densidade da massa (t/m³)', type: 'number', hide: true, dica: 'Usada na espessura e nas toneladas previstas da aplicação. Em branco, vale o parâmetro da obra.' },
        { k: 'movel', label: 'Usina móvel (muda de local)', type: 'bool', hide: true }, { k: 'posicao_desde', label: 'Neste local desde', type: 'date', hide: true, dica: 'Ao mudar a estaca ou o afastamento, informe a data da mudança: as viagens anteriores continuam medidas do local antigo. Em branco = hoje.' },
        { k: 'insumo_id', label: 'Combustível guardado (tanque ou comboio)', type: 'select', hide: true, options: dados.ins.filter((i) => i.combustivel).map((i) => ({ v: i.id, l: `${i.codigo} · ${i.descricao}` })), dica: 'Com o combustível definido, o diesel apontado nos equipamentos com este tanque baixa o saldo. Marque o insumo como combustível em Cadastros.' },
        { k: 'minimo', label: 'Saldo mínimo (aviso de pedido de carga)', type: 'number', hide: true }, { k: 'ativo', label: 'Ativo', type: 'bool', def: true }]} />}
    </>
  )
}

// custo do material posto na obra no mês: preço de compra mais o frete lançado como item “frete de” do material
function CustoPosto({ obra, ini, fim }) {
  const { eh } = useApp(); const [v, setV] = useState(0)
  const { dados, erro } = useDados(() => q(sb.rpc('insumo_custo_posto', { p_obra: obra.id, p_ini: ini, p_fim: fim })), [obra.id, ini])
  const { dados: esp } = useDados(async () => { const [e, forn, deps] = await Promise.all([sb.rpc('frete_esperado', { p_obra: obra.id, p_ini: ini, p_fim: fim }).then((r) => r.data || []), sb.from('fornecedores').select('id, razao').order('razao').then((r) => r.data || []), sb.from('depositos').select('id, nome').eq('obra_id', obra.id).order('nome').then((r) => r.data || [])]); return { e, forn, deps } }, [obra.id, ini, v])
  return (<section className="bloco"><div className="bloco-topo"><h3>Custo do material posto na obra</h3></div>
    <p className="nota">Compras do mês pela data do documento. O frete entra quando o item da compra (da mesma nota ou do conhecimento de transporte) é marcado como “Frete de” um material em “Compras e NF”.</p>
    <Erro msg={erro} />{!dados && !erro && <Carregando />}
    {dados && <table><thead><tr><th>Material</th><th>Un</th><th className="dir">Quantidade comprada</th><th className="dir">Material</th><th className="dir">Frete</th><th className="dir">Frete esperado pela distância</th><th className="dir">Preço por unidade</th><th className="dir">Frete por unidade</th><th className="dir">Custo posto na obra</th><th className="dir">Frete sobre o material</th></tr></thead>
      <tbody>{dados.map((x) => <tr key={x.insumo_id}><td>{x.insumo}</td><td>{x.unidade}</td><td className="dir">{num(x.quantidade, 4)}</td><td className="dir">{brl(x.valor_material)}</td><td className="dir">{Number(x.valor_frete) ? brl(x.valor_frete) : '—'}</td><td className="dir">{(() => { const f = (esp?.e || []).find((y) => y.insumo_id === x.insumo_id); return f ? <span className={Number(x.valor_frete) > Number(f.frete) * 1.05 ? 'neg' : ''}>{brl(f.frete)}</span> : '—' })()}</td>
        <td className="dir">{x.preco_unit == null ? '—' : brl(x.preco_unit)}</td><td className="dir">{Number(x.frete_unit) ? brl(x.frete_unit) : '—'}</td><td className="dir"><b>{x.custo_posto == null ? '—' : brl(x.custo_posto)}</b></td><td className="dir">{x.frete_pct == null ? '—' : pct(x.frete_pct)}</td></tr>)}
        {!dados.length && <tr><td colSpan="10" className="vazio">Nenhuma compra de material neste mês.</td></tr>}</tbody></table>}
    {esp && <Crud key={v} table="frete_rotas" titulo="Rotas de frete: fornecedor → depósito" filter={{ obra_id: obra.id }} order="distancia_km" podeEditar={eh('diretor', 'engenheiro', 'controller')} aoMudar={() => setV((n) => n + 1)} cols={[
      { k: 'fornecedor_id', label: 'Fornecedor', type: 'select', req: true, options: esp.forn.map((f) => ({ v: f.id, l: f.razao })), fmt: (x) => esp.forn.find((f) => f.id === x)?.razao || '—' },
      { k: 'deposito_id', label: 'Depósito', type: 'select', req: true, options: esp.deps.map((d) => ({ v: d.id, l: d.nome })), fmt: (x) => esp.deps.find((d) => d.id === x)?.nome || '—' },
      { k: 'distancia_km', label: 'Distância (km)', type: 'number', req: true }, { k: 'dt_fixa_km', label: 'DT fixa mínima (km)', type: 'number', def: 0 },
      { k: 'preco_km', label: 'Preço do frete (R$ por unidade × km)', type: 'number', req: true, dica: 'Preço negociado com o transportador, por unidade de consumo do material e por km.' }]} />}
    <p className="nota">Frete esperado = quantidade comprada × a maior entre a distância e a DT fixa × o preço do frete da rota. Nota marcada com transporte por conta do fornecedor não entra no frete esperado. Fica em vermelho quando o frete lançado passa do esperado em mais de 5%.</p>
  </section>)
}
