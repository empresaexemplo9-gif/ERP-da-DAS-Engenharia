import { useState } from 'react'
import { sb, q } from '../lib/sb'
import { useDados, Erro, Modal, Carregando, Selo, brl, num, mesBR, dataBR, hojeISO, soma, tentar, avisar, confirmar, perguntar } from '../lib/util'
import { useApp } from '../App'
import { todos } from './Colaboradores'
import { abasDe, abaValida, ABAS as TODAS_ABAS } from '../lib/ferramentas'

const ST = { calculado: ['Calculado · aguardando aprovação', 'alerta'], aprovado: ['Aprovado · a pagar', 'azul'], pago: ['Pago', 'ok'], cancelado: ['Cancelado', 'ruim'] }
const TIPO = { ferias: 'Férias', decimo1: '13º · 1ª parcela', decimo2: '13º · 2ª parcela', rescisao: 'Rescisão' }
const RESC = { sem_justa_causa: 'Dispensa sem justa causa', pedido: 'Pedido de demissão', justa_causa: 'Dispensa por justa causa', acordo: 'Acordo entre as partes (art. 484-A)' }
const ABAS = TODAS_ABAS.eventos

export default function Eventos() {
  const { obra, eh } = useApp()
  const dp = eh('dp', 'diretor')
  const abas = abasDe('eventos'); const [abaEsc, setAba] = useState('ferias'); const aba = abaValida(abas, abaEsc); const [ver, setVer] = useState(null); const [form, setForm] = useState(null); const [err, setErr] = useState(null); const [ocupado, setOcupado] = useState(false)
  const { dados, erro, recarregar } = useDados(async () => {
    const [evs, cols, par] = await Promise.all([
      q(sb.from('folha_eventos').select('*, colaboradores(nome, chapa)').eq('obra_id', obra.id).order('criado_em', { ascending: false }).limit(1000)),
      dp ? todos(() => sb.from('colaboradores').select('id, nome, chapa, admissao, situacao').eq('obra_id', obra.id).in('situacao', ['ativo', 'desligado']).order('nome').order('id')) : [],
      dp ? q(sb.from('folha_parametros').select('ano, exemplo')) : [],
    ])
    return { evs, cols, par }
  }, [obra.id])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const lista = dados.evs.filter((e) => (aba === 'decimo' ? e.tipo.startsWith('decimo') : e.tipo === aba))
  const ativos = dados.cols.filter((c) => c.situacao === 'ativo')
  const exemplo = dados.par.some((p) => p.exemplo && p.ano === new Date().getFullYear())
  const abrirEvento = async (id) => { const e = await q(sb.from('folha_eventos').select('*, colaboradores(nome, chapa)').eq('id', id).single()); setVer(e) }
  const calcular = async (ev) => {
    ev.preventDefault(); if (ocupado) return
    setErr(null); setOcupado(true)
    try {
      const id = form.tipo === 'ferias'
        ? await q(sb.rpc('ferias_calcular', { p_colab: form.colab, p_inicio: form.data, p_dias: Number(form.dias), p_abono: Number(form.abono) || 0, p_media: Number(form.media) || 0 }))
        : await q(sb.rpc('rescisao_calcular', { p_colab: form.colab, p_data: form.data, p_tipo: form.motivo, p_aviso_trabalhado: !!form.avisoTrab, p_saldo_fgts: Number(form.fgts) || 0, p_media: Number(form.media) || 0 }))
      setForm(null); recarregar(); abrirEvento(id)
    } catch (x) { setErr(x.message) } finally { setOcupado(false) }
  }
  const gerar13 = async (parcela) => {
    const ano = new Date().getFullYear()
    const r = await perguntar(`Gerar a ${parcela}ª parcela do 13º de ${ano}`, [{ k: 'data', label: 'Data de pagamento', type: 'date', req: true, def: hojeISO() }],
      { msg: parcela === 1 ? 'Metade do 13º de cada colaborador ativo, proporcional aos meses do ano (mês com 15 dias ou mais conta), sem descontos. Prazo legal: até 30 de novembro.'
        : '13º cheio menos a 1ª parcela, o INSS e o IRRF (tributação exclusiva). Prazo legal: até 20 de dezembro.', ok: 'Gerar' })
    r && tentar(async () => { const n = await q(sb.rpc('decimo_gerar', { p_obra: obra.id, p_ano: Number(r.data.slice(0, 4)), p_parcela: parcela, p_data: r.data })); if (!n) throw new Error('Nenhum colaborador a gerar: a parcela já existe para todos os ativos.') }, recarregar, 'Parcela gerada. Confira e aprove cada recibo.')
  }
  const acao = async (e, a) => {
    let motivo = null
    if (a === 'cancelar') { const r = await perguntar('Cancelar cálculo', [{ k: 'motivo', label: 'Motivo', type: 'textarea', req: true }], { ok: 'Cancelar cálculo', cancelar: 'Voltar', perigo: true }); if (!r) return; motivo = r.motivo }
    else if (a === 'aprovar' && !(await confirmar(e.tipo === 'rescisao' ? `O colaborador será desligado em ${dataBR(e.data_ref)} e o custo da rescisão (${brl(e.custo)}) será lançado na obra. O registro no eSocial é feito fora do sistema.`
      : e.tipo === 'ferias' ? `Os dias de gozo serão marcados como férias no ponto e os encargos (${brl(e.custo)}) lançados na obra.` : `Os encargos (${brl(e.custo)}) serão lançados na obra e o recibo segue para pagamento.`,
      { titulo: 'Aprovar ' + TIPO[e.tipo].toLowerCase(), ok: 'Aprovar' }))) return
    tentar(() => q(sb.rpc('evento_transicao', { p_id: e.id, p_acao: a, p_motivo: motivo })), () => { setVer(null); recarregar() })
  }
  const aprovarTodos = async () => { const pend = lista.filter((e) => e.status === 'calculado')
    if (await confirmar(`${pend.length} recibo(s) de 13º serão aprovados e os encargos lançados na obra.`, { titulo: 'Aprovar todos', ok: 'Aprovar todos' }))
      tentar(async () => { for (const e of pend) await q(sb.rpc('evento_transicao', { p_id: e.id, p_acao: 'aprovar' })) }, recarregar, 'Recibos aprovados.') }
  const ajustar = async (e) => { const r = await perguntar('Ajuste manual', [{ k: 'valor', label: 'Valor (R$; negativo desconta)', type: 'number', req: true, def: String(e.ajuste || '') }, { k: 'motivo', label: 'Motivo', type: 'textarea', req: true, def: e.ajuste_motivo || '' }],
    { msg: 'O ajuste soma (ou desconta) do líquido e do custo, e fica registrado com o motivo.', ok: 'Aplicar ajuste' })
    r && tentar(() => q(sb.rpc('evento_ajustar', { p_id: e.id, p_valor: Number(r.valor), p_motivo: r.motivo })), () => { recarregar(); abrirEvento(e.id) }) }
  const P = ver?.parametros || {}

  return (
    <>
      <div className="abas">{abas.map(([id, l]) => <button key={id} className={aba === id ? 'ativo' : ''} onClick={() => setAba(id)}>{l}</button>)}</div>
      {exemplo && dp && <p className="erro"><b>Tabelas de exemplo.</b> INSS, IRRF e encargos deste ano ainda não foram conferidos pelo DP. Os cálculos servem para conferência, mas não podem ser aprovados. Ajuste em Folha de pagamento → Tabelas e encargos.</p>}
      <section className="bloco">
        <div className="bloco-topo"><h3>{ABAS.find((a) => a[0] === aba)[1]} de {obra.codigo}</h3>
          {dp && aba === 'ferias' && <button data-grava onClick={() => { setErr(null); setForm({ tipo: 'ferias', colab: '', data: '', dias: 30, abono: 0, media: '' }) }}>+ Calcular férias</button>}
          {dp && aba === 'decimo' && <><button data-grava onClick={() => gerar13(1)}>Gerar 1ª parcela</button><button data-grava onClick={() => gerar13(2)}>Gerar 2ª parcela</button>
            {lista.some((e) => e.status === 'calculado') && <button data-grava className="sec" onClick={aprovarTodos}>Aprovar todos os calculados</button>}</>}
          {dp && aba === 'rescisao' && <button data-grava onClick={() => { setErr(null); setForm({ tipo: 'rescisao', colab: '', data: hojeISO(), motivo: 'sem_justa_causa', avisoTrab: false, fgts: '', media: '' }) }}>+ Calcular rescisão</button>}</div>
        <p className="nota">{aba === 'ferias' ? 'Férias + 1/3 constitucional, com abono pecuniário opcional de até 10 dias. A folha mensal já provisiona as férias no custo da obra; no pagamento entram como custo só os encargos.'
          : aba === 'decimo' ? 'O 13º também já é provisionado mês a mês na folha; no pagamento entram como custo só os encargos. A 2ª parcela desconta a 1ª, o INSS e o IRRF.'
          : 'Verbas rescisórias: aviso prévio indenizado, 13º e férias proporcionais, férias vencidas e multa do FGTS. O saldo de salário e as horas do período saem pela folha mensal, proporcional até a data da demissão.'}</p>
        <div className="rolagem"><table>
          <thead><tr><th>Colaborador</th>{aba === 'decimo' && <th>Parcela</th>}<th>{aba === 'ferias' ? 'Gozo' : aba === 'rescisao' ? 'Demissão' : 'Pagamento'}</th><th>Competência</th>
            <th className="dir">Bruto</th><th className="dir">Descontos</th><th className="dir">Líquido</th><th className="dir">Custo na obra</th><th>Situação</th><th /></tr></thead>
          <tbody>{lista.map((e) => <tr key={e.id} className="clicavel" onClick={() => setVer(e)}><td>{e.colaboradores?.chapa} · {e.colaboradores?.nome}</td>{aba === 'decimo' && <td>{e.tipo === 'decimo1' ? '1ª' : '2ª'}</td>}
            <td>{dataBR(e.data_ref)}{e.tipo === 'ferias' && <> a {dataBR(e.parametros.fim)}</>}{e.tipo === 'rescisao' && <><br /><small className="nota">{RESC[e.parametros.tipo]}</small></>}</td><td>{mesBR(e.competencia)}</td>
            <td className="dir">{brl(e.bruto)}</td><td className="dir">{brl(Number(e.inss) + Number(e.irrf) + Number(e.descontos))}</td><td className="dir"><b>{brl(e.liquido)}</b></td><td className="dir">{brl(e.custo)}</td>
            <td><Selo tom={ST[e.status][1]}>{ST[e.status][0]}</Selo></td><td className="acoes">Abrir</td></tr>)}
            {!lista.length && <tr><td colSpan="10" className="vazio">Nenhum registro.</td></tr>}
            {lista.length > 1 && <tr className="total"><td colSpan={aba === 'decimo' ? 4 : 3}>Total (sem cancelados)</td>{['bruto', null, 'liquido', 'custo'].map((k, i) => { const v = lista.filter((e) => e.status !== 'cancelado')
              return <td key={i} className="dir">{brl(k ? soma(v, (e) => e[k]) : soma(v, (e) => Number(e.inss) + Number(e.irrf) + Number(e.descontos)))}</td> })}<td colSpan="2" /></tr>}</tbody>
        </table></div>
      </section>

      {form && <Modal titulo={form.tipo === 'ferias' ? 'Calcular férias' : 'Calcular rescisão'} onClose={() => setForm(null)}>
        <form className="form" onSubmit={calcular}>
          <label className="cheio"><span>Colaborador *</span><select required value={form.colab} onChange={(e) => setForm({ ...form, colab: e.target.value })}><option value="">—</option>
            {(form.tipo === 'ferias' ? ativos : dados.cols).map((c) => <option key={c.id} value={c.id}>{c.chapa} · {c.nome} (admissão {dataBR(c.admissao)})</option>)}</select></label>
          {form.tipo === 'ferias' ? <>
            <label><span>Início do gozo *</span><input type="date" required value={form.data} onChange={(e) => setForm({ ...form, data: e.target.value })} /></label>
            <label><span>Dias de gozo *</span><input type="number" min="5" max="30" required value={form.dias} onChange={(e) => setForm({ ...form, dias: e.target.value })} /></label>
            <label><span>Abono pecuniário (dias vendidos)</span><input type="number" min="0" max="10" value={form.abono} onChange={(e) => setForm({ ...form, abono: e.target.value })} /><small>Até 10 dias; gozo + abono até 30.</small></label>
          </> : <>
            <label><span>Data da demissão *</span><input type="date" required value={form.data} onChange={(e) => setForm({ ...form, data: e.target.value })} /></label>
            <label><span>Motivo *</span><select value={form.motivo} onChange={(e) => setForm({ ...form, motivo: e.target.value })}>{Object.entries(RESC).map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select></label>
            {['sem_justa_causa', 'acordo'].includes(form.motivo) && <>
              <label style={{ flexDirection: 'row', alignItems: 'center', gap: 8 }}><input type="checkbox" checked={form.avisoTrab} onChange={(e) => setForm({ ...form, avisoTrab: e.target.checked })} /> Aviso prévio trabalhado</label>
              <label><span>Saldo do FGTS para fins rescisórios (R$) *</span><input type="number" step="any" min="0.01" required value={form.fgts} onChange={(e) => setForm({ ...form, fgts: e.target.value })} /><small>Do extrato da conta vinculada; base da multa de {form.motivo === 'acordo' ? '20' : '40'}%.</small></label></>}
          </>}
          <label><span>Média mensal de variáveis (R$)</span><input type="number" step="any" min="0" value={form.media} onChange={(e) => setForm({ ...form, media: e.target.value })} /><small>Horas extras e adicionais habituais; em branco = só o salário. {form.colab && form.data && <button data-grava type="button" className="link" onClick={() => tentar(async () => { const m = await q(sb.rpc('media_variaveis', { p_colab: form.colab, p_ate: form.data })); setForm((f) => ({ ...f, media: String(m ?? 0) })); avisar(Number(m) ? 'Média das folhas fechadas dos últimos 12 meses.' : 'Não há folha fechada com horas extras nos últimos 12 meses.', Number(m) ? 'ok' : 'alerta') })}>Calcular pelas folhas dos últimos 12 meses</button>}</small></label>
          <Erro msg={err} />
          <div className="form-acoes"><button type="button" className="sec" onClick={() => setForm(null)}>Cancelar</button><button data-grava disabled={ocupado}>{ocupado ? 'Calculando…' : 'Calcular'}</button></div>
        </form>
      </Modal>}

      {ver && <Modal titulo={`${TIPO[ver.tipo]} · ${ver.colaboradores?.chapa} · ${ver.colaboradores?.nome}`} onClose={() => setVer(null)}>
        <div className="linha"><Selo tom={ST[ver.status][1]}>{ST[ver.status][0]}</Selo><span>{obra.codigo} · competência {mesBR(ver.competencia)}</span></div>
        <p className="nota">Salário-base {brl(P.salario)}{Number(P.media) ? ` + média de variáveis ${brl(P.media)}` : ''}
          {ver.tipo === 'ferias' && ` · gozo de ${dataBR(ver.data_ref)} a ${dataBR(P.fim)}`}
          {ver.tipo.startsWith('decimo') && ` · ${P.avos}/12 avos · pagamento em ${dataBR(ver.data_ref)}`}
          {ver.tipo === 'rescisao' && ` · ${RESC[P.tipo]} em ${dataBR(ver.data_ref)}${P.aviso_dias ? ` · aviso indenizado de ${P.aviso_dias} dias (contrato projetado até ${dataBR(P.projecao)})` : P.aviso_trabalhado ? ' · aviso trabalhado' : ''}`}</p>
        {ver.exemplo && <p className="erro">Calculado com tabelas de exemplo: não pode ser aprovado nem usado para pagamento.</p>}
        {ver.motivo && ver.status === 'cancelado' && <p className="aviso">Cancelado: {ver.motivo}</p>}
        <table><thead><tr><th>Verba</th><th className="dir">Valor</th></tr></thead><tbody>
          {ver.rubricas.filter((r) => r.t === 'p').map((r) => <tr key={r.r}><td>{r.r}</td><td className="dir">{brl(r.v)}</td></tr>)}
          <tr className="total"><td>Total bruto</td><td className="dir">{brl(ver.bruto)}</td></tr>
          {ver.rubricas.filter((r) => r.t === 'd').map((r) => <tr key={r.r}><td>{r.r}</td><td className="dir neg">−{brl(r.v)}</td></tr>)}
          {Number(ver.ajuste) !== 0 && <tr><td>Ajuste manual: {ver.ajuste_motivo}</td><td className={'dir ' + (ver.ajuste < 0 ? 'neg' : '')}>{brl(ver.ajuste)}</td></tr>}
          <tr className="total"><td>Líquido a pagar ao colaborador</td><td className="dir">{brl(ver.liquido)}</td></tr>
          {ver.rubricas.filter((r) => r.t === 'i').map((r) => <tr key={r.r}><td>{r.r}</td><td className="dir">{brl(r.v)}</td></tr>)}
        </tbody></table>
        <p className="nota">FGTS: {brl(ver.fgts)} · Encargos da empresa: {brl(ver.encargos)} · <b>Custo lançado na obra: {brl(ver.custo)}</b>
          {ver.tipo !== 'rescisao' ? ' (o principal já foi provisionado na folha mensal)' : ' (aviso prévio, multa do FGTS e encargos; 13º e férias já provisionados)'}</p>
        {ver.tipo === 'rescisao' && <p className="aviso">Confira com a contabilidade antes de pagar: o sistema trata aviso prévio indenizado e férias indenizadas como não tributáveis e não calcula média de variáveis sozinho. Saldo de salário e horas do período saem pela folha mensal.</p>}
        <div className="form-acoes"><button className="sec" onClick={() => window.print()}>Imprimir recibo</button>
          {ver.status === 'calculado' && dp && <><button data-grava className="link perigo" onClick={() => acao(ver, 'cancelar')}>Cancelar cálculo</button><button data-grava className="sec" onClick={() => ajustar(ver)}>Ajuste manual</button><button data-grava onClick={() => acao(ver, 'aprovar')}>Aprovar</button></>}
</div>
        {ver.status === 'aprovado' && <p className="nota">O pagamento é registrado pelo financeiro, na tela “Financeiro”.</p>}
      </Modal>}
    </>
  )
}
