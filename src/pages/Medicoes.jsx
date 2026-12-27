import { useEffect, useState } from 'react'
import { sb, q, todos } from '../lib/sb'
import { useDados, Erro, brl, num, mesBR, dataBR, hojeISO, soma, Selo, tentar, Carregando, confirmar, perguntar } from '../lib/util'
import { useApp } from '../App'
import { Anexos } from '../lib/Anexos'
import { pedirMotivo, excluirMotivo } from '../lib/Crud'

export default function Medicoes() {
  const { obra, eh, regra } = useApp()
  const edita = eh('diretor', 'engenheiro', 'controller'); const aprova = eh('diretor', 'engenheiro')
  const [sel, setSel] = useState(null); const [mes, setMes] = useState(hojeISO().slice(0, 7))
  const [rj, setRj] = useState(null)
  const { dados, erro, recarregar } = useDados(async () => {
    const [meds, saldos, fat, itens] = await Promise.all([
      q(sb.from('medicoes').select('*, medicao_itens(*)').eq('obra_id', obra.id).order('competencia', { ascending: false })),
      todos(() => sb.from('v_saldo_itens').select('*').eq('obra_id', obra.id).order('codigo').order('item_id')),
      q(sb.from('v_faturamento').select('*').eq('obra_id', obra.id)),
      todos(() => sb.from('contrato_itens').select('id, grupo_reajuste').eq('obra_id', obra.id).order('id')),
    ])
    return { meds, saldos, fat, grupos: Object.fromEntries(itens.map((i) => [i.id, i.grupo_reajuste])) }
  }, [obra.id])
  const mAtual = dados ? dados.meds.find((x) => x.id === sel) || dados.meds[0] : null
  // fatores de reajuste do mês da medição selecionada
  useEffect(() => { setRj(null); if (mAtual) q(sb.rpc('reajuste_info', { p_obra: obra.id, p_comp: mAtual.competencia })).then(setRj).catch(() => setRj(null)) /* eslint-disable-next-line */ }, [mAtual?.id, mAtual?.competencia, dados])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const m = mAtual
  const fator = (s) => Number(rj?.fatores?.[dados.grupos[s.item_id]] ?? 1)
  // mesma regra do banco: preço com 2 casas, total do item truncado a 2 casas, depois o deságio
  const r2 = (x) => Math.round(x * 100 + 1e-9) / 100, tr2 = (x) => Math.trunc(x * 100 + 1e-6) / 100
  const vPI = (s) => tr2((Number(qtd(s.item_id)) || 0) * r2(Number(s.preco_unit))) * (1 - obra.desagio_pct / 100)
  const vRJ = (s) => tr2((Number(qtd(s.item_id)) || 0) * r2(Number(s.preco_unit) * fator(s))) * (1 - obra.desagio_pct / 100)
  const fatM = m ? dados.fat.find((f) => f.medicao_id === m.id) : null
  const valor = (id) => dados.fat.find((f) => f.medicao_id === id)?.valor
  const qtd = (item) => m.medicao_itens.find((x) => x.item_id === item)?.quantidade ?? ''
  const criar = () => tentar(async () => { const r = await q(sb.from('medicoes').insert({ obra_id: obra.id, competencia: mes + '-01' }).select().single()); setSel(r.id) }, recarregar)
  const gravar = (item, v) => tentar(() => q(sb.from('medicao_itens').upsert({ medicao_id: m.id, item_id: item, quantidade: Number(v) || 0 })), recarregar)
  // produção até o fim do mês da medição, sem o executado e não medido com mês previsto posterior (calculado no banco)
  const sugerir = () => tentar(() => q(sb.rpc('medicao_sugerir', { p_id: m.id })), recarregar)
  // quantidade desta medição que passa do saldo da revisão vigente (RPFO − já medido)
  const acima = (s) => (Number(qtd(s.item_id)) || 0) > 0 && Number(s.medido) + (m.status === 'aprovada' ? 0 : Number(qtd(s.item_id)) || 0) > Number(s.qtd_contrato) + 1e-9
  const aprovar = async () => { const ac = dados.saldos.filter(acima)
    if (ac.length && (regra ? regra('medicao_acima_saldo', 'avisa') : 'avisa') !== 'bloqueia' && !(await confirmar(`Esta medição passa do saldo da revisão vigente do contrato em ${ac.length} item(ns): ${ac.map((s) => s.codigo).join(', ')}. O saldo a medir ficará negativo. Aprovar mesmo assim?`, { titulo: 'Medição acima do saldo', ok: 'Continuar', perigo: true }))) return
    const r = await perguntar('Aprovar medição de ' + mesBR(m.competencia), [{ k: 'nf', label: 'Número da NF de serviço emitida', req: true }, { k: 'data', label: 'Data da NF', type: 'date', req: true, def: hojeISO() }, { k: 'valor', label: 'Valor da NF (em branco = valor calculado da medição)', type: 'number' }],
      { msg: 'A medição aprovada substitui a prévia, passa a contar como “medido” e não pode mais ser alterada.', ok: 'Aprovar medição' })
    r && tentar(async () => { await q(sb.rpc('medicao_aprovar', { p_id: m.id, p_nf: r.nf, p_nf_data: r.data })); if (Number(r.valor) > 0) await q(sb.rpc('medicao_nf_valor', { p_id: m.id, p_valor: Number(r.valor) })) }, recarregar) }
  // depois da emissão, faturamento, impostos e contas a receber seguem o valor da nota
  const valorNF = async (x) => { const r = await perguntar('Valor da NF ' + (x.nf_numero || ''), [{ k: 'valor', label: 'Valor da NF emitida (em branco = valor calculado)', type: 'number', def: x.nf_valor ?? '' }], { msg: 'Use quando a nota saiu com valor diferente do calculado pela medição. O RD, os impostos e o contas a receber passam a usar este valor.', ok: 'Gravar' })
    r && tentar(() => q(sb.rpc('medicao_nf_valor', { p_id: x.id, p_valor: Number(r.valor) > 0 ? Number(r.valor) : null })), recarregar) }
  const excluir = async () => { const mo = await pedirMotivo('Esta prévia de medição será excluída.', 'Excluir prévia'); mo && tentar(() => excluirMotivo('medicoes', m.id, mo), () => { setSel(null); recarregar() }) }

  // a medição aprovada com a NF deve sair até o dia 15 do mês seguinte ao da competência
  const atrasada = (x) => { const d = new Date(x.competencia + 'T12:00'); d.setMonth(d.getMonth() + 1); d.setDate(15); return new Date() > d }

  return (
    <>
      <section className="bloco">
        <div className="bloco-topo"><h3>Medições do cliente</h3>
          {edita && <><input type="month" value={mes} onChange={(e) => e.target.value && setMes(e.target.value)} aria-label="Mês da medição" /><button data-grava onClick={criar}>+ Prévia do mês</button></>}</div>
        <p className="nota">Dia 1º: prévia fechada com o fiscal (receita prevista do mês anterior). Até o dia 15: medição aprovada com a NF, que substitui a prévia e passa a contar como “medido”.</p>
        <table><thead><tr><th>Competência</th><th>Situação</th><th>NF</th><th className="dir">Valor (com reajuste e deságio)</th><th>Aprovação</th></tr></thead><tbody>
          {dados.meds.map((x) => <tr key={x.id} className="clicavel" onClick={() => setSel(x.id)}><td>{x.id === m?.id ? '▸ ' : ''}{mesBR(x.competencia)}</td>
            <td><Selo tom={x.status === 'aprovada' ? 'ok' : 'alerta'}>{x.status === 'aprovada' ? 'Aprovada' : 'Prévia'}</Selo>{x.status !== 'aprovada' && atrasada(x) && <> <Selo tom="ruim">NF em atraso (passou do dia 15)</Selo></>}</td>
            <td>{x.nf_numero ? `${x.nf_numero} · ${dataBR(x.nf_data)}` : '—'}{x.status === 'aprovada' && eh('engenheiro', 'diretor') && <> <button data-grava className="link" onClick={(e) => { e.stopPropagation(); valorNF(x) }}>{x.nf_valor ? 'valor da NF informado' : 'informar valor da NF'}</button></>}</td><td className="dir">{brl(valor(x.id))}</td><td>{x.aprovado_por || '—'}</td></tr>)}
          {!dados.meds.length && <tr><td colSpan="5" className="vazio">Nenhuma medição.</td></tr>}
        </tbody></table>
      </section>
      {m && <Anexos key={m.id} tipo="medicao" refId={m.id} obraId={obra.id} titulo={'Anexos da medição de ' + mesBR(m.competencia) + ' (NF, boletim, protocolo)'} podeAnexar={eh('diretor', 'engenheiro', 'controller', 'financeiro')} podeRemover={eh('diretor')} sugestao="NF de serviço" />}
      {m && <section className="bloco">
        <div className="bloco-topo"><h3>Medição de {mesBR(m.competencia)}</h3>
          {m.status === 'previa' && edita && <button data-grava className="sec" onClick={sugerir}>Sugerir pela produção do mês</button>}
          {m.status === 'previa' && aprova && <button data-grava onClick={aprovar}>Aprovar com a NF</button>}
          {m.status === 'previa' && edita && <button data-grava className="link perigo" onClick={excluir}>Excluir prévia</button>}</div>
        <div className="rolagem"><table>
          <thead><tr><th>Item</th><th>Un</th><th className="dir">Executado</th><th className="dir">Já medido</th><th className="dir">Aguardando</th><th className="dir">Qtd desta medição</th><th className="dir">Valor a PI</th><th className="dir">Fator</th><th className="dir">Reajustamento</th><th className="dir">Total</th></tr></thead>
          <tbody>
            {dados.saldos.map((s) => <tr key={s.item_id}><td>{s.codigo} · {s.descricao}{acima(s) && <> <Selo tom="ruim">acima do saldo</Selo></>}</td><td>{s.unidade}</td><td className="dir">{num(s.executado)}</td>
              <td className="dir">{num(s.medido)}<br /><small className={acima(s) ? 'neg' : 'nota'}>RPFO {num(s.qtd_contrato)} · saldo {num(s.saldo_a_medir)}</small></td><td className="dir">{num(s.aguardando_medicao)}</td>
              <td className="dir">{m.status === 'previa' && edita
                ? <input data-edita type="number" step="any" defaultValue={qtd(s.item_id)} key={m.id + s.item_id + qtd(s.item_id)} aria-label={'Quantidade ' + s.codigo} onBlur={(e) => String(e.target.value) !== String(qtd(s.item_id)) && gravar(s.item_id, e.target.value)} />
                : num(qtd(s.item_id), 4)}</td>
              <td className="dir">{brl(vPI(s))}</td><td className="dir">{fator(s) !== 1 ? num(fator(s), 4) : '—'}<br /><small className="nota">{dados.grupos[s.item_id] || 'sem grupo'}</small></td><td className="dir">{brl(vRJ(s) - vPI(s))}</td><td className="dir"><b>{brl(vRJ(s))}</b></td></tr>)}
            <tr className="total"><td colSpan="6">Total da medição</td><td className="dir">{brl(fatM?.valor_pi)}</td><td /><td className="dir">{brl((fatM?.valor || 0) - (fatM?.valor_pi || 0))}</td><td className="dir">{brl(fatM?.valor)}</td></tr>
          </tbody>
        </table></div>
        {rj && !rj.data_base && <p className="nota">Esta obra não tem data-base do contrato cadastrada, então não há reajustamento: os valores estão a preço inicial (PI). Informe a data-base em Cadastros → Obras.</p>}
        {rj && rj.data_base && !rj.aplica && <p className="nota">O reajuste desta obra só vale para medições a partir de {dataBR(rj.reajuste_inicio)}; esta medição está a preço inicial.</p>}
        {rj && rj.aplica && rj.faltando.length > 0 && <p className="erro"><b>Faltam índices.</b> Sem o índice do mês da medição ou da data-base ({dataBR(rj.data_base)}), os grupos <b>{rj.faltando.join(', ')}</b> ficam com fator 1 (sem reajuste). Cadastre em Cadastros → Índices de reajuste antes de aprovar.</p>}
        {rj && rj.aplica && !rj.faltando.length && <p className="nota">Fator = índice de {mesBR(m.competencia)} ÷ índice da data-base ({dataBR(rj.data_base)}), com 4 casas; preço reajustado com 2 casas e total do item truncado.</p>}
      </section>}
    </>
  )
}
