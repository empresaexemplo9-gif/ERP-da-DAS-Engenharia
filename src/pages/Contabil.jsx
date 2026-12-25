import { useState } from 'react'
import { sb, q, todos } from '../lib/sb'
import { Crud } from '../lib/Crud'
import { useDados, Erro, Carregando, Selo, brl, dataBR, dataHora, mesBR, fimDoMes, soma, tentar, confirmar, baixarCSV } from '../lib/util'
import { useApp } from '../App'
import { OrigemContabil } from '../lib/Origem'

const TIPO = { ativo: 'Ativo', passivo: 'Passivo', receita: 'Receita', deducao: 'Dedução da receita', custo: 'Custo', despesa: 'Despesa' }
const dc = (v) => (Math.abs(v) < 0.005 ? '—' : brl(Math.abs(v)) + (v > 0 ? ' D' : ' C'))

export default function Contabil() {
  const { obra, obras, ccs, regra } = useApp()
  const [origem, setOrigem] = useState(null)
  const [aba, setAba] = useState('bal'); const [todas, setTodas] = useState(true); const [conta, setConta] = useState(''); const [emp, setEmp] = useState('')   // empresa do grupo (CNPJ): '' = por obra ou consolidado
  const [mes, setMes] = useState(() => { const d = new Date(); d.setDate(0); return d.toISOString().slice(0, 7) })
  const ini = mes + '-01'; const fim = fimDoMes(ini); const pObra = todas ? null : obra.id
  const { dados, erro, recarregar } = useDados(async () => {
    const pEmp = emp === 'principal' ? null : emp
    const [bal, lan, contas, cfg, conc, emps] = await Promise.all([
      emp ? q(sb.rpc('ctb_balancete_cnpj', { p_ini: ini, p_fim: fim, p_empresa: pEmp })) : q(sb.rpc('ctb_balancete', { p_ini: ini, p_fim: fim, p_obra: pObra })),
      todos(() => (emp ? sb.rpc('ctb_lancamentos_cnpj', { p_ini: ini, p_fim: fim, p_empresa: pEmp }) : sb.rpc('ctb_lancamentos', { p_ini: ini, p_fim: fim, p_obra: pObra })).order('data').order('origem').order('origem_id').order('evento').order('debito').order('credito').order('valor').order('historico')),
      q(sb.from('ctb_contas').select('*').order('codigo')), q(sb.from('ctb_config').select('*').single()),
      q(sb.rpc('ctb_conciliacao', { p_obra: obra.id, p_comp: ini })),
      sb.from('empresas_cnpj').select('id, razao, cnpj').eq('ativo', true).order('razao').then((r) => r.data || []),
    ])
    return { bal, lan: lan.sort((a, b) => (a.data < b.data ? -1 : a.data > b.data ? 1 : 0)), contas, cfg, conc, emps }
  }, [obra.id, mes, todas, emp])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const nome = (c) => dados.contas.find((x) => x.codigo === c)?.nome || '?'
  const cod = (id) => obras.find((o) => o.id === id)?.codigo || ''
  const optContas = dados.contas.filter((c) => c.ativo).map((c) => ({ v: c.codigo, l: `${c.codigo} · ${c.nome}` }))
  const sufixo = `${mes}${emp ? '-' + (emp === 'principal' ? 'principal' : (dados.emps.find((x) => x.id === emp)?.cnpj || 'cnpj').replace(/\D/g, '')) : todas ? '' : '-' + obra.codigo}`
  const validar = async (v) => (await confirmar(v ? 'Confirme só depois que o contador conferir o plano de contas, o de-para dos centros de custo e as contas dos lançamentos automáticos. A validação fica registrada com o seu nome.'
    : 'O plano volta a ser tratado como não conferido, e as telas e exportações voltam a mostrar o aviso.', { titulo: v ? 'Marcar plano como validado pelo contador' : 'Desmarcar validação', ok: v ? 'Marcar como validado' : 'Desmarcar' })) &&
    tentar(() => q(sb.from('ctb_config').update({ validado: v }).eq('id', true)), recarregar)
  const expBal = () => baixarCSV(`balancete-${sufixo}.csv`, ['Conta', 'Nome', 'Tipo', 'Saldo anterior', 'Débitos', 'Créditos', 'Saldo final'], dados.bal.map((b) => [b.conta, b.nome, TIPO[b.tipo], Number(b.saldo_anterior), Number(b.debitos), Number(b.creditos), Number(b.saldo_final)]))
  // arquivo para o contador no layout definido em “Regras da empresa” (separador, decimal, data e cabeçalho)
  const expLan = () => { const L = { sep: ';', decimal: ',', data: 'dd/mm/aaaa', cabecalho: true, ...((regra && regra('ctb_export', null)) || {}) }
    const dt = (d) => (L.data === 'aaaa-mm-dd' ? d : L.data === 'ddmmaaaa' ? d.slice(8, 10) + d.slice(5, 7) + d.slice(0, 4) : dataBR(d)); const vl = (v) => Number(v).toFixed(2).replace('.', L.decimal)
    const cel = (v) => { const s = String(v ?? ''); return s.includes(L.sep) || /["\n]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s }
    const linhas = dados.lan.map((l) => [dt(l.data), l.debito, l.credito, vl(l.valor), l.historico, l.evento, cod(l.obra_id)])
    const txt = '\ufeff' + [...(L.cabecalho ? [['Data', 'Conta débito', 'Conta crédito', 'Valor', 'Histórico', 'Evento', 'Obra']] : []), ...linhas].map((l) => l.map(cel).join(L.sep)).join('\r\n')
    const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([txt], { type: 'text/csv;charset=utf-8' })); a.download = `lancamentos-${sufixo}.${L.sep === '\t' ? 'txt' : 'csv'}`
    document.body.appendChild(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 2000) }
  const tD = soma(dados.bal, (b) => b.debitos), tC = soma(dados.bal, (b) => b.creditos)
  const semClasse = dados.lan.filter((l) => [l.debito, l.credito].includes(dados.contas.find((c) => c.nome.startsWith('Conta transitória'))?.codigo))
  // razão da conta escolhida
  const contaSel = conta || dados.bal[0]?.conta || ''
  const bSel = dados.bal.find((b) => b.conta === contaSel)
  let corr = Number(bSel?.saldo_anterior || 0)
  const razao = dados.lan.filter((l) => l.debito === contaSel || l.credito === contaSel).map((l) => { const d = l.debito === contaSel ? Number(l.valor) : 0, c = l.credito === contaSel ? Number(l.valor) : 0; corr += d - c; return { ...l, d, c, corr, contra: l.debito === contaSel ? l.credito : l.debito } })
  const C = dados.conc || {}
  const explicado = Number(C.gerencial) - Number(C.adm_central) - Number(C.aluguel_interno) - Number(C.pendentes) - (Number(C.impostos_gerencial) - Number(C.impostos_contabil)) - Number(C.competencia || 0) + Number(C.depreciacao || 0)
  const resto = explicado - Number(C.contabil)

  return (
    <>
      <div className="linha"><div className="abas">{[['bal', 'Balancete'], ['raz', 'Razão'], ['lan', 'Lançamentos'], ['conc', 'Gerencial × contábil'], ['apoio', 'Apoio ao fechamento'], ['dep', 'Depreciação'], ['plano', 'Plano de contas e de-para']].map(([id, l]) => <button key={id} className={aba === id ? 'ativo' : ''} onClick={() => setAba(id)}>{l}</button>)}</div>
        {aba !== 'plano' && <label className="linha">Mês <input type="month" value={mes} onChange={(e) => e.target.value && setMes(e.target.value)} /></label>}
        {['bal', 'raz', 'lan'].includes(aba) && !emp && <label className="linha"><input type="checkbox" checked={todas} onChange={(e) => setTodas(e.target.checked)} /> Todas as obras (consolidado)</label>}
        {['bal', 'raz', 'lan'].includes(aba) && dados.emps.length > 0 && <label className="linha">Empresa <select value={emp} onChange={(e) => setEmp(e.target.value)} aria-label="Empresa do grupo"><option value="">por obra ou consolidado</option><option value="principal">Empresa principal (obras sem CNPJ próprio)</option>{dados.emps.map((x) => <option key={x.id} value={x.id}>{x.razao} · {x.cnpj}</option>)}</select></label>}</div>
      {!dados.cfg.validado && <p className="erro"><b>Plano de contas de exemplo.</b> As contas, o de-para dos centros de custo e as contas dos lançamentos automáticos ainda não foram conferidos pelo contador. Os relatórios servem para conferência; não envie para a contabilidade como definitivos. Ajuste e marque como validado na aba “Plano de contas e de-para”.</p>}

      {aba === 'bal' && <section className="bloco">
        <div className="bloco-topo"><h3>Balancete de {mesBR(ini)} {emp ? '· ' + (emp === 'principal' ? 'empresa principal' : dados.emps.find((x) => x.id === emp)?.razao || 'empresa') : todas ? '· consolidado' : '· ' + obra.codigo}</h3><button className="sec" onClick={expBal}>Exportar CSV</button><button className="sec" onClick={() => window.print()}>Imprimir</button></div>
        <div className="rolagem"><table>
          <thead><tr><th>Conta</th><th>Nome</th><th>Tipo</th><th className="dir">Saldo anterior</th><th className="dir">Débitos</th><th className="dir">Créditos</th><th className="dir">Saldo final</th></tr></thead>
          <tbody>{dados.bal.map((b) => <tr key={b.conta} className="clicavel" onClick={() => { setConta(b.conta); setAba('raz') }}><td>{b.conta}</td><td>{b.nome}</td><td>{TIPO[b.tipo]}</td><td className="dir">{dc(b.saldo_anterior)}</td>
            <td className="dir">{Number(b.debitos) ? brl(b.debitos) : ''}</td><td className="dir">{Number(b.creditos) ? brl(b.creditos) : ''}</td><td className="dir"><b>{dc(b.saldo_final)}</b></td></tr>)}
            {!dados.bal.length && <tr><td colSpan="7" className="vazio">Sem movimento até este mês.</td></tr>}
            {dados.bal.length > 0 && <tr className="total"><td colSpan="4">Totais do mês {Math.abs(tD - tC) < 0.005 ? <Selo tom="ok">débitos = créditos</Selo> : <Selo tom="ruim">não fecha</Selo>}</td><td className="dir">{brl(tD)}</td><td className="dir">{brl(tC)}</td><td /></tr>}</tbody>
        </table></div>
        <p className="nota">D = saldo devedor, C = saldo credor. Clique numa conta para abrir o razão. No razão, clique num lançamento para abrir o documento de origem. A obra é o centro de custo contábil: desmarque “todas as obras” para o balancete de uma obra.</p>
      </section>}

      {aba === 'raz' && <section className="bloco">
        <div className="bloco-topo"><h3>Razão de {mesBR(ini)}</h3><select value={contaSel} onChange={(e) => setConta(e.target.value)} aria-label="Conta" style={{ maxWidth: 380 }}>{dados.contas.map((c) => <option key={c.codigo} value={c.codigo}>{c.codigo} · {c.nome}</option>)}</select>
          <button className="sec" onClick={() => baixarCSV(`razao-${contaSel}-${sufixo}.csv`, ['Data', 'Histórico', 'Contrapartida', 'Débito', 'Crédito', 'Saldo'], razao.map((r) => [dataBR(r.data), r.historico, r.contra, r.d, r.c, r.corr]))}>Exportar CSV</button></div>
        <div className="rolagem"><table>
          <thead><tr><th>Data</th><th>Evento</th><th>Histórico</th><th>Obra</th><th>Contrapartida</th><th className="dir">Débito</th><th className="dir">Crédito</th><th className="dir">Saldo</th></tr></thead>
          <tbody><tr className="nivel1"><td colSpan="7">Saldo anterior</td><td className="dir">{dc(Number(bSel?.saldo_anterior || 0))}</td></tr>
            {razao.map((r, i) => <tr key={i} className="clicavel" title="Abrir o documento de origem" onClick={() => setOrigem(r)}><td>{dataBR(r.data)}</td><td>{r.evento}</td><td style={{ maxWidth: 360 }}>{r.historico}</td><td>{cod(r.obra_id)}</td><td>{r.contra} · {nome(r.contra)}</td>
              <td className="dir">{r.d ? brl(r.d) : ''}</td><td className="dir">{r.c ? brl(r.c) : ''}</td><td className="dir">{dc(r.corr)}</td></tr>)}
            {!razao.length && <tr><td colSpan="8" className="vazio">Sem movimento nesta conta no mês.</td></tr>}
            <tr className="total"><td colSpan="5">Saldo final</td><td className="dir">{brl(soma(razao, (r) => r.d))}</td><td className="dir">{brl(soma(razao, (r) => r.c))}</td><td className="dir">{dc(corr)}</td></tr></tbody>
        </table></div>
      </section>}

      {origem && <OrigemContabil l={origem} onClose={() => setOrigem(null)} />}
      {aba === 'lan' && <section className="bloco">
        <div className="bloco-topo"><h3>Lançamentos de {mesBR(ini)} {emp ? '· ' + (emp === 'principal' ? 'empresa principal' : dados.emps.find((x) => x.id === emp)?.razao || 'empresa') : todas ? '· consolidado' : '· ' + obra.codigo}</h3><button className="sec" onClick={expLan}>Exportar CSV para a contabilidade</button></div>
        <p className="nota">Gerados automaticamente dos eventos das outras telas; nada é digitado aqui. Clique num lançamento para abrir o documento de origem. Para corrigir um lançamento, corrija o evento de origem (ou o de-para). O arquivo exportado traz data, conta débito, conta crédito, valor e histórico; o leiaute (separador, decimal, formato da data e cabeçalho) é ajustado em “Regras da empresa” conforme o software do contador.</p>
        {semClasse.length > 0 && <p className="aviso">{semClasse.length} lançamento(s) passam pela conta transitória (ajustes, transferências, aportes ou centro de custo sem de-para). Classifique antes de fechar com a contabilidade.</p>}
        <div className="rolagem"><table>
          <thead><tr><th>Data</th><th>Evento</th><th>Histórico</th><th>Obra</th><th>Débito</th><th>Crédito</th><th className="dir">Valor</th></tr></thead>
          <tbody>{dados.lan.map((l, i) => <tr key={i} className="clicavel" title="Abrir o documento de origem" onClick={() => setOrigem(l)}><td>{dataBR(l.data)}</td><td>{l.evento}</td><td style={{ maxWidth: 380 }}>{l.historico}</td><td>{cod(l.obra_id)}</td><td>{l.debito}<br /><small className="nota">{nome(l.debito)}</small></td><td>{l.credito}<br /><small className="nota">{nome(l.credito)}</small></td><td className="dir">{brl(l.valor)}</td></tr>)}
            {!dados.lan.length && <tr><td colSpan="7" className="vazio">Nenhum lançamento no mês.</td></tr>}
            {dados.lan.length > 0 && <tr className="total"><td colSpan="6">{dados.lan.length} lançamento(s)</td><td className="dir">{brl(soma(dados.lan, (l) => l.valor))}</td></tr>}</tbody>
        </table></div>
      </section>}

      {aba === 'conc' && <section className="bloco">
        <div className="bloco-topo"><h3>Por que o RD e o contábil diferem · {obra.codigo} · {mesBR(ini)}</h3></div>
        <p className="nota">O relatório de fechamento (RD) mostra o gerencial; o balancete mostra o contábil. Alguns valores existem só no gerencial e não geram lançamento.</p>
        <table><tbody>
          <tr className="nivel1"><td>Custo do mês no RD (gerencial)</td><td className="dir">{brl(C.gerencial)}</td></tr>
          <tr><td>(−) Taxa de administração central: rateio gerencial da sede</td><td className="dir">{brl(-C.adm_central)}</td></tr>
          <tr><td>(−) Aluguel interno de equipamento próprio: na contabilidade o equipamento gera depreciação</td><td className="dir">{brl(-C.aluguel_interno)}</td></tr>
          <tr><td>(−) Compras ainda pendentes de aprovação: entram no RD como pendentes, mas só são contabilizadas quando aprovadas</td><td className="dir">{brl(-C.pendentes)}</td></tr>
          {Math.abs(Number(C.impostos_gerencial) - Number(C.impostos_contabil)) > 0.005 && <tr><td>(−) Impostos sobre o faturamento: o RD usa a competência da medição; o contábil, a data da NF</td><td className="dir">{brl(-(Number(C.impostos_gerencial) - Number(C.impostos_contabil)))}</td></tr>}
          {Math.abs(Number(C.competencia || 0)) > 0.005 && <tr><td>(−) Compras com mês de custo diferente da data do documento: o RD usa o mês de custo informado na compra; o contábil, a data de emissão</td><td className="dir">{brl(-C.competencia)}</td></tr>}
          {Math.abs(Number(C.depreciacao || 0)) > 0.005 && <tr><td>(+) Depreciação de equipamento próprio: só existe no contábil (no RD o equipamento entra pelo aluguel interno)</td><td className="dir">{brl(C.depreciacao)}</td></tr>}
          <tr className="total"><td>Custo contábil do mês (contas de custo + impostos sobre o faturamento)</td><td className="dir">{brl(C.contabil)}</td></tr>
          <tr><td>Diferença não explicada</td><td className={'dir ' + (Math.abs(resto) > 0.005 ? 'neg' : 'pos')}>{brl(resto)} {Math.abs(resto) > 0.005 ? <Selo tom="ruim">verificar</Selo> : <Selo tom="ok">conciliado</Selo>}</td></tr>
        </tbody></table>
        <p className="nota">Projetado I, Projetado II e a projeção anual são análises e nunca geram lançamento contábil.</p>
      </section>}

      {aba === 'apoio' && <Apoio fim={fim} mes={mes} pObra={pObra} obras={obras} />}
      {aba === 'dep' && <Depreciacao />}
      {aba === 'plano' && <>
        <section className="bloco"><div className="bloco-topo"><h3>Validação pelo contador {dados.cfg.validado ? <Selo tom="ok">validado por {dados.cfg.validado_por} em {dataHora(dados.cfg.validado_em)}</Selo> : <Selo tom="ruim">não validado</Selo>}</h3>
          <button className={dados.cfg.validado ? 'sec' : ''} onClick={() => validar(!dados.cfg.validado)}>{dados.cfg.validado ? 'Desmarcar validação' : 'Marcar como validado'}</button></div>
          <p className="nota">O plano abaixo é um ponto de partida. Substitua pelo plano fornecido pela contabilidade, aponte cada centro de custo para a conta certa e confira as contas dos lançamentos automáticos. As obrigações acessórias (SPED, ECD, ECF, EFD) continuam com a contabilidade.</p></section>
        <Crud table="ctb_contas" pk="codigo" titulo="Plano de contas" order="codigo" podeExcluir={false} aoMudar={recarregar} cols={[{ k: 'codigo', label: 'Código', req: true }, { k: 'nome', label: 'Nome', req: true },
          { k: 'tipo', label: 'Tipo', type: 'select', req: true, options: Object.entries(TIPO).map(([v, l]) => ({ v, l })) }, { k: 'ativo', label: 'Ativa', type: 'bool', def: true }]} />
        <Crud table="ctb_de_para" pk="cc" titulo="De-para: centro de custo → conta de custo" order="cc" podeExcluir={false} aoMudar={recarregar} key={'dp' + dados.contas.length} cols={[
          { k: 'cc', label: 'Centro de custo', type: 'select', req: true, options: ccs.map((c) => ({ v: c.codigo, l: `${c.codigo} · ${c.nome}` })) }, { k: 'conta', label: 'Conta contábil', type: 'select', req: true, options: optContas }]} />
        <Crud table="ctb_de_para_doc" titulo="De-para: tipo de documento da compra → conta" order="tipo_doc" aoMudar={recarregar} key={'dd' + dados.contas.length} vazio="Nenhuma regra por tipo de documento: vale o de-para do centro de custo." cols={[
          { k: 'tipo_doc', label: 'Tipo de documento', type: 'select', req: true, options: ['NF-e', 'NFS-e', 'Recibo', 'RPA', 'Fatura de locação', 'Guia de imposto'].map((v) => ({ v, l: v })) },
          { k: 'cc', label: 'Centro de custo', type: 'select', options: ccs.map((c) => ({ v: c.codigo, l: `${c.codigo} · ${c.nome}` })), fmt: (v) => v || 'Qualquer', dica: 'Em branco = qualquer centro de custo. Com centro de custo, a regra é mais específica e prevalece.' },
          { k: 'conta', label: 'Conta contábil', type: 'select', req: true, options: optContas }]} />
        <Crud table="ctb_param" pk="chave" titulo="Contas dos lançamentos automáticos" order="descricao" podeExcluir={false} aoMudar={recarregar} key={'pm' + dados.contas.length} cols={[
          { k: 'descricao', label: 'Usada em', ro: true }, { k: 'conta', label: 'Conta contábil', type: 'select', req: true, options: optContas }]} />
        <Crud table="fin_contas" titulo="Conta contábil de cada banco" order="nome" podeExcluir={false} aoMudar={recarregar} key={'bc' + dados.contas.length} cols={[
          { k: 'nome', label: 'Conta bancária', ro: true }, { k: 'conta_contabil', label: 'Conta contábil', type: 'select', options: optContas, dica: 'Em branco usa a conta “Banco” dos lançamentos automáticos.', fmt: (v) => (v ? `${v} · ${nome(v)}` : '(padrão)') }]} />
      </>}
    </>
  )
}

// quadro da depreciação dos equipamentos próprios no ano: quota de cada mês, acumulada e saldo a depreciar
function Depreciacao() {
  const [ano, setAno] = useState(new Date().getFullYear())
  const { dados, erro } = useDados(() => todos(() => sb.rpc('equip_depreciacao', { p_ini: `${ano}-01-01`, p_fim: `${ano}-12-31` }).order('codigo').order('equipamento_id').order('data')), [ano])
  const eqs = dados ? [...new Set(dados.map((d) => d.equipamento_id))].map((id) => { const ds = dados.filter((d) => d.equipamento_id === id).sort((a, b) => a.data.localeCompare(b.data)); return { id, ds, u: ds[ds.length - 1] } }) : []
  return (<section className="bloco"><div className="bloco-topo"><h3>Depreciação de equipamentos próprios</h3>
    <label className="linha">Ano <input type="number" style={{ width: 92 }} value={ano} onChange={(e) => e.target.value && setAno(Number(e.target.value))} aria-label="Ano da depreciação" /></label></div>
    <p className="nota">Quota linear mensal = (valor de aquisição − valor residual) ÷ vida útil, a partir do mês da aquisição. Os dados vêm do cadastro de frota. Cada quota já aparece em “Lançamentos” (custo de depreciação a depreciação acumulada) no último dia do mês. O resultado gerencial da obra não muda: lá o equipamento próprio entra pelo aluguel interno.</p>
    <Erro msg={erro} />{!dados && !erro && <Carregando />}
    {dados && <div className="rolagem"><table><thead><tr><th>Equipamento</th><th className="dir">Meses no ano</th><th className="dir">Quota mensal</th><th className="dir">Depreciado no ano</th><th className="dir">Acumulada</th><th className="dir">Saldo a depreciar</th></tr></thead>
      <tbody>{eqs.map((e) => <tr key={e.id}><td>{e.u.codigo} · {e.u.descricao}</td><td className="dir">{e.ds.length}</td><td className="dir">{brl(e.ds[0].quota)}</td><td className="dir">{brl(soma(e.ds, (d) => d.quota))}</td><td className="dir">{brl(e.u.acumulada)}</td><td className="dir"><b>{brl(e.u.saldo)}</b></td></tr>)}
        {!eqs.length && <tr><td colSpan="6" className="vazio">Nenhum equipamento próprio com valor de aquisição, data e vida útil cadastrados.</td></tr>}
        {eqs.length > 1 && <tr className="total"><td colSpan="3">Total</td><td className="dir">{brl(soma(dados, (d) => d.quota))}</td><td className="dir">{brl(soma(eqs, (e) => e.u.acumulada))}</td><td className="dir">{brl(soma(eqs, (e) => e.u.saldo))}</td></tr>}</tbody></table></div>}
  </section>)
}

const ORIG = { compra: 'Compras (fornecedores)', terceiro: 'Terceiros', terc_med: 'Medições de terceiros', locacao: 'Locação de equipamentos', folha: 'Folha (salários líquidos)', evento: 'Férias, 13º e rescisão', dgp: 'DGP', guia_folha: 'Guias da folha', avulso: 'Guias e avulsos', medicao: 'Notas de medição (clientes)' }
// posição de contas a pagar e a receber no último dia do mês, para conferir com o razão de fornecedores, clientes e obrigações
// impostos retidos pelo cliente em cada NF de medição emitida no mês
// folha fechada do mês por rubrica: totais para a contabilidade, sem valor por pessoa
function FolhaApoio({ mes, pObra }) {
  const { dados, erro } = useDados(() => q(sb.rpc('ctb_apoio_folha', { p_comp: mes + '-01', p_obra: pObra })), [mes, pObra])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const grupos = [...new Set(dados.map((x) => x.grupo))]
  const exportar = () => baixarCSV(`folha_rubricas_${mes}.csv`, ['Grupo', 'Rubrica', 'Valor', 'Pessoas'], dados.map((x) => [x.grupo, x.rubrica, Number(x.valor), x.pessoas]))
  return (<section className="bloco"><div className="bloco-topo"><h3>Folha de {mesBR(mes + '-01')} por rubrica</h3>{dados.length > 0 && <button className="link" onClick={exportar}>Exportar para Excel (CSV)</button>}</div>
    <p className="nota">Totais da folha fechada do mês e das férias, 13º e rescisões aprovados com competência no mês. Não mostra o valor de cada pessoa. Serve para conferir os lançamentos de salários, encargos e provisões no balancete.</p>
    <div className="rolagem"><table><thead><tr><th>Rubrica</th><th className="dir">Pessoas</th><th className="dir">Valor</th></tr></thead>
      <tbody>{grupos.flatMap((g) => [<tr key={g} className="nivel1"><td colSpan="3">{g}</td></tr>,
        ...dados.filter((x) => x.grupo === g).map((x) => <tr key={g + x.rubrica}><td>{x.rubrica}</td><td className="dir">{x.pessoas}</td><td className="dir">{brl(x.valor)}</td></tr>)])}
        {!dados.length && <tr><td colSpan="3" className="vazio">Nenhuma folha fechada neste mês.</td></tr>}</tbody></table></div></section>)
}

function Retencoes({ mes, fim, pObra }) {
  const { dados, erro } = useDados(() => q(sb.rpc('retencoes_nf', { p_ini: mes + '-01', p_fim: fim, p_obra: pObra })), [mes, fim, pObra])
  if (erro) return <Erro msg={erro} />
  if (!dados) return null
  const C = [['iss_ret', 'ISS retido'], ['inss_ret', 'INSS retido'], ['ir_ret', 'IR retido'], ['pcc_ret', 'PIS/COFINS/CSLL'], ['glosa', 'Glosa']]
  const exportar = () => baixarCSV(`retencoes_${mes}.csv`, ['Obra', 'Cliente', 'Competência', 'NF', 'Data da NF', 'Valor da NF', ...C.map(([, l]) => l), 'Líquido a receber', 'Vencimento'],
    dados.map((r) => [r.obra, r.cliente || '', dataBR(r.competencia), r.nf_numero, dataBR(r.nf_data), Number(r.valor_nf), ...C.map(([k]) => Number(r[k])), Number(r.liquido), r.vencimento ? dataBR(r.vencimento) : '']))
  return (<section className="bloco"><div className="bloco-topo"><h3>Impostos retidos por NF emitida em {mes}</h3>{dados.length > 0 && <button className="sec" onClick={exportar}>Exportar para Excel (CSV)</button>}</div>
    <div className="rolagem"><table><thead><tr><th>Obra</th><th>Cliente</th><th>NF</th><th>Data</th><th className="dir">Valor da NF</th>{C.map(([k, l]) => <th key={k} className="dir">{l}</th>)}<th className="dir">Líquido a receber</th></tr></thead>
      <tbody>{dados.map((r, i) => <tr key={i}><td>{r.obra}</td><td>{r.cliente || '—'}</td><td>{r.nf_numero}</td><td>{dataBR(r.nf_data)}</td><td className="dir">{brl(r.valor_nf)}</td>{C.map(([k]) => <td key={k} className="dir">{Number(r[k]) ? brl(r[k]) : '—'}</td>)}<td className="dir">{brl(r.liquido)}</td></tr>)}
        {!dados.length && <tr><td colSpan="10" className="vazio">Nenhuma NF de medição emitida neste mês.</td></tr>}
        {dados.length > 0 && <tr className="total"><td colSpan="4">Total</td><td className="dir">{brl(soma(dados, (r) => r.valor_nf))}</td>{C.map(([k]) => <td key={k} className="dir">{brl(soma(dados, (r) => r[k]))}</td>)}<td className="dir">{brl(soma(dados, (r) => r.liquido))}</td></tr>}</tbody></table></div>
    <p className="nota">Retenções informadas pelo financeiro no recebimento de cada NF. Sem retenção informada, as colunas ficam vazias.</p></section>)
}

function Apoio({ fim, mes, pObra, obras }) {
  const { dados, erro } = useDados(() => todos(() => sb.rpc('ctb_apoio', { p_data: fim, p_obra: pObra }).order('tipo').order('emissao').order('favorecido').order('documento').order('origem').order('descricao').order('vencimento').order('valor')), [fim, pObra])
  const exportar = () => baixarCSV(`apoio_${mes}.csv`, ['Tipo', 'Origem', 'Obra', 'Descrição', 'Favorecido / cliente', 'Documento', 'Data de origem', 'Vencimento', 'Valor em aberto', 'Vencido na data'],
    dados.map((t) => [t.tipo === 'pagar' ? 'A pagar' : 'A receber', ORIG[t.origem] || t.origem, obras.find((o) => o.id === t.obra_id)?.codigo || '', t.descricao, t.favorecido || '', t.documento || '', dataBR(t.emissao), dataBR(t.vencimento), Number(t.valor), t.vencido ? 'sim' : '']))
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const bloco = (tipo, titulo) => { const ts = dados.filter((t) => t.tipo === tipo); const grupos = [...new Set(ts.map((t) => t.origem))]
    return <section className="bloco" key={tipo}><div className="bloco-topo"><h3>{titulo} em aberto em {dataBR(fim)}</h3><b>{brl(soma(ts, (t) => t.valor))}</b></div>
      <div className="rolagem" style={{ maxHeight: 460 }}><table><thead><tr><th>Origem</th><th>Favorecido / cliente</th><th>Documento</th><th>Descrição</th><th>Data de origem</th><th>Vencimento</th><th className="dir">Em aberto</th></tr></thead>
        <tbody>{grupos.flatMap((g) => { const gs = ts.filter((t) => t.origem === g); return [<tr key={g} className="nivel1"><td colSpan="6">{ORIG[g] || g} · {gs.length} título(s)</td><td className="dir">{brl(soma(gs, (t) => t.valor))}</td></tr>,
          ...gs.map((t, i) => <tr key={g + i}><td /><td>{t.favorecido || '—'}</td><td>{t.documento || '—'}</td><td>{t.descricao}</td><td>{dataBR(t.emissao)}</td><td>{dataBR(t.vencimento)}{t.vencido && <> <Selo tom="ruim">vencido</Selo></>}</td><td className="dir">{brl(t.valor)}</td></tr>)] })}
          {!ts.length && <tr><td colSpan="7" className="vazio">Nada em aberto nesta data.</td></tr>}</tbody></table></div></section> }
  return (<><p className="nota">Posição no último dia do mês escolhido: entra o título cuja origem (emissão do documento, competência da folha, data da nota) é até essa data e que ainda não estava pago nela, mesmo que tenha sido pago depois. Serve para conferir com o saldo de fornecedores, clientes, salários e impostos a recolher no balancete. Projeções, compras ainda não aprovadas e prévias de medição não entram.
      {' '}<button className="link" onClick={exportar} disabled={!dados.length}>Exportar para Excel (CSV)</button></p>
    {bloco('pagar', 'Contas a pagar')}{bloco('receber', 'Contas a receber')}<FolhaApoio mes={mes} pObra={pObra} /><Retencoes mes={mes} fim={fim} pObra={pObra} /></>)
}
