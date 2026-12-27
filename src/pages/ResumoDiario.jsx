import { useState, useEffect } from 'react'
import { sb, q } from '../lib/sb'
import { Crud } from '../lib/Crud'
import { useDados, Erro, Carregando, Selo, num, dataBR, dataHora, hojeISO, mesBR, fimDoMes, tentar, avisar, confirmar } from '../lib/util'
import { useApp } from '../App'

const COND = { trabalhado: ['Trabalhado', 'ok'], parcial: ['Parcial', 'alerta'], impraticavel: ['Impraticável', 'ruim'], folga: ['Folga', ''] }
const CLIMA = { sol: 'Sol', nublado: 'Nublado', chuva: 'Chuva' }
const ST = { rascunho: ['Aguardando validação', 'alerta'], validado: ['Validado', 'ok'], enviado: ['Enviado', 'azul'] }
const maisDias = (iso, n) => { const d = new Date(iso + 'T12:00:00'); d.setDate(d.getDate() + n); return d.toISOString().slice(0, 10) }
const SEMANA = ['domingo', 'segunda-feira', 'terça-feira', 'quarta-feira', 'quinta-feira', 'sexta-feira', 'sábado']
const VAZIO = { programado: true, condicao: 'trabalhado', clima: '', chuva_mm: '', efetivo: '', motivo_parada: '', obs: '' }

// texto simples do resumo, para o programa de e-mail do usuário
const textoResumo = (R, obs) => { const di = R.diario || {}, eq = R.equipamentos || {}
  return [`Resumo diário de produção · ${dataBR(R.data)}`, `${R.obra?.codigo} · ${R.obra?.nome}`, '',
    `Condição: ${COND[di.condicao]?.[0] || '—'} · Clima: ${CLIMA[di.clima] || '—'}${di.chuva_mm != null ? ` · chuva de ${num(di.chuva_mm, 1)} mm` : ''} · Efetivo: ${num(di.efetivo ?? R.efetivo_ponto, 0)}`,
    ...(di.motivo_parada ? [`Motivo de parada: ${di.motivo_parada}`] : []), '',
    ...(R.servicos?.length ? R.servicos.map((s) => `${s.servico}${s.trecho ? ' (' + s.trecho + ')' : ''}: realizado ${num(s.executado)} ${s.unidade}${s.planejado != null ? ` de ${num(s.planejado)} planejados` : ''}${s.eficiencia != null ? ` · eficiência ${num(s.eficiencia, 0)}%` : ''} · acumulado ${num(s.acumulado)}`) : ['Dia sem produção lançada.']), '',
    `Equipamentos: ${num(eq.horas_trab, 1)} h trabalhadas · ${num(eq.parada_mecanica, 1)} h de parada mecânica · ${num(eq.litros, 0)} L de combustível`,
    ...(R.ocorrencias || []).map((o) => `- ${o.codigo}: ${num(o.horas, 1)} h de ${o.tipo} · ${o.texto}`),
    ...(obs ? ['', `Observações do controller: ${obs}`] : [])].join('\n') }

export default function ResumoDiario() {
  const { obra, eh } = useApp()
  const [dia, setDia] = useState(() => maisDias(hojeISO(), -1))
  const [n, setN] = useState(0); const mudou = () => setN((x) => x + 1)
  const [di, setDi] = useState(VAZIO); const [obs, setObs] = useState(''); const [sujo, setSujo] = useState(false)
  const escreve = eh('diretor', 'engenheiro', 'controller')
  const { dados, erro } = useDados(async () => {
    const [vivo, salvo, dest] = await Promise.all([q(sb.rpc('resumo_diario_dados', { p_obra: obra.id, p_data: dia })),
      sb.from('resumo_diario').select('dados').eq('obra_id', obra.id).eq('data', dia).maybeSingle().then((r) => r.data?.dados || null),
      sb.from('resumo_destinatarios').select('nome, email').eq('obra_id', obra.id).eq('ativo', true).order('nome').then((r) => r.data || [])])
    return { vivo: vivo || { data: dia, obra: null, folga: null, diario: null, servicos: [], validacao: null, ocorrencias: [], equipamentos: { n: 0, litros: 0, paradas: 0, disposicao: 0, horas_trab: 0, parada_mecanica: 0 }, sem_producao: true, efetivo_ponto: 0 }, salvo, dest } }, [obra.id, dia, n])   // sem obra liberada a função devolve vazio: a tela abre com o dia zerado
  const mes = dia.slice(0, 7)
  const { dados: per } = useDados(() => q(sb.rpc('resumo_periodo', { p_obra: obra.id, p_ini: mes + '-01', p_fim: fimDoMes(mes + '-01') > hojeISO() ? hojeISO() : fimDoMes(mes + '-01') })), [obra.id, mes, n])
  useEffect(() => { if (!dados) return; const d = dados.vivo?.diario
    setDi(d ? { programado: d.programado, condicao: d.condicao, clima: d.clima || '', chuva_mm: d.chuva_mm ?? '', efetivo: d.efetivo ?? '', motivo_parada: d.motivo_parada || '', obs: d.obs || '' } : { ...VAZIO, condicao: dados.vivo?.folga ? 'folga' : 'trabalhado', programado: !dados.vivo?.folga })
    setObs(dados.vivo?.validacao?.obs || ''); setSujo(false) }, [dados])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const V = dados.vivo; const val = V.validacao || { status: 'rascunho' }; const fechado = val.status !== 'rascunho'
  const R = fechado && dados.salvo ? dados.salvo : V                      // validado: vale o retrato do momento da validação
  const mudouDepois = fechado && dados.salvo && JSON.stringify(dados.salvo.servicos) !== JSON.stringify(V.servicos)
  const D = R.diario || {}, EQ = R.equipamentos || {}
  const campo = (k, v) => { setDi({ ...di, [k]: v }); setSujo(true) }
  const numOuNulo = (x) => (x === '' || x == null ? null : Number(String(x).replace(',', '.')))
  const salvarDiario = () => tentar(() => q(sb.from('obra_diario').upsert({ obra_id: obra.id, data: dia, programado: di.condicao === 'folga' ? false : !!di.programado, condicao: di.condicao, clima: di.clima || null, chuva_mm: numOuNulo(di.chuva_mm),
    efetivo: numOuNulo(di.efetivo), motivo_parada: di.motivo_parada || null, obs: di.obs || null }, { onConflict: 'obra_id,data' })), mudou, 'Diário de obra salvo.')
  const validar = async () => { if (sujo) return avisar('Salve o diário de obra antes de validar.', 'alerta')
    if (!(await confirmar(`Validar o resumo de ${dataBR(dia)}? O diário do dia fica travado e o resumo fica pronto para o envio.`, { titulo: 'Validar resumo diário', ok: 'Validar' }))) return
    tentar(() => q(sb.rpc('resumo_diario_validar', { p_obra: obra.id, p_data: dia, p_obs: obs })), mudou, 'Resumo validado.') }
  const reabrir = async () => { if (await confirmar('Reabrir o resumo para corrigir o diário ou as observações? Será preciso validar de novo antes de enviar.', { titulo: 'Reabrir resumo', ok: 'Reabrir' })) tentar(() => q(sb.rpc('resumo_diario_reabrir', { p_obra: obra.id, p_data: dia })), mudou) }
  const emails = dados.dest.map((d) => d.email)
  // envio pelo servidor: só funciona depois de a empresa configurar o serviço de e-mail; sem isso, vale o programa de e-mail do usuário
  const enviarAuto = () => tentar(async () => { const { data, error } = await sb.functions.invoke('resumo-email', { body: { obra_id: obra.id, data: dia } })
    if (error) throw new Error('Não foi possível chamar o envio automático. Use “Abrir no programa de e-mail”.')
    if (data?.erro === 'nao_configurado') throw new Error('O envio automático ainda não foi configurado pela empresa (serviço de e-mail e remetente). Use “Abrir no programa de e-mail”.')
    if (data?.erro) throw new Error(data.erro)
    avisar('Resumo enviado para ' + data.enviado.join(', ') + '.', 'ok') }, mudou)
  const mailto = `mailto:${emails.map(encodeURIComponent).join(',')}?subject=${encodeURIComponent(`Resumo diário de produção · ${obra.codigo} · ${dataBR(dia)}`)}&body=${encodeURIComponent(textoResumo(R, val.obs))}`
  const marcarEnvio = () => { sb.rpc('resumo_diario_marcar_envio', { p_obra: obra.id, p_data: dia, p_para: emails.join(', ') }).then(({ error }) => { if (error) avisar(error.message); else { avisar('Envio registrado.', 'ok'); mudou() } }) }
  const servCols = [...new Set((per || []).flatMap((p) => Object.keys(p.producao || {})))].sort()
  const diaSem = SEMANA[new Date(dia + 'T12:00:00').getDay()]

  return (
    <>
      <p className="nota">O resumo do dia é montado sozinho com os lançamentos de produção, equipamentos e combustível. O controller lança o diário de obra (condição, clima e efetivo), justifica os desvios e valida;
        validado, o resumo segue por e-mail aos destinatários da obra. Às 7h, o sistema avisa o controller e a diretoria de que o resumo de ontem está montado.</p>
      <div className="linha" style={{ marginBottom: 12 }}>
        <button className="sec" onClick={() => setDia(maisDias(dia, -1))} aria-label="Dia anterior">◀</button>
        <input type="date" value={dia} max={hojeISO()} onChange={(e) => e.target.value && e.target.value <= hojeISO() && setDia(e.target.value)} aria-label="Dia do resumo" />
        <button className="sec" disabled={dia >= hojeISO()} onClick={() => setDia(maisDias(dia, 1))} aria-label="Dia seguinte">▶</button>
        <span className="nota">{diaSem}</span><Selo tom={ST[val.status][1]}>{ST[val.status][0]}</Selo>
        {val.validado_por && fechado && <span className="nota">validado por {val.validado_por} em {dataHora(val.validado_em)}</span>}
        {val.status === 'enviado' && <span className="nota">· enviado por {val.enviado_por} em {dataHora(val.enviado_em)}</span>}
      </div>

      <section className="bloco"><div className="bloco-topo"><h3>Diário de obra · {dataBR(dia)}</h3>{escreve && !fechado && <button data-grava onClick={salvarDiario} disabled={!sujo && !!V.diario}>{V.diario ? 'Salvar diário' : 'Lançar diário'}</button>}</div>
        {V.folga && <p className="aviso">Dia dentro da folga de pagamento cadastrada: {V.folga}.</p>}
        <div className="form">
          <label><span>Condição de trabalho</span><select data-edita disabled={!escreve || fechado} value={di.condicao} onChange={(e) => campo('condicao', e.target.value)} aria-label="Condição de trabalho">{Object.entries(COND).map(([k, [l]]) => <option key={k} value={k}>{l}</option>)}</select></label>
          <label><span>Dia programado</span><select data-edita disabled={!escreve || fechado || di.condicao === 'folga'} value={di.condicao === 'folga' ? 'nao' : di.programado ? 'sim' : 'nao'} onChange={(e) => campo('programado', e.target.value === 'sim')} aria-label="Dia programado"><option value="sim">Sim</option><option value="nao">Não</option></select>
            <small>Base dos dias trabalhados e da média por dia trabalhado.</small></label>
          <label><span>Clima</span><select data-edita disabled={!escreve || fechado} value={di.clima} onChange={(e) => campo('clima', e.target.value)} aria-label="Clima"><option value="">—</option>{Object.entries(CLIMA).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></label>
          <label><span>Chuva (mm)</span><input data-edita type="number" step="any" min="0" disabled={!escreve || fechado} value={di.chuva_mm} onChange={(e) => campo('chuva_mm', e.target.value)} aria-label="Chuva em milímetros" /></label>
          <label><span>Efetivo presente</span><input data-edita type="number" min="0" disabled={!escreve || fechado} value={di.efetivo} placeholder={V.efetivo_ponto ? V.efetivo_ponto + ' no ponto' : ''} onChange={(e) => campo('efetivo', e.target.value)} aria-label="Efetivo presente" />
            <small>Em branco, o resumo usa os colaboradores com horas no ponto do dia ({num(V.efetivo_ponto, 0)}).</small></label>
          <label><span>Motivo de parada{['parcial', 'impraticavel'].includes(di.condicao) && ' *'}</span><input data-edita disabled={!escreve || fechado} value={di.motivo_parada} onChange={(e) => campo('motivo_parada', e.target.value)} aria-label="Motivo de parada" />
            <small>Obrigatório em dia parcial ou impraticável e em dia programado sem produção.</small></label>
          <label style={{ gridColumn: '1 / -1' }}><span>Observações do dia</span><input data-edita disabled={!escreve || fechado} value={di.obs} onChange={(e) => campo('obs', e.target.value)} aria-label="Observações do dia" /></label>
        </div>
        {!V.diario && <p className="nota">O diário deste dia ainda não foi lançado.</p>}</section>

      <section className="bloco"><div className="bloco-topo"><h3>Resumo de produção · {dataBR(dia)}</h3><button className="sec" onClick={() => window.print()}>Imprimir / PDF</button></div>
        {mudouDepois && <p className="aviso">Os lançamentos de produção mudaram depois da validação. O quadro abaixo é o que foi validado; reabra o resumo para atualizar.</p>}
        <div className="cartoes">
          <div className="kpi"><span>Condição</span><b>{COND[D.condicao]?.[0] || '—'}</b><small>{D.programado === false ? 'dia não programado' : 'dia programado'}</small></div>
          <div className="kpi"><span>Clima</span><b>{CLIMA[D.clima] || '—'}</b><small>{D.chuva_mm != null ? 'chuva de ' + num(D.chuva_mm, 1) + ' mm' : ''}</small></div>
          <div className="kpi"><span>Efetivo presente</span><b>{num(D.efetivo ?? R.efetivo_ponto, 0)}</b><small>{D.efetivo != null ? 'informado no diário' : 'pelo ponto do dia'}</small></div>
          <div className="kpi"><span>Horas trabalhadas</span><b>{num(EQ.horas_trab, 1)}</b><small>{num(EQ.n, 0)} equipamento(s)</small></div>
          <div className="kpi"><span>Parada mecânica</span><b>{num(EQ.parada_mecanica, 1)}</b><small>h de manutenção</small></div>
          <div className="kpi"><span>Combustível</span><b>{num(EQ.litros, 0)}</b><small>L abastecidos</small></div>
        </div>
        <div className="rolagem"><table><thead><tr><th>Serviço</th><th>Trecho executado</th><th className="dir">Planejado</th><th className="dir">Realizado</th><th className="dir">Eficiência</th><th className="dir">Acumulado no mês</th><th className="dir">Acumulado na obra</th></tr></thead>
          <tbody>{R.servicos.map((s) => <tr key={s.servico + s.unidade}><td>{s.servico}<br /><small className="nota">{s.nome}</small></td><td>{s.trecho || s.frentes || '—'}{s.trecho && s.frentes && <><br /><small className="nota">{s.frentes}</small></>}</td>
            <td className="dir">{s.planejado != null ? num(s.planejado) : '—'}{s.origem && <><br /><small className="nota">{s.origem}</small></>}</td><td className="dir">{num(s.executado)} {s.unidade}</td>
            <td className="dir">{s.eficiencia == null ? '—' : <Selo tom={s.eficiencia >= 100 ? 'ok' : s.eficiencia >= 85 ? 'alerta' : 'ruim'}>{num(s.eficiencia, 0)}%</Selo>}</td><td className="dir">{num(s.acumulado_mes)}</td><td className="dir">{num(s.acumulado)}</td></tr>)}
            {R.servicos.length === 0 && <tr><td colSpan="7" className="vazio">Nenhuma produção lançada nem programada neste dia.</td></tr>}</tbody></table></div>
        {R.sem_producao && !obra.vazia && <p className={D.motivo_parada || val.obs ? 'nota' : 'erro'}><b>Dia sem produção.</b> {D.motivo_parada ? 'Motivo: ' + D.motivo_parada + '.' : val.obs ? '' : 'Informe o motivo de parada no diário de obra ou nas observações.'}</p>}
        <h4 style={{ margin: '14px 0 6px' }}>Ocorrências mecânicas e paradas</h4>
        {R.ocorrencias.length === 0 ? <p className="nota">Nenhuma parada ou manutenção apontada nos equipamentos neste dia.</p>
          : <div className="rolagem"><table><thead><tr><th>Equipamento</th><th>Tipo</th><th className="dir">Horas</th><th>Ocorrência</th></tr></thead>
            <tbody>{R.ocorrencias.map((o, i) => <tr key={i}><td>{o.codigo} · {o.descricao}</td><td>{o.tipo}</td><td className="dir">{num(o.horas, 1)}</td><td>{o.texto}</td></tr>)}</tbody></table></div>}
        {fechado && val.obs && <p style={{ marginTop: 12 }}><b>Observações do controller:</b> {val.obs}</p>}</section>

      <section className="bloco"><div className="bloco-topo"><h3>Observações e validação</h3>
        <div className="linha">{escreve && !fechado && <button data-grava onClick={validar}>Validar resumo</button>}{escreve && fechado && <button data-grava className="sec" onClick={reabrir}>Reabrir</button>}</div></div>
        <label className="campo-largo"><span className="nota">Observações do controller: justifique os desvios do dia (serviço abaixo do planejado, dia sem produção, ocorrência relevante).</span>
          <textarea data-edita rows="3" disabled={!escreve || fechado} value={obs} onChange={(e) => setObs(e.target.value)} aria-label="Observações do controller" style={{ width: '100%', marginTop: 6 }} /></label>
        <p className="nota">A validação exige o diário do dia, o motivo quando o dia programado ficou sem produção e a justificativa quando algum serviço ficou abaixo do mínimo da regra “Eficiência mínima sem justificativa” (Regras da empresa).</p></section>

      <section className="bloco"><div className="bloco-topo"><h3>Envio por e-mail</h3>
        {escreve && fechado && <div className="linha"><button data-grava onClick={enviarAuto} disabled={!emails.length}>Enviar por e-mail</button>
          <a data-grava className={'botao sec' + (emails.length ? '' : ' desativado')} href={emails.length ? mailto : undefined} onClick={() => emails.length && marcarEnvio()}>Abrir no programa de e-mail</a></div>}</div>
        {!fechado && <p className="nota">O envio é liberado depois da validação.</p>}
        {val.status === 'enviado' && <p className="nota">Enviado para: {val.enviado_para}.</p>}
        {fechado && !emails.length && <p className="aviso">Cadastre ao menos um destinatário ativo para enviar o resumo.</p>}
        <Crud table="resumo_destinatarios" titulo="Destinatários do resumo diário" filter={{ obra_id: obra.id }} order="nome" podeEditar={eh('diretor', 'engenheiro')} aoMudar={mudou} vazio="Nenhum destinatário cadastrado para esta obra."
          cols={[{ k: 'nome', label: 'Nome', req: true }, { k: 'email', label: 'E-mail', req: true }, { k: 'ativo', label: 'Recebe o resumo', type: 'bool', def: true }]} /></section>

      <section className="bloco"><div className="bloco-topo"><h3>Resumo de {mesBR(mes + '-01')}, um dia por linha</h3></div>
        {!per ? <Carregando /> : <div className="rolagem" style={{ maxHeight: 460 }}><table><thead><tr><th>Data</th><th>Condição</th><th>Clima</th>{servCols.map((c) => <th key={c} className="dir">{c}</th>)}<th className="dir">Horas trabalhadas</th><th className="dir">Parada mecânica</th><th className="dir">Combustível (L)</th><th>Motivo de parada</th><th>Resumo</th></tr></thead>
          <tbody>{per.map((p) => <tr key={p.data} className={'clicavel' + (p.data === dia ? ' sel' : '')} onClick={() => setDia(p.data)}><td>{dataBR(p.data)}</td>
            <td>{p.condicao ? <Selo tom={COND[p.condicao][1]}>{COND[p.condicao][0]}</Selo> : <small className="nota">sem diário</small>}</td><td>{CLIMA[p.clima] || '—'}{p.chuva_mm > 0 && <small className="nota"> · {num(p.chuva_mm, 1)} mm</small>}</td>
            {servCols.map((c) => <td key={c} className="dir">{p.producao?.[c] ? <>{num(p.producao[c].q)}{p.producao[c].ef != null && <small className="nota"> · {num(p.producao[c].ef, 0)}%</small>}</> : '—'}</td>)}
            <td className="dir">{num(p.horas_trab, 1)}</td><td className="dir">{num(p.parada_mecanica, 1)}</td><td className="dir">{num(p.litros, 0)}</td><td>{p.motivo || '—'}</td><td>{p.status !== 'rascunho' || p.condicao || Object.keys(p.producao || {}).length || Number(p.horas_trab) > 0 ? <Selo tom={ST[p.status][1]}>{ST[p.status][0]}</Selo> : <small className="nota">sem lançamentos</small>}</td></tr>)}</tbody></table></div>}
        <p className="nota">Clique num dia para abrir o diário e o resumo dele. Ao lado da quantidade de cada serviço aparece a eficiência do dia.</p></section>
    </>
  )
}
