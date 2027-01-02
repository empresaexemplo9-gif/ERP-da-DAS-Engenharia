import { useEffect, useState } from 'react'
import { sb, q } from '../lib/sb'
import { Crud } from '../lib/Crud'
import { useDados, Erro, Carregando, Selo, Modal, brl, num, dataBR, mesBR, hojeISO, soma, tentar, avisar, confirmar, perguntar } from '../lib/util'
import { useApp } from '../App'
import { todos } from './Colaboradores'

export const TIPOS = { T: 'Trabalhado', DT: 'Folga trabalhada', F: 'Falta', A: 'Atestado médico', AB: 'Abonado', B: 'Banco de folga', D: 'Descanso', FE: 'Férias', P: 'Previdência (INSS)', VF: 'Visita familiar', C: 'Transferido para outra obra' }
const ST = { aberto: ['Aberto para lançamento', ''], enviado: ['Aguardando aprovação do engenheiro', 'alerta'], aprovado: ['Aprovado · aguardando a folha', 'azul'], folha_fechada: ['Folha fechada', 'ok'] }
const DIAS = ['dom', 'seg', 'ter', 'qua', 'qui', 'sex', 'sáb']
const dts = (ini, fim) => { const r = []; for (let d = new Date(ini + 'T12:00'); d <= new Date(fim + 'T12:00'); d.setDate(d.getDate() + 1)) r.push(d.toISOString().slice(0, 10)); return r }
const dow = (d) => new Date(d + 'T12:00').getDay()
const hm = (t) => (t ? String(t).slice(0, 5) : '')

// os mesmos padrões com que a configuração de ponto de uma obra nasce no banco
const CFG_PADRAO = { dia_inicio: 1, carga_util: 8, carga_sabado: 4, limite_he: 2, entrada_padrao: '07:00:00', saida_padrao: '16:00:00', intervalo_padrao: 60, noturno_ini: '22:00:00', noturno_fim: '05:00:00',
  noturno_pct: 20, noturno_hora_reduzida: true, desconta_dsr: true, noturno_prorroga: 'integral', alim_tolerancia_pct: 5, he_pct_normal: 50, he_pct_folga: 100 }

export default function Ponto() {
  const { obra, eh, regra } = useApp()
  const antecipado = regra('ponto_antecipado', false) === true   // regra da empresa: enviar antes do fim do período e lançar data futura
  const lanca = eh('adm', 'dp', 'diretor')
  const [mes, setMes] = useState(null); const [aba, setAba] = useState('dia'); const [dia, setDia] = useState(hojeISO()); const [equipe, setEquipe] = useState('')
  const [ed, setEd] = useState({}); const [ocupado, setOcupado] = useState(false); const [branco, setBranco] = useState(false)
  useEffect(() => { q(sb.rpc('ponto_competencia', { p_obra: obra.id, p_data: hojeISO() })).then((c) => setMes(String(c).slice(0, 7))).catch(() => setMes(hojeISO().slice(0, 7))) }, [obra.id])
  const comp = mes ? mes + '-01' : null
  const { dados, erro, recarregar } = useDados(async () => {
    if (!comp) return null
    const per = await q(sb.rpc('ponto_periodo', { p_obra: obra.id, p_comp: comp }))
    const p = Array.isArray(per) ? per[0] : per
    const [cols, dias, periodo, feriados, equipes, cfg, extras, transf, entradas, vig] = await Promise.all([
      todos(() => sb.from('colaboradores').select('*, funcoes(nome)').eq('obra_id', obra.id).in('situacao', ['ativo', 'desligado']).order('nome').order('id')),
      todos(() => sb.from('ponto_dias').select('*').eq('obra_id', obra.id).gte('data', p.ini).lte('data', p.fim).order('data').order('colaborador_id')),   // todas as linhas do período, página a página
      q(sb.from('ponto_periodos').select('*').eq('obra_id', obra.id).eq('competencia', comp).maybeSingle()),
      q(sb.from('feriados').select('*').or(`obra_id.is.null,obra_id.eq.${obra.id}`).gte('data', p.ini).lte('data', p.fim)),   // nacionais e os desta obra: o feriado municipal de outra obra não vale aqui
      q(sb.from('equipes').select('*').eq('obra_id', obra.id).order('nome')),
      q(sb.from('ponto_config').select('*').eq('obra_id', obra.id).maybeSingle()).then((c) => c || CFG_PADRAO),   // obra em branco (sem obra cadastrada) não tem configuração: valem os padrões
      todos(() => sb.from('ponto_extras').select('*').eq('obra_id', obra.id).eq('competencia', comp).order('id')),
      // quem saiu por transferência continua na lista até a véspera; quem chegou só entra a partir da data da transferência
      q(sb.rpc('ponto_transferidos', { p_obra: obra.id, p_ini: p.ini, p_fim: p.fim })).catch(() => []),
      q(sb.from('colab_transferencias').select('colaborador_id, data').eq('para_obra', obra.id).gt('data', p.ini)).catch(() => []),
      q(sb.from('ponto_config_vig').select('ate, cfg').eq('obra_id', obra.id).gte('ate', p.ini).order('ate')).catch(() => []),
    ])
    const vespera = (d) => { const x = new Date(d + 'T12:00:00'); x.setDate(x.getDate() - 1); return x.toISOString().slice(0, 10) }
    for (const c of cols) { const e = entradas.filter((t) => t.colaborador_id === c.id).map((t) => t.data).sort().pop(); if (e && e > c.admissao) c.admissao = e }
    for (const t of transf) if (!cols.some((c) => c.id === t.id)) cols.push({ id: t.id, chapa: t.chapa, nome: t.nome, tipo: t.tipo, admissao: t.admissao, demissao: vespera(t.saiu_em), equipe_id: t.equipe_id, situacao: 'ativo', funcoes: { nome: t.funcao }, transferido: t.saiu_em })
    cols.sort((a, b) => a.nome.localeCompare(b.nome, 'pt'))
    const cfgAtual = cfg; const cfgDe = (d) => { const v = vig.find((x) => x.ate >= d); return v ? { ...cfgAtual, ...v.cfg } : cfgAtual }
    return { ini: p.ini, fim: p.fim, cols: cols.filter((c) => c.admissao <= p.fim && (!c.demissao || c.demissao >= p.ini)), dias, periodo, feriados, equipes, cfg, extras, cfgDe }
  }, [obra.id, comp])

  const status = dados?.periodo?.status || 'aberto'
  const aberto = status === 'aberto'
  const folga = (d) => dow(d) === 0 || dados.feriados.some((f) => f.data === d)
  const ativoEm = (c, d) => c.admissao <= d && (!c.demissao || c.demissao >= d)
  const reg = (c, d) => dados.dias.find((x) => x.colaborador_id === c.id && x.data === d)
  const padrao = (d) => { const cf = dados.cfgDe(d); return folga(d) ? { tipo: 'D', entrada: '', saida: '', intervalo_min: 0 }
    : cf.horario_dias?.[dow(d)]?.entrada ? { tipo: 'T', entrada: cf.horario_dias[dow(d)].entrada, saida: cf.horario_dias[dow(d)].saida || '', intervalo_min: Number(cf.horario_dias[dow(d)].intervalo) || 0 }   // horário próprio do dia da semana
    : dow(d) === 6 ? { tipo: 'T', entrada: hm(cf.entrada_padrao), saida: (() => { const [h, m] = hm(cf.entrada_padrao).split(':').map(Number); const t = h * 60 + m + cf.carga_sabado * 60; return String(Math.floor(t / 60)).padStart(2, '0') + ':' + String(t % 60).padStart(2, '0') })(), intervalo_min: 0 }
    : { tipo: 'T', entrada: hm(cf.entrada_padrao), saida: hm(cf.saida_padrao), intervalo_min: cf.intervalo_padrao } }
  const doDia = dados ? dados.cols.filter((c) => ativoEm(c, dia) && (!equipe || c.equipe_id === equipe)) : []
  // monta a grade do dia: o que já foi lançado, ou o padrão da obra para quem ainda não tem
  useEffect(() => {
    if (!dados) return
    const e = {}
    for (const c of doDia) { const r = reg(c, dia)
      e[c.id] = r ? { tipo: r.tipo, entrada: hm(r.entrada), saida: hm(r.saida), intervalo_min: r.intervalo_min, int_saida: hm(r.int_saida), int_volta: hm(r.int_volta), cafe: r.cafe, almoco: r.almoco, lanche: r.lanche, jantar: r.jantar, salvo: true }
        : { ...padrao(dia), cafe: false, almoco: false, lanche: false, jantar: false, salvo: false } }
    setEd(e)
    // eslint-disable-next-line
  }, [dados, dia, equipe])

  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const dias = dts(dados.ini, dados.fim)
  const set = (id, k, v) => setEd({ ...ed, [id]: { ...ed[id], [k]: v } })
  const e1236 = (c) => dados.equipes.find((x) => x.id === c.equipe_id)?.escala === '12x36'   // na escala 12 × 36 o descanso cai em qualquer dia
  const futuro = dia > hojeISO() && !antecipado
  const salvarDia = async () => {
    if (ocupado) return
    if (futuro && doDia.some((c) => ed[c.id]?.tipo !== 'FE')) return avisar(`O ponto é lançado até a data de hoje: ${dataBR(dia)} ainda não aconteceu. Só férias (FE) podem ser lançadas adiante.`, 'erro')
    setOcupado(true)
    await tentar(() => q(sb.from('ponto_dias').upsert(doDia.map((c) => { const e = ed[c.id]; const trab = ['T', 'DT'].includes(e.tipo)
      return { obra_id: obra.id, colaborador_id: c.id, data: dia, tipo: e.tipo, entrada: trab ? e.entrada || null : null, saida: trab ? e.saida || null : null, intervalo_min: Number(e.intervalo_min) || 0, int_saida: trab ? e.int_saida || null : null, int_volta: trab ? e.int_volta || null : null, cafe: !!e.cafe, almoco: !!e.almoco, lanche: !!e.lanche, jantar: !!e.jantar } }), { onConflict: 'colaborador_id,data' })),
      recarregar, `Ponto de ${dataBR(dia)} gravado para ${doDia.length} colaborador(es).`)
    setOcupado(false)
  }
  const fluxo = async (acao) => {
    let motivo = null
    if (acao === 'enviar' && hojeISO() < dados.fim && !antecipado) return avisar(`O período vai até ${dataBR(dados.fim)}: o ponto só é enviado depois do último dia, com todos os dias lançados.`, 'erro')
    if (acao === 'devolver') { const r = await perguntar('Devolver o ponto para correção', [{ k: 'motivo', label: 'Motivo', type: 'textarea', req: true }], { msg: 'O período volta a ficar aberto para o ADM corrigir. Se a folha já foi calculada, o cálculo é descartado.', ok: 'Devolver' }); if (!r) return; motivo = r.motivo }
    else if (!(await confirmar(acao === 'enviar' ? 'Depois de enviado, o ponto do período fica travado até o engenheiro aprovar ou devolver.' : 'O ponto aprovado segue para o DP calcular a folha.',
      { titulo: (acao === 'enviar' ? 'Enviar ponto de ' : 'Aprovar ponto de ') + mesBR(comp), ok: acao === 'enviar' ? 'Enviar para aprovação' : 'Aprovar ponto' }))) return
    tentar(() => q(sb.rpc('ponto_transicao', { p_obra: obra.id, p_comp: comp, p_acao: acao, p_motivo: motivo })), recarregar)
  }
  const resumo = dados.cols.map((c) => { const ds = dados.dias.filter((x) => x.colaborador_id === c.id); const ex = dados.extras.filter((x) => x.colaborador_id === c.id)
    return { c, ponto: ds.filter((x) => ['T', 'DT', 'B'].includes(x.tipo)).length, faltas: ds.filter((x) => x.tipo === 'F').length, h: soma(ds, (x) => x.horas_trab), not: soma(ds, (x) => x.h_noturnas),
      he50: soma(ds, (x) => x.he50), a50: soma(ds, (x) => x.he50_acima), he100: soma(ds, (x) => x.he100), a100: soma(ds, (x) => x.he100_acima), banco: soma(ds, (x) => x.banco_h),
      ad50: soma(ex.filter((x) => x.tipo === 'he50'), (x) => x.quantidade), ad100: soma(ex.filter((x) => x.tipo === 'he100'), (x) => x.quantidade), reemb: soma(ex.filter((x) => x.tipo === 'reembolso' && !/passag/i.test(x.subtipo || '')), (x) => x.valor), pass: soma(ex.filter((x) => x.tipo === 'reembolso' && /passag/i.test(x.subtipo || '')), (x) => x.valor),
      refe: soma(ds, (x) => (x.cafe ? 1 : 0) + (x.almoco ? 1 : 0) + (x.lanche ? 1 : 0) + (x.jantar ? 1 : 0)),
      semLanc: dias.filter((d) => d <= hojeISO() && ativoEm(c, d) && !reg(c, d)).length } })
  const pend = soma(resumo, (r) => r.semLanc)
  const optCol = dados.cols.map((c) => ({ v: c.id, l: `${c.chapa} · ${c.nome}` }))

  return (
    <>
      <section className="bloco">
        <div className="bloco-topo"><h3>Ponto de {mesBR(comp)} <Selo tom={ST[status][1]}>{ST[status][0]}</Selo></h3>
          <label className="linha">Folha de <input type="month" value={mes} onChange={(e) => e.target.value && setMes(e.target.value)} /></label>
          {aberto && lanca && <button data-grava onClick={() => fluxo('enviar')}>Enviar para aprovação</button>}
          {status === 'enviado' && eh('engenheiro', 'diretor') && <><button data-grava onClick={() => fluxo('aprovar')}>Aprovar ponto</button><button data-grava className="sec" onClick={() => fluxo('devolver')}>Devolver</button></>}
          {status === 'aprovado' && eh('dp', 'diretor') && <button data-grava className="sec" onClick={() => fluxo('devolver')}>Devolver à obra</button>}
        </div>
        <div className="cartoes">
          <div className="kpi"><span>Período de apuração</span><b>{dataBR(dados.ini).slice(0, 5)} a {dataBR(dados.fim).slice(0, 5)}</b></div>
          <div className="kpi"><span>Colaboradores</span><b>{dados.cols.length}</b></div>
          <div className={'kpi' + (pend ? ' destaque' : '')}><span>Dias sem lançamento</span><b>{pend}</b><small>até hoje</small></div>
          <div className={'kpi' + (soma(resumo, (r) => r.a50 + r.a100) ? ' destaque' : '')}><span>Horas acima do limite</span><b>{num(soma(resumo, (r) => r.a50 + r.a100))} h</b><small>limite de {num(dados.cfg.limite_he)} h por dia</small></div>
        </div>
        {dados.periodo?.motivo && aberto && <p className="aviso">Devolvido para correção: {dados.periodo.motivo}</p>}
      </section>

      <div className="abas">{[['dia', 'Lançar o dia'], ['mapa', 'Mapa do mês'], ['resumo', 'Resumo por colaborador'], ['acima', 'Horas acima do limite'], ['extras', 'Lançamentos complementares']].map(([id, l]) => <button key={id} className={aba === id ? 'ativo' : ''} onClick={() => setAba(id)}>{l}</button>)}</div>

      {aba === 'dia' && <section className="bloco">
        <div className="bloco-topo"><h3>Folha de ponto de {dataBR(dia)} ({DIAS[dow(dia)]}{folga(dia) && dow(dia) !== 0 ? ', feriado' : ''})</h3>
          <input type="date" value={dia} min={dados.ini} max={dados.fim} onChange={(e) => e.target.value && setDia(e.target.value)} aria-label="Dia" />
          <select value={equipe} onChange={(e) => setEquipe(e.target.value)} aria-label="Equipe"><option value="">Todas as equipes</option>{dados.equipes.map((x) => <option key={x.id} value={x.id}>{x.nome}</option>)}</select>
          <button className="sec" onClick={() => window.print()}>Imprimir folha</button><button className="sec" onClick={() => setBranco(true)}>Folha em branco</button>
          {aberto && lanca && <button data-grava disabled={ocupado || !doDia.length} onClick={salvarDia}>{ocupado ? 'Gravando…' : 'Gravar o dia'}</button>}</div>
        <p className="nota">Digite o que o apontador anotou. Com a saída e a volta do intervalo preenchidas, o intervalo é calculado; sem elas, vale o intervalo em minutos. Marque só a refeição que o colaborador recebeu (C café, A almoço, L lanche, J jantar). As horas extras, o que passa do limite e as horas noturnas (das {hm(dados.cfg.noturno_ini)} às {hm(dados.cfg.noturno_fim)}{dados.cfg.noturno_prorroga !== 'nao' ? ', mais a prorrogação depois desse horário' : ''}) são calculados ao gravar.</p>
        <div className="rolagem"><table>
          <thead><tr><th>Chapa</th><th>Colaborador</th><th>Tipo do dia</th><th>Entrada</th><th>Saída p/ intervalo</th><th>Volta</th><th>Saída</th><th>Intervalo (min)</th><th>C</th><th>A</th><th>L</th><th>J</th><th className="dir">Trabalhadas</th><th className="dir">Noturnas</th><th className="dir">Extras</th><th className="dir">Acima do limite</th></tr></thead>
          <tbody>{doDia.map((c) => { const e = ed[c.id]; if (!e) return null; const r = reg(c, dia); const trab = ['T', 'DT'].includes(e.tipo); const tr = !(aberto && lanca)
            return <tr key={c.id} className={r && (r.he50_acima || r.he100_acima) ? 'acima' : ''}><td style={{ whiteSpace: 'nowrap' }}>{c.chapa}</td><td style={{ whiteSpace: 'nowrap' }}>{c.nome}{c.transferido && <> <Selo tom="azul">transferido em {dataBR(c.transferido)}</Selo></>}{!e.salvo && <> <Selo tom="alerta">não gravado</Selo></>}</td>
              <td><select data-edita disabled={tr} value={e.tipo} onChange={(x) => set(c.id, 'tipo', x.target.value)} aria-label={'Tipo ' + c.nome}>{Object.entries(TIPOS).filter(([k]) => folga(dia) || dow(dia) === 6 || k !== 'D' || e1236(c) || e.tipo === 'D').map(([k, l]) => <option key={k} value={k}>{k} · {l}</option>)}</select></td>
              <td><input data-edita type="time" disabled={tr || !trab} value={trab ? e.entrada : ''} onChange={(x) => set(c.id, 'entrada', x.target.value)} aria-label={'Entrada ' + c.nome} /></td>
              <td><input data-edita type="time" disabled={tr || !trab} value={trab ? e.int_saida || '' : ''} onChange={(x) => set(c.id, 'int_saida', x.target.value)} aria-label={'Saída para o intervalo ' + c.nome} /></td>
              <td><input data-edita type="time" disabled={tr || !trab} value={trab ? e.int_volta || '' : ''} onChange={(x) => set(c.id, 'int_volta', x.target.value)} aria-label={'Volta do intervalo ' + c.nome} /></td>
              <td><input data-edita type="time" disabled={tr || !trab} value={trab ? e.saida : ''} onChange={(x) => set(c.id, 'saida', x.target.value)} aria-label={'Saída ' + c.nome} /></td>
              <td><input data-edita type="number" min="0" style={{ width: 80 }} disabled={tr || !trab || !!(e.int_saida && e.int_volta)} title={e.int_saida && e.int_volta ? 'Calculado pelas marcações do intervalo' : undefined} value={e.intervalo_min} onChange={(x) => set(c.id, 'intervalo_min', x.target.value)} aria-label={'Intervalo ' + c.nome} /></td>
              {['cafe', 'almoco', 'lanche', 'jantar'].map((k) => <td key={k}><input data-edita type="checkbox" disabled={tr} checked={!!e[k]} onChange={(x) => set(c.id, k, x.target.checked)} aria-label={k + ' ' + c.nome} /></td>)}
              <td className="dir">{r ? num(r.horas_trab) + ' h' : '—'}</td><td className="dir">{r && Number(r.h_noturnas) ? <>{num(r.h_noturnas)} h{Number(r.h_not_prorr) > 0 && <><br /><small className="nota">{num(r.h_not_prorr)} h de prorrogação</small></>}</> : '—'}</td>
              <td className="dir">{r && (r.he50 || r.he100) ? `${num(r.he50 + r.he100)} h a ${r.he100 ? '100' : '50'}%` : '—'}</td>
              <td className="dir">{r && (r.he50_acima || r.he100_acima) ? <Selo tom="ruim">{num(r.he50_acima + r.he100_acima)} h</Selo> : '—'}</td></tr> })}
            {!doDia.length && <tr><td colSpan="16" className="vazio">Nenhum colaborador ativo nesta data{equipe ? ' nesta equipe' : ''}.</td></tr>}</tbody>
        </table></div>
      </section>}

      {branco && <Modal titulo={'Folha de ponto · ' + dataBR(dia)} onClose={() => setBranco(false)} largo>
        {(equipe ? dados.equipes.filter((x) => x.id === equipe) : [...dados.equipes.filter((x) => doDia.some((c) => c.equipe_id === x.id)), ...(doDia.some((c) => !c.equipe_id) ? [{ id: null, nome: 'Sem equipe' }] : [])]).map((eq) => <div key={eq.id || 'sem'} className="folha-ponto">
          <table><tbody><tr><td><b>{doDia.find((c) => (c.equipe_id || null) === eq.id)?.empresa || 'DAS Engenharia'}</b><br />{obra.codigo} · {obra.nome}</td><td><b>Folha de ponto diária</b><br />{dataBR(dia)} ({DIAS[dow(dia)]})<br />Mês de referência: {mesBR(comp)}</td>
            <td><b>Equipe:</b> {eq.nome}<br /><b>Encarregado:</b> {eq.encarregado || '____________'}</td><td><b>Produtividade (início e fim do trabalho produtivo):</b> ____ às ____{eq.prod_ini ? ` (previsto ${hm(eq.prod_ini)} às ${hm(eq.prod_fim)})` : ''}<br /><b>Serviço:</b> {eq.servico || '________'}</td></tr></tbody></table>
          <table><thead><tr><th rowSpan="2">Chapa</th><th rowSpan="2">Colaborador</th><th rowSpan="2">Função</th><th colSpan="2">Manhã</th><th colSpan="2">Tarde</th><th colSpan="4">Refeições</th><th rowSpan="2">Tipo do dia</th><th rowSpan="2" style={{ minWidth: 190 }}>Assinatura</th></tr>
            <tr><th>Entrada</th><th>Saída</th><th>Entrada</th><th>Saída</th><th>C</th><th>A</th><th>L</th><th>J</th></tr></thead>
            <tbody>{doDia.filter((c) => (c.equipe_id || null) === eq.id).map((c) => <tr key={c.id}><td>{c.chapa}</td><td style={{ whiteSpace: 'nowrap' }}>{c.nome}</td><td>{c.funcoes?.nome || ''}</td>{Array.from({ length: 10 }, (_, i) => <td key={i} style={{ height: 30 }} />)}</tr>)}</tbody></table>
          <p className="nota">Tipos: {Object.entries(TIPOS).map(([k, l]) => `${k} ${l}`).join(' · ')}</p>
          <div className="assinaturas"><span>Apontador</span><span>Encarregado</span><span>Administrativo</span></div></div>)}
        <div className="form-acoes"><button className="sec" onClick={() => setBranco(false)}>Fechar</button><button onClick={() => window.print()}>Imprimir</button></div>
      </Modal>}
      {aba === 'acima' && <Acima obra={obra} ini={dados.ini} fim={dados.fim} cfg={dados.cfg} comp={comp} define={eh('dp', 'diretor')} />}

      {aba === 'dia' && <EquipeDia obra={obra} dia={dia} equipes={(equipe ? dados.equipes.filter((x) => x.id === equipe) : dados.equipes).filter((x) => x.ativo !== false)} edita={eh('adm', 'dp', 'diretor', 'engenheiro')} />}
      {aba === 'dia' && <FolhasPapel obra={obra} dia={dia} equipe={equipe} equipes={dados.equipes} envia={eh('adm', 'dp', 'diretor')} confere={eh('dp', 'engenheiro', 'diretor')} />}

      {aba === 'mapa' && <section className="bloco"><div className="bloco-topo"><h3>Mapa de apontamentos</h3></div>
        <p className="nota">Uma coluna por dia do período, com o tipo de dia. Em vermelho, dia já passado sem lançamento. Clique numa célula para abrir o dia.</p>
        <div className="rolagem"><table className="mapa">
          <thead><tr><th>Colaborador</th>{dias.map((d) => <th key={d} className={folga(d) ? 'folga' : ''} title={dataBR(d)}>{d.slice(8)}<br /><small>{DIAS[dow(d)][0].toUpperCase()}</small></th>)}</tr></thead>
          <tbody>{dados.cols.map((c) => <tr key={c.id}><td>{c.chapa} · {c.nome}</td>{dias.map((d) => { const r = reg(c, d); const fora = !ativoEm(c, d)
            return <td key={d} className={'cel ' + (fora ? 'fora' : r ? (r.he50_acima || r.he100_acima ? 'acima' : r.tipo === 'F' ? 'falta' : folga(d) ? 'folga' : '') : d <= hojeISO() ? 'vazio-dia' : 'futuro')}
              onClick={() => { if (!fora) { setDia(d); setAba('dia') } }} title={r ? TIPOS[r.tipo] + (r.horas_trab ? ` · ${num(r.horas_trab)} h` : '') : fora ? 'Fora do contrato' : 'Sem lançamento'}>{fora ? '' : r ? r.tipo : d <= hojeISO() ? '!' : ''}</td> })}</tr>)}</tbody>
        </table></div></section>}

      {aba === 'resumo' && <section className="bloco"><div className="bloco-topo"><h3>Resumo que o engenheiro aprova</h3></div>
        <div className="rolagem"><table>
          <thead><tr><th>Chapa</th><th>Colaborador</th><th>Função</th><th className="dir">Dias de ponto</th><th className="dir">Faltas</th><th className="dir">Horas</th><th className="dir">Noturnas</th><th className="dir">Total 50%</th><th className="dir">Dentro do limite</th><th className="dir">Acima do limite 50%</th>
            <th className="dir">Total 100%</th><th className="dir">100% dentro do limite</th><th className="dir">Acima do limite 100%</th><th className="dir">Adicional 50%</th><th className="dir">Adicional 100%</th><th className="dir">Passagens</th><th className="dir">Outros reembolsos</th><th className="dir">Refeições</th><th className="dir">Banco</th></tr></thead>
          <tbody>{resumo.map((r) => <tr key={r.c.id}><td>{r.c.chapa}</td><td>{r.c.nome}{r.semLanc > 0 && <> <Selo tom="ruim">{r.semLanc} dia(s) sem lançamento</Selo></>}</td><td>{r.c.funcoes?.nome || ''}</td><td className="dir">{r.ponto}</td><td className="dir">{r.faltas || ''}</td><td className="dir">{num(r.h)}</td><td className="dir">{r.not ? num(r.not) : ''}</td>
            <td className="dir">{num(r.he50)}</td><td className="dir">{num(r.he50 - r.a50)}</td><td className="dir">{r.a50 ? <Selo tom="ruim">{num(r.a50)}</Selo> : '0'}</td>
            <td className="dir">{num(r.he100)}</td><td className="dir">{num(r.he100 - r.a100)}</td><td className="dir">{r.a100 ? <Selo tom="ruim">{num(r.a100)}</Selo> : '0'}</td><td className="dir">{num(r.ad50)}</td><td className="dir">{num(r.ad100)}</td><td className="dir">{r.pass ? brl(r.pass) : '—'}</td><td className="dir">{r.reemb ? brl(r.reemb) : '—'}</td><td className="dir">{r.refe}</td><td className="dir">{r.banco ? num(r.banco) + ' h' : ''}</td></tr>)}
            <tr className="total"><td colSpan="5">Total</td><td className="dir">{num(soma(resumo, (r) => r.h))}</td><td className="dir">{num(soma(resumo, (r) => r.not))}</td><td className="dir">{num(soma(resumo, (r) => r.he50))}</td><td className="dir">{num(soma(resumo, (r) => r.he50 - r.a50))}</td><td className="dir">{num(soma(resumo, (r) => r.a50))}</td>
              <td className="dir">{num(soma(resumo, (r) => r.he100))}</td><td className="dir">{num(soma(resumo, (r) => r.he100 - r.a100))}</td><td className="dir">{num(soma(resumo, (r) => r.a100))}</td><td className="dir">{num(soma(resumo, (r) => r.ad50))}</td><td className="dir">{num(soma(resumo, (r) => r.ad100))}</td><td className="dir">{brl(soma(resumo, (r) => r.pass))}</td><td className="dir">{brl(soma(resumo, (r) => r.reemb))}</td><td className="dir">{soma(resumo, (r) => r.refe)}</td><td /></tr></tbody>
        </table></div>
        <p className="nota">{dados.cfg.desconta_dsr !== false && soma(resumo, (r) => r.faltas) > 0 ? 'Cada semana com falta sem justificativa (F) tira também o descanso remunerado daquela semana na folha. ' : ''}Horas acima do limite são pagas na folha como hora extra (padrão), com reflexo em DSR. As horas noturnas recebem o adicional de {num(dados.cfg.noturno_pct)}% configurado para a obra. Qualquer outra classificação deve ser validada com o jurídico e a contabilidade.</p></section>}

      {aba === 'resumo' && <section className="bloco"><div className="bloco-topo"><h3>Resumo por equipe e por função</h3></div>
        <div className="rolagem"><table><thead><tr><th>Grupo</th><th className="dir">Colaboradores</th><th className="dir">Horas</th><th className="dir">Extras 50%</th><th className="dir">Extras 100%</th><th className="dir">100% dentro do limite</th><th className="dir">Acima do limite</th><th className="dir">Faltas</th><th className="dir">Refeições</th><th className="dir">Reembolsos</th></tr></thead>
          <tbody>{[['Equipe', (r) => dados.equipes.find((x) => x.id === r.c.equipe_id)?.nome || 'Sem equipe'], ['Função', (r) => r.c.funcoes?.nome || 'Sem função']].flatMap(([rot, f]) => [...new Set(resumo.map(f))].sort().map((g) => { const rs = resumo.filter((r) => f(r) === g)
            return <tr key={rot + g}><td><small className="nota">{rot}</small> {g}</td><td className="dir">{rs.length}</td><td className="dir">{num(soma(rs, (r) => r.h))}</td><td className="dir">{num(soma(rs, (r) => r.he50))}</td><td className="dir">{num(soma(rs, (r) => r.he100))}</td>
              <td className="dir">{num(soma(rs, (r) => r.he100 - r.a100))}</td><td className="dir">{num(soma(rs, (r) => r.a50 + r.a100))}</td><td className="dir">{soma(rs, (r) => r.faltas) || ''}</td><td className="dir">{soma(rs, (r) => r.refe)}</td><td className="dir">{brl(soma(rs, (r) => r.reemb))}</td></tr> }))}</tbody></table></div>
      </section>}

      {aba === 'extras' && <p className="nota">Lançamentos com o detalhe “DGP” vêm do DGP aprovado, e os de adiantamento salarial vêm do título pago ao colaborador: aparecem aqui para conferência e não podem ser alterados nem excluídos nesta tela.</p>}
      {aba === 'extras' && <Crud key={comp + status} table="ponto_extras" titulo="Horas adicionais, reembolsos, gratificações e descontos" filter={{ obra_id: obra.id, competencia: comp }} order="id" podeEditar={aberto && lanca} aoMudar={recarregar}
        travada={(r) => (r.subtipo === 'DGP' ? 'Gerado pelo DGP aprovado.' : r.subtipo === 'Adiantamento' && /^Adiantamento salarial pago em .* · título /.test(r.memoria || '') ? 'Gerado pelo adiantamento salarial pago.' : null)}
        antesSalvar={(r) => { if (['he50', 'he100'].includes(r.tipo)) r.valor = null; else r.quantidade = null; return r }} cols={[
          { k: 'colaborador_id', label: 'Colaborador', type: 'select', req: true, options: optCol },
          { k: 'tipo', label: 'Tipo', type: 'select', req: true, def: 'he50', options: [['he50', 'Horas adicionais a 50%'], ['he100', 'Horas adicionais a 100%'], ['reembolso', 'Reembolso de passagem / alimentação'], ['gratificacao', 'Gratificação ou prêmio'], ['desconto', 'Desconto']].map(([v, l]) => ({ v, l })) },
          { k: 'subtipo', label: 'Detalhe', lista: ['Passagem', 'Alimentação', 'Vale', 'Pensão alimentícia', 'Adiantamento', 'Produção', 'Função', 'Outro'], dica: 'Reembolso: passagem ou alimentação. Desconto: vale, pensão ou adiantamento. Gratificação: produção ou função.' },
          { k: 'quantidade', label: 'Horas', type: 'number', dica: 'Só para horas adicionais.' }, { k: 'valor', label: 'Valor (R$)', type: 'money', dica: 'Para reembolso, gratificação ou desconto.' },
          { k: 'memoria', label: 'Memória de cálculo', type: 'textarea', req: true }, { k: 'lancado_por', label: 'Lançado por', ro: true }]} />}
    </>
  )
}

// painel de alertas: quem passou do limite diário de hora extra no período, em quantas semanas, e quem reincidiu
function Acima({ obra, ini, fim, cfg, comp, define }) {
  const { dados: trat, recarregar: recTrat } = useDados(() => q(sb.from('ponto_acima').select('*').eq('obra_id', obra.id).eq('competencia', comp).maybeSingle()), [obra.id, comp])
  const definir = async () => { const r = await perguntar('Horas acima do limite em ' + mesBR(comp), [{ k: 't', label: 'Tratamento na folha deste período', req: true, def: trat?.tratamento || 'pagar', options: [{ v: 'pagar', l: 'Pagar como hora extra (padrão)' }, { v: 'banco', l: 'Levar ao banco de horas (não pagar neste mês)' }, { v: 'premiacao', l: 'Pagar como premiação (sem reflexo em DSR)' }, { v: 'gratificacao', l: 'Pagar como gratificação (sem reflexo em DSR)' }] },
    { k: 'm', label: 'Motivo (acordo, convenção, decisão)', type: 'textarea', req: true, def: trat?.motivo || '' }], { msg: 'Vale para todos os colaboradores da obra neste período. Depois de mudar, recalcule a folha.', ok: 'Definir' }); if (!r) return
    tentar(() => q(sb.rpc('ponto_acima_definir', { p_obra: obra.id, p_comp: comp, p_tratamento: r.t, p_motivo: r.m })), recTrat, 'Tratamento definido. Recalcule a folha do período.') }
  const [de, setDe] = useState(ini); const [ate, setAte] = useState(fim)
  useEffect(() => { setDe(ini); setAte(fim) }, [ini, fim])
  const { dados, erro } = useDados(() => q(sb.rpc('he_acima_painel', { p_obra: obra.id, p_ini: de, p_fim: ate })), [obra.id, de, ate])
  return (<section className="bloco"><div className="bloco-topo"><h3>Horas acima do limite</h3>
    <button className="link" onClick={() => { setDe(hojeISO()); setAte(hojeISO()) }}>Hoje</button><button className="link" onClick={() => { const d = new Date(hojeISO() + 'T12:00:00'); d.setDate(d.getDate() - ((d.getDay() + 6) % 7)); setDe(d.toISOString().slice(0, 10)); setAte(hojeISO()) }}>Esta semana</button><button className="link" onClick={() => { setDe(ini); setAte(fim) }}>Período do ponto</button>
    <label className="linha">De <input type="date" value={de} onChange={(e) => e.target.value && setDe(e.target.value)} aria-label="Início do período" /></label>
    <label className="linha">até <input type="date" value={ate} onChange={(e) => e.target.value && setAte(e.target.value)} aria-label="Fim do período" /></label></div>
    <p className="nota">Limites da obra: {num(cfg.limite_he)} h por dia útil, {num(cfg.limite_he_sabado ?? cfg.limite_he)} h no sábado{cfg.limite_he_folga != null ? ` e ${num(cfg.limite_he_folga)} h em domingo e feriado` : ''}{cfg.limite_he_dt != null ? `; ${num(cfg.limite_he_dt)} h em folga trabalhada` : ''}.
      As horas acima do limite continuam registradas e pagas; o painel mostra onde está o excesso para a obra agir. “Reincidente” = excesso em duas ou mais semanas do período.</p>
    <p className={trat?.tratamento === 'banco' ? 'aviso' : 'nota'}>Na folha de {mesBR(comp)}: <b>{trat?.tratamento === 'banco' ? 'horas acima do limite vão para o banco de horas (não são pagas neste mês)' : ['premiacao', 'gratificacao'].includes(trat?.tratamento) ? `horas acima do limite são pagas como ${trat.tratamento === 'premiacao' ? 'premiação' : 'gratificação'}, pelo mesmo valor, fora das horas extras (sem DSR); valide a classificação com o jurídico e a contabilidade` : 'horas acima do limite são pagas como hora extra'}</b>{trat ? ` · ${trat.motivo} · ${trat.por}` : ' (padrão)'}.
      {define && <> <button data-grava className="link" onClick={definir}>Mudar o tratamento</button></>}</p>
    <Erro msg={erro} />{!dados && !erro && <Carregando />}
    {dados && <div className="rolagem"><table><thead><tr><th>Chapa</th><th>Colaborador</th><th>Equipe</th><th className="dir">Dias acima</th><th className="dir">Horas acima</th><th className="dir">Maior excesso num dia</th><th className="dir">Semanas</th><th>Alerta</th></tr></thead>
      <tbody>{dados.map((r) => <tr key={r.colaborador_id} className={r.reincidente ? 'acima' : ''}><td>{r.chapa}</td><td>{r.nome}</td><td>{r.equipe || '—'}</td><td className="dir">{r.dias}</td><td className="dir"><b>{num(r.horas)} h</b></td>
        <td className="dir">{num(r.maior_dia)} h</td><td className="dir">{r.semanas}</td><td>{r.reincidente ? <Selo tom="ruim">Reincidente</Selo> : <Selo tom="alerta">Pontual</Selo>}</td></tr>)}
        {!dados.length && <tr><td colSpan="8" className="vazio">Ninguém passou do limite neste período.</td></tr>}</tbody>
      {dados.length > 0 && <tfoot><tr><td colSpan="3">Total</td><td className="dir">{soma(dados, (r) => r.dias)}</td><td className="dir">{num(soma(dados, (r) => r.horas))} h</td><td colSpan="3" /></tr></tfoot>}</table></div>}
    {dados && dados.length > 0 && (() => { const g = {}; for (const r of dados) { const k = r.equipe || 'Sem equipe'; const x = (g[k] ||= { p: 0, d: 0, h: 0, re: 0 }); x.p++; x.d += Number(r.dias); x.h += Number(r.horas); if (r.reincidente) x.re++ }
      return <><h4 style={{ margin: '16px 0 6px' }}>Por equipe, de {dataBR(de)} a {dataBR(ate)}</h4>
        <table><thead><tr><th>Equipe</th><th className="dir">Pessoas acima do limite</th><th className="dir">Dias acima</th><th className="dir">Horas acima</th><th className="dir">Reincidentes</th></tr></thead>
          <tbody>{Object.entries(g).sort((a, b) => b[1].h - a[1].h).map(([k, x]) => <tr key={k} className={x.re ? 'acima' : ''}><td>{k}</td><td className="dir">{x.p}</td><td className="dir">{x.d}</td><td className="dir"><b>{num(x.h)} h</b></td><td className="dir">{x.re || ''}</td></tr>)}</tbody></table></> })()}
    <AcimaMensal obra={obra} ano={Number(String(comp).slice(0, 4))} />
    <BancoHoras obra={obra} chave={trat?.tratamento} />
  </section>)
}

// foto da folha de ponto em papel do dia, guardada junto do lançamento e conferida pelo DP ou pelo engenheiro
// horas extras e horas acima do limite por equipe, mês a mês, ao lado da produção da frente
function AcimaMensal({ obra, ano }) {
  const { regra } = useApp(); const lim = Number(regra ? regra('he_prod_limite', null) : null) || null   // alerta de hora extra por unidade produzida (regra da empresa)
  const { dados, erro } = useDados(() => q(sb.rpc('he_acima_mensal', { p_obras: [obra.id], p_ano: ano })), [obra.id, ano])
  if (erro) return <Erro msg={erro} />
  if (!dados || !dados.length) return null
  return (<><h4 style={{ margin: '16px 0 6px' }}>Por equipe, mês a mês, em {ano}</h4>
    <div className="rolagem"><table><thead><tr><th>Mês</th><th>Equipe</th><th className="dir">Pessoas</th><th className="dir">Pessoas acima do limite</th><th className="dir">Horas extras</th><th className="dir">Horas acima do limite</th><th className="dir">Produção da frente</th><th className="dir">Hora extra por unidade</th></tr></thead>
      <tbody>{dados.map((r, i) => <tr key={i} className={(Number(r.horas_acima) > 0 && !Number(r.producao)) || (lim && Number(r.producao) && r.horas_extras / r.producao > lim) ? 'acima' : ''}><td>{mesBR(`${ano}-${String(r.mes).padStart(2, '0')}-01`)}</td><td>{r.equipe}</td><td className="dir">{r.pessoas}</td><td className="dir">{r.pessoas_acima || ''}</td>
        <td className="dir">{num(r.horas_extras)} h</td><td className="dir">{Number(r.horas_acima) ? <b>{num(r.horas_acima)} h</b> : '0'}</td><td className="dir">{Number(r.producao) ? `${num(r.producao)} ${r.unidades || ''}` : '—'}</td><td className="dir">{Number(r.producao) ? <>{num(r.horas_extras / r.producao, 3)} h{lim && r.horas_extras / r.producao > lim ? <> <Selo tom="ruim">acima de {num(lim, 3)}</Selo></> : ''}</> : '—'}</td></tr>)}</tbody></table></div>
    <p className="nota">A produção é a lançada com a frente igual ao nome da equipe. Em destaque: equipe com horas acima do limite e sem produção lançada no mês{lim ? `, ou com mais de ${num(lim, 3)} h extras por unidade produzida (limite definido em “Regras da empresa”)` : ''}. Hora extra por unidade = horas extras da equipe ÷ produção da frente no mês.</p>
    <AcimaColab obra={obra} ano={ano} /></>)
}

// horas acima do limite por colaborador, mês a mês, com a produção da equipe ao lado
function AcimaColab({ obra, ano }) {
  const { dados, erro } = useDados(() => q(sb.rpc('he_acima_colab_mensal', { p_obras: [obra.id], p_ano: ano })).catch((x) => { if (/schema cache|he_acima_colab_mensal/i.test(x.message)) return []; throw x }), [obra.id, ano])
  if (erro) return <Erro msg={erro} />
  if (!dados || !dados.length) return null
  return (<><h4 style={{ margin: '16px 0 6px' }}>Por colaborador, mês a mês, em {ano}</h4>
    <div className="rolagem" style={{ maxHeight: 420 }}><table><thead><tr><th>Mês</th><th>Equipe</th><th>Chapa</th><th>Colaborador</th><th className="dir">Dias acima</th><th className="dir">Horas extras</th><th className="dir">Horas acima do limite</th><th className="dir">Produção da frente</th></tr></thead>
      <tbody>{dados.map((r, i) => <tr key={i}><td>{mesBR(`${ano}-${String(r.mes).padStart(2, '0')}-01`)}</td><td>{r.equipe}</td><td>{r.chapa}</td><td>{r.nome}</td><td className="dir">{r.dias_acima}</td><td className="dir">{num(r.horas_extras)} h</td><td className="dir"><b>{num(r.horas_acima)} h</b></td>
        <td className="dir">{Number(r.producao) ? `${num(r.producao)} ${r.unidades || ''}` : '—'}</td></tr>)}</tbody></table></div></>)
}

// produtividade da equipe no dia (início e fim do trabalho produtivo, como na folha de ponto) e motivo de não produzir
function EquipeDia({ obra, dia, equipes, edita }) {
  const { dados, erro, recarregar } = useDados(() => q(sb.from('equipe_dia').select('*').eq('obra_id', obra.id).eq('data', dia)), [obra.id, dia])
  if (!equipes.length) return null
  const reg = (e) => (dados || []).find((x) => x.equipe_id === e.id) || {}
  const gravar = (e, campo, v) => tentar(() => q(sb.from('equipe_dia').upsert({ obra_id: obra.id, equipe_id: e.id, data: dia, prod_ini: reg(e).prod_ini || null, prod_fim: reg(e).prod_fim || null, motivo_sem_producao: reg(e).motivo_sem_producao || null, [campo]: v || null })), recarregar)
  return (<section className="bloco"><div className="bloco-topo"><h3>Produtividade das equipes em {dataBR(dia)}</h3></div>
    <Erro msg={erro} />
    <table><thead><tr><th>Equipe</th><th>Início do trabalho produtivo</th><th>Fim</th><th>Motivo de não produzir (usina parada, chuva, domingo…)</th></tr></thead>
      <tbody>{equipes.map((e) => { const r = reg(e); return <tr key={e.id}><td>{e.nome}</td>
        {['prod_ini', 'prod_fim'].map((k) => <td key={k}>{edita ? <input data-edita type="time" defaultValue={(r[k] || '').slice(0, 5)} key={e.id + k + (r[k] || '')} onBlur={(ev) => ev.target.value !== (r[k] || '').slice(0, 5) && gravar(e, k, ev.target.value)} aria-label={`${k === 'prod_ini' ? 'Início' : 'Fim'} ${e.nome}`} /> : (r[k] || '—').slice(0, 5)}</td>)}
        <td>{edita ? <input data-edita style={{ width: '100%' }} defaultValue={r.motivo_sem_producao || ''} key={e.id + 'm' + (r.motivo_sem_producao || '')} onBlur={(ev) => ev.target.value !== (r.motivo_sem_producao || '') && gravar(e, 'motivo_sem_producao', ev.target.value)} aria-label={'Motivo ' + e.nome} /> : r.motivo_sem_producao || '—'}</td></tr> })}</tbody></table>
    <p className="nota">Como vem na folha de ponto preenchida pelo apontador. Aparece no relatório de produção × horas extras, ao lado da produção do dia.</p></section>)
}

function FolhasPapel({ obra, dia, equipe, equipes, envia, confere }) {
  const { dados, erro, recarregar } = useDados(() => q(sb.from('ponto_folhas').select('*').eq('obra_id', obra.id).eq('data', dia).order('enviado_em')), [obra.id, dia])
  const subir = (arq) => arq && tentar(async () => { const p = `${obra.id}/ponto/${dia}/${Date.now()}-${arq.name.replace(/[^\w.\-]/g, '_')}`
    const { error } = await sb.storage.from('pessoal').upload(p, arq); if (error) throw new Error(error.message)
    await q(sb.from('ponto_folhas').insert({ obra_id: obra.id, data: dia, equipe_id: equipe || null, path: p })) }, recarregar, 'Folha em papel anexada.')
  const abrir = (f) => tentar(async () => { const { data, error } = await sb.storage.from('pessoal').createSignedUrl(f.path, 300); if (error) throw new Error(error.message); window.open(data.signedUrl, '_blank', 'noopener') })
  const conferir = async (f) => { const r = await perguntar('Conferir a folha em papel', [{ k: 'div', label: 'Divergência encontrada (em branco = confere com o digitado)', type: 'textarea' }], { msg: 'Compare a foto com o que foi digitado no dia. Havendo divergência, a obra é avisada.', ok: 'Registrar conferência' })
    if (r) tentar(() => q(sb.rpc('ponto_folha_conferir', { p_id: f.id, p_divergencia: r.div || null })), recarregar, 'Conferência registrada.') }
  return (<section className="bloco"><div className="bloco-topo"><h3>Folha em papel de {dataBR(dia)}</h3>
    {envia && <label data-grava className="botao sec">Anexar foto da folha<input type="file" accept=".pdf,image/*" hidden onChange={(e) => { subir(e.target.files[0]); e.target.value = '' }} aria-label="Foto da folha de ponto" /></label>}</div>
    <Erro msg={erro} />
    <table><thead><tr><th>Equipe</th><th>Enviada por</th><th>Conferência</th><th /></tr></thead>
      <tbody>{(dados || []).map((f) => <tr key={f.id}><td>{equipes.find((e) => e.id === f.equipe_id)?.nome || 'Todas'}</td><td>{f.enviado_por}</td>
        <td>{f.conferido_em ? <>{f.divergencia ? <Selo tom="ruim">divergência</Selo> : <Selo tom="ok">confere</Selo>} <small className="nota">{f.conferido_por}</small>{f.divergencia && <><br /><small className="nota">{f.divergencia}</small></>}</> : <Selo tom="alerta">aguardando conferência</Selo>}</td>
        <td className="acoes"><button className="link" onClick={() => abrir(f)}>Abrir</button>{confere && <button data-grava className="link" onClick={() => conferir(f)}>{f.conferido_em ? 'Conferir de novo' : 'Conferir'}</button>}</td></tr>)}
        {dados && !dados.length && <tr><td colSpan="4" className="vazio">Nenhuma folha em papel anexada neste dia.</td></tr>}</tbody></table>
  </section>)
}

// saldo acumulado do banco de horas de cada colaborador da obra
function BancoHoras({ obra, chave }) {
  const { dados, erro } = useDados(() => q(sb.rpc('banco_horas', { p_obra: obra.id })), [obra.id, chave])
  if (erro) return <Erro msg={erro} />
  if (!dados || !dados.length) return null
  return (<><h4 style={{ marginTop: 18 }}>Banco de horas: saldo acumulado</h4>
    <div className="rolagem"><table><thead><tr><th>Chapa</th><th>Colaborador</th><th>Equipe</th><th className="dir">Crédito</th><th className="dir">Folgas compensadas</th><th className="dir">Saldo</th><th>Último crédito</th><th>Última folga</th></tr></thead>
      <tbody>{dados.map((r) => <tr key={r.colaborador_id}><td>{r.chapa}</td><td>{r.nome}</td><td>{r.equipe || '—'}</td><td className="dir">{num(r.credito)} h</td><td className="dir">{Number(r.debito) ? num(r.debito) + ' h' : ''}</td>
        <td className={'dir ' + (r.saldo < 0 ? 'neg' : '')}><b>{num(r.saldo)} h</b></td><td>{dataBR(r.ultimo_credito)}</td><td>{dataBR(r.ultima_folga)}</td></tr>)}
        <tr className="total"><td colSpan="3">Total</td><td className="dir">{num(soma(dados, (r) => r.credito))} h</td><td className="dir">{num(soma(dados, (r) => r.debito))} h</td><td className="dir">{num(soma(dados, (r) => r.saldo))} h</td><td colSpan="2" /></tr></tbody></table></div>
    <p className="nota">Crédito: horas acima do limite dos períodos definidos como banco de horas. Débito: folgas lançadas no ponto como “B · Banco de folga”, pela carga do dia. Saldo negativo significa folga tirada sem horas no banco. O sistema mostra o saldo, mas não controla o prazo de compensação do acordo nem paga o saldo na rescisão.</p></>)
}
