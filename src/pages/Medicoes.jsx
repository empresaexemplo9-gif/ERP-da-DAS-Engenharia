import { useState } from 'react'
import { sb, q } from '../lib/sb'
import { useDados, Erro, brl, num, mesBR, dataBR, hojeISO, soma, Selo, tentar, Carregando, confirmar, perguntar } from '../lib/util'
import { useApp } from '../App'

export default function Medicoes() {
  const { obra, eh } = useApp()
  const edita = eh('diretor', 'engenheiro', 'controller'); const aprova = eh('diretor', 'engenheiro')
  const [sel, setSel] = useState(null); const [mes, setMes] = useState(hojeISO().slice(0, 7))
  const { dados, erro, recarregar } = useDados(async () => {
    const [meds, saldos, fat] = await Promise.all([
      q(sb.from('medicoes').select('*, medicao_itens(*)').eq('obra_id', obra.id).order('competencia', { ascending: false })),
      q(sb.from('v_saldo_itens').select('*').eq('obra_id', obra.id).order('codigo')),
      q(sb.from('v_faturamento').select('*').eq('obra_id', obra.id)),
    ])
    return { meds, saldos, fat }
  }, [obra.id])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const m = dados.meds.find((x) => x.id === sel) || dados.meds[0]
  const valor = (id) => dados.fat.find((f) => f.medicao_id === id)?.valor
  const qtd = (item) => m.medicao_itens.find((x) => x.item_id === item)?.quantidade ?? ''
  const criar = () => tentar(async () => { const r = await q(sb.from('medicoes').insert({ obra_id: obra.id, competencia: mes + '-01' }).select().single()); setSel(r.id) }, recarregar)
  const gravar = (item, v) => tentar(() => q(sb.from('medicao_itens').upsert({ medicao_id: m.id, item_id: item, quantidade: Number(v) || 0 })), recarregar)
  const sugerir = () => tentar(async () => {
    for (const s of dados.saldos) { const jaNesta = Number(qtd(s.item_id)) || 0; const v = Math.max(0, Number(s.aguardando_medicao) - Number(s.em_previa) + jaNesta)
      await q(sb.from('medicao_itens').upsert({ medicao_id: m.id, item_id: s.item_id, quantidade: v })) }
  }, recarregar)
  const aprovar = async () => { const r = await perguntar('Aprovar medição de ' + mesBR(m.competencia), [{ k: 'nf', label: 'Número da NF de serviço emitida', req: true }, { k: 'data', label: 'Data da NF', type: 'date', req: true, def: hojeISO() }],
      { msg: 'A medição aprovada substitui a prévia, passa a contar como “medido” e não pode mais ser alterada.', ok: 'Aprovar medição' })
    r && tentar(() => q(sb.rpc('medicao_aprovar', { p_id: m.id, p_nf: r.nf, p_nf_data: r.data })), recarregar) }
  const excluir = async () => (await confirmar('Esta prévia de medição será excluída.', { titulo: 'Excluir prévia', ok: 'Excluir', perigo: true })) && tentar(() => q(sb.from('medicoes').delete().eq('id', m.id)), () => { setSel(null); recarregar() })

  return (
    <>
      <section className="bloco">
        <div className="bloco-topo"><h3>Medições do cliente</h3>
          {edita && <><input type="month" value={mes} onChange={(e) => e.target.value && setMes(e.target.value)} aria-label="Mês da medição" /><button onClick={criar}>+ Prévia do mês</button></>}</div>
        <p className="nota">Dia 1º: prévia fechada com o fiscal (receita prevista do mês anterior). Até o dia 15: medição aprovada com a NF, que substitui a prévia e passa a contar como “medido”.</p>
        <table><thead><tr><th>Competência</th><th>Situação</th><th>NF</th><th className="dir">Valor (PI, com deságio)</th><th>Aprovação</th></tr></thead><tbody>
          {dados.meds.map((x) => <tr key={x.id} className="clicavel" onClick={() => setSel(x.id)}><td>{x.id === m?.id ? '▸ ' : ''}{mesBR(x.competencia)}</td>
            <td><Selo tom={x.status === 'aprovada' ? 'ok' : 'alerta'}>{x.status === 'aprovada' ? 'Aprovada' : 'Prévia'}</Selo></td>
            <td>{x.nf_numero ? `${x.nf_numero} · ${dataBR(x.nf_data)}` : '—'}</td><td className="dir">{brl(valor(x.id))}</td><td>{x.aprovado_por || '—'}</td></tr>)}
          {!dados.meds.length && <tr><td colSpan="5" className="vazio">Nenhuma medição.</td></tr>}
        </tbody></table>
      </section>
      {m && <section className="bloco">
        <div className="bloco-topo"><h3>Medição de {mesBR(m.competencia)}</h3>
          {m.status === 'previa' && edita && <button className="sec" onClick={sugerir}>Sugerir pelo executado e não medido</button>}
          {m.status === 'previa' && aprova && <button onClick={aprovar}>Aprovar com a NF</button>}
          {m.status === 'previa' && edita && <button className="link perigo" onClick={excluir}>Excluir prévia</button>}</div>
        <div className="rolagem"><table>
          <thead><tr><th>Item</th><th>Un</th><th className="dir">Contrato</th><th className="dir">Executado</th><th className="dir">Medido (aprovado)</th><th className="dir">Aguardando medição</th><th className="dir">Quantidade desta medição</th><th className="dir">Valor</th></tr></thead>
          <tbody>
            {dados.saldos.map((s) => <tr key={s.item_id}><td>{s.codigo} · {s.descricao}</td><td>{s.unidade}</td><td className="dir">{num(s.qtd_contrato)}</td><td className="dir">{num(s.executado)}</td>
              <td className="dir">{num(s.medido)}</td><td className="dir">{num(s.aguardando_medicao)}</td>
              <td className="dir">{m.status === 'previa' && edita
                ? <input type="number" step="any" defaultValue={qtd(s.item_id)} key={m.id + s.item_id + qtd(s.item_id)} aria-label={'Quantidade ' + s.codigo} onBlur={(e) => String(e.target.value) !== String(qtd(s.item_id)) && gravar(s.item_id, e.target.value)} />
                : num(qtd(s.item_id), 4)}</td>
              <td className="dir">{brl((Number(qtd(s.item_id)) || 0) * s.preco_unit * (1 - obra.desagio_pct / 100))}</td></tr>)}
            <tr className="total"><td colSpan="7">Total da medição</td><td className="dir">{brl(valor(m.id))}</td></tr>
          </tbody>
        </table></div>
        <p className="nota">Reajustamento por índice ainda não é calculado nesta versão: os valores estão a preço inicial (PI).</p>
      </section>}
    </>
  )
}
