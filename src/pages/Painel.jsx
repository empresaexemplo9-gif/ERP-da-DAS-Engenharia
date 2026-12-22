import { sb, q, todos } from '../lib/sb'
import { useDados, Erro, brl, num, mesBR, Selo, STATUS_COMPRA, Carregando } from '../lib/util'
import { useApp } from '../App'
import ResultadoObra from './ResultadoObra'
import { FolgaAviso } from '../lib/FolgaAviso'

export default function Painel() {
  const { obra, eh } = useApp()
  const veContrato = eh('diretor', 'engenheiro', 'controller', 'financeiro')
  const veCompras = eh('diretor', 'engenheiro', 'controller', 'adm', 'financeiro')
  const { dados, erro } = useDados(async () => {
    const [nm, saldos, fech, compras] = await Promise.all([todos(() => sb.rpc('exec_nao_medido', { p_obra: obra.id }).order('codigo').order('item_id')).catch(() => []),
      veContrato ? todos(() => sb.from('v_saldo_itens').select('*').eq('obra_id', obra.id).order('codigo').order('item_id')) : [],
      q(sb.rpc('fechamentos_lista', { p_obra: obra.id }).limit(6)),
      veCompras ? todos(() => sb.from('compras').select('status').eq('obra_id', obra.id).order('id')) : [],
    ])
    return { saldos, fech, compras, nm }
  }, [obra.id])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const cont = (s) => dados.compras.filter((c) => c.status === s).length

  return (
    <>
      {obra && eh('diretor', 'engenheiro', 'controller', 'adm_equip') && <FolgaAviso obra={obra} />}
      <div className="cartoes">
        <div className="kpi"><span>Obra</span><b>{obra.codigo}</b><small>{obra.cliente || '—'} · {obra.situacao}</small></div>
        {veCompras && <>
          <div className={'kpi' + (cont('aguardando_engenheiro') ? ' destaque' : '')}><span>{STATUS_COMPRA.aguardando_engenheiro}</span><b>{cont('aguardando_engenheiro')}</b><small>compras</small></div>
          <div className={'kpi' + (cont('aguardando_diretor') ? ' destaque' : '')}><span>{STATUS_COMPRA.aguardando_diretor}</span><b>{cont('aguardando_diretor')}</b><small>compras</small></div>
          <div className="kpi"><span>Aprovadas a programar</span><b>{cont('aprovada')}</b><small>compras</small></div>
        </>}
        <div className="kpi"><span>Último mês fechado</span><b>{mesBR(dados.fech.find((f) => f.status === 'fechado')?.competencia)}</b></div>
      </div>

      {veContrato && <ResultadoObra />}

      {veContrato && (
        <section className="bloco">
          <div className="bloco-topo"><h3>Saldos do contrato: executado × medido</h3></div>
          <p className="nota">“Aguardando medição” é o que já foi executado e o cliente ainda não mediu. “A executar” é o que falta produzir. Os dois saldos nunca se misturam. O valor aguardando medição entra no fluxo de caixa como recebimento previsto no mês de medição informado na produção.</p>
          <div className="rolagem"><table>
            <thead><tr><th>Item</th><th>Descrição</th><th>Un</th><th className="dir">Contrato (RPFO vigente)</th><th className="dir">Executado</th><th className="dir">Medido</th>
              <th className="dir">Aguardando medição</th><th className="dir">A executar</th><th className="dir">Valor aguardando medição</th><th>Medição prevista</th></tr></thead>
            <tbody>
              {dados.saldos.map((s) => (
                <tr key={s.item_id}>
                  <td>{s.codigo}</td><td>{s.descricao}<br /><small className="nota">{s.revisao || 'sem revisão aprovada'}</small></td><td>{s.unidade}</td>
                  <td className="dir">{num(s.qtd_contrato)}</td><td className="dir">{num(s.executado)}</td><td className="dir">{num(s.medido)}</td>
                  <td className="dir">{s.aguardando_medicao > 0 ? <Selo tom="alerta">{num(s.aguardando_medicao)}</Selo> : num(s.aguardando_medicao)}</td>
                  <td className="dir">{num(s.a_executar)}</td>
                  <td className="dir">{brl(Math.max(0, s.aguardando_medicao) * s.preco_unit * (1 - obra.desagio_pct / 100))}</td>
                  <td>{s.aguardando_medicao > 0 ? (dados.nm.find((x) => x.item_id === s.item_id)?.mes_previsto ? mesBR(dados.nm.find((x) => x.item_id === s.item_id).mes_previsto) : <Selo tom="alerta">mês não informado</Selo>) : ''}</td>
                </tr>
              ))}
              {!dados.saldos.length && <tr><td colSpan="10" className="vazio">Nenhum item de contrato cadastrado.</td></tr>}
            </tbody>
          </table></div>
        </section>
      )}

      <section className="bloco">
        <div className="bloco-topo"><h3>Fechamentos recentes</h3></div>
        <table><thead><tr><th>Mês</th><th>Situação</th><th>Fechado por</th><th>Reabertura</th></tr></thead><tbody>
          {dados.fech.map((f) => <tr key={f.competencia}><td>{mesBR(f.competencia)}</td>
            <td><Selo tom={f.status === 'fechado' ? 'ok' : 'alerta'}>{f.status}</Selo></td><td>{f.fechado_por}</td>
            <td>{f.reaberto_por ? `${f.reaberto_por}: ${f.motivo_reabertura}` : '—'}</td></tr>)}
          {!dados.fech.length && <tr><td colSpan="4" className="vazio">Nenhum mês fechado ainda.</td></tr>}
        </tbody></table>
      </section>
    </>
  )
}
