import { useEffect, useRef, useState } from 'react'
import { sb, q, todos } from '../lib/sb'
import { Crud } from '../lib/Crud'
import { useDados, Erro, Modal, Carregando, Selo, brl, num, dataHora, dataBR, tentar, avisar, confirmar, perguntar } from '../lib/util'
import { useApp } from '../App'
import { pedirMotivo, excluirMotivo } from '../lib/Crud'

const TIPO = { entrada: 'Entrada na obra', saida: 'Saída da obra', diario: 'Diário' }
const TANQUE = ['vazio', '1/4', '1/2', '3/4', 'cheio']
const FOTOS = [['frente', 'Frente'], ['traseira', 'Traseira'], ['lateral_esq', 'Lateral esquerda'], ['lateral_dir', 'Lateral direita'], ['painel', 'Painel com horímetro'], ['pneus', 'Pneus'], ['tanque', 'Marcador do tanque'], ['avaria', 'Avaria (uma por avaria)']]
const OBRIG = ['frente', 'traseira', 'lateral_esq', 'lateral_dir', 'painel', 'pneus', 'tanque']
const VAL = { nao_enviado: ['Falta enviar ao dono para validação', 'alerta'], pendente: ['Aguardando validação do dono', 'alerta'], validado: ['Validado pelo dono', 'ok'], contestado: ['Contestado pelo dono', 'ruim'], sem_resposta: ['Validado por falta de resposta', ''] }
// o prazo de resposta do dono só corre depois de um envio registrado (link copiado, e-mail aberto ou e-mail automático)
export const situacaoVal = (c, prazo) => (c.validacao !== 'pendente' ? c.validacao : !c.link_enviado_em ? 'nao_enviado' : c.enviado_em && (Date.now() - new Date(c.enviado_em)) / 864e5 > prazo ? 'sem_resposta' : 'pendente')
export const linkValidacao = (c) => `${location.origin}${location.pathname}#validar/${c.token}`
const abrirFoto = (path) => tentar(async () => { const { data, error } = await sb.storage.from('equip').createSignedUrl(path, 300); if (error) throw new Error(error.message); window.open(data.signedUrl, '_blank', 'noopener') })

function Assinatura({ onPronto }) {
  const ref = useRef(null); const des = useRef(false)
  const pos = (e) => { const r = ref.current.getBoundingClientRect(); return [e.clientX - r.left, e.clientY - r.top] }
  const ini = (e) => { des.current = true; const g = ref.current.getContext('2d'); g.lineWidth = 2; g.lineCap = 'round'; g.beginPath(); g.moveTo(...pos(e)); ref.current.setPointerCapture(e.pointerId) }
  const mov = (e) => { if (!des.current) return; const g = ref.current.getContext('2d'); g.lineTo(...pos(e)); g.stroke(); onPronto(ref.current) }
  return <div className="assinatura"><canvas ref={ref} width={340} height={110} onPointerDown={ini} onPointerMove={mov} onPointerUp={() => (des.current = false)} aria-label="Assinatura na tela" />
    <button data-grava type="button" className="link" onClick={() => { ref.current.getContext('2d').clearRect(0, 0, 340, 110); onPronto(null) }}>Limpar</button></div>
}

function Ficha({ id, equips, onClose }) {
  const { obra, eh } = useApp()
  // equipamento próprio: o checklist vai para o responsável de equipamentos da sede
  const { dados: sede } = useDados(() => sb.from('empresa').select('email_equipamentos').limit(1).maybeSingle().then((r) => r.data || {}), [])
  const pode = eh('adm_equip', 'engenheiro', 'diretor')
  const [c, setC] = useState(null); const [resp, setResp] = useState([]); const [fotos, setFotos] = useState([]); const [ent, setEnt] = useState(null); const [pend, setPend] = useState([]); const [err, setErr] = useState(null); const [ocupado, setOcupado] = useState(false)
  const assin = useRef(null); const assinOp = useRef(null)
  const carregar = async () => {
    const [ck, rs, fs] = await Promise.all([q(sb.from('chk').select('*').eq('id', id).single()), q(sb.from('chk_respostas').select('*').eq('chk_id', id).order('ordem')), q(sb.from('chk_fotos').select('*').eq('chk_id', id))])
    setC(ck); setResp(rs); setFotos(fs)
    setPend(await q(sb.from('ocorrencias').select('id, descricao, parada_em, tipo').eq('equipamento_id', ck.equipamento_id).eq('status', 'aberta').order('parada_em')))
    if (ck.tipo === 'saida') setEnt((await q(sb.from('chk').select('*').eq('equipamento_id', ck.equipamento_id).eq('obra_id', ck.obra_id).eq('tipo', 'entrada').eq('status', 'finalizado').order('data_hora', { ascending: false }).limit(1)))[0] || null)
  }
  useEffect(() => { carregar().catch((e) => setErr(e.message)) /* eslint-disable-next-line */ }, [id])
  if (err && !c) return <Modal titulo="Checklist" onClose={() => onClose(false)}><Erro msg={err} /></Modal>
  if (!c) return <Modal titulo="Checklist" onClose={() => onClose(false)}><Carregando /></Modal>
  const eq = equips.find((e) => e.id === c.equipamento_id) || {}
  const edita = pode && c.status === 'rascunho'
  const setR = (item, k, v) => setResp(resp.map((r) => (r.item_id === item ? { ...r, [k]: v, sujo: true } : r)))
  const grupos = [...new Set(resp.map((r) => r.grupo))]
  const salvar = async () => {
    await q(sb.from('chk').update({ medidor: c.medidor === '' || c.medidor == null ? null : Number(c.medidor), medidor_fim: c.medidor_fim === '' || c.medidor_fim == null ? null : Number(c.medidor_fim), tanque: c.tanque || null, origem_destino: c.origem_destino || null, operador: c.operador || null, obs: c.obs || null, acessorios: c.acessorios }).eq('id', id))
    await Promise.all(resp.filter((r) => r.sujo).map((r) => q(sb.from('chk_respostas').update({ resposta: r.resposta, obs: r.obs || null }).eq('chk_id', id).eq('item_id', r.item_id))))
    setResp(resp.map((r) => ({ ...r, sujo: false })))
  }
  const acao = async (finalizar) => {
    if (ocupado) return
    setErr(null); setOcupado(true)
    try {
      await salvar()
      if (finalizar) {
        if (c.tipo !== 'diario' && ((!assin.current && !c.assinatura_path) || (!assinOp.current && !c.assinatura_operador_path))) throw new Error('Checklist de entrada e de saída exige as duas assinaturas na tela: de quem fez o checklist e do operador ou motorista.')
        for (const [cv, col, nome] of [[assin.current, 'assinatura_path', 'assinatura'], [assinOp.current, 'assinatura_operador_path', 'assinatura_operador']]) {
          if (!cv) continue
          const blob = await new Promise((r) => cv.toBlob(r, 'image/png')); const p = `${obra.id}/${id}/${nome}-${Date.now()}.png`
          const { error } = await sb.storage.from('equip').upload(p, blob, { upsert: false }); if (error) throw new Error(error.message)
          await q(sb.from('chk').update({ [col]: p }).eq('id', id)) }
        await q(sb.rpc('chk_finalizar', { p_id: id }))
        if (c.tipo === 'diario') avisar('Checklist finalizado.', 'ok')
        else { // assim que o checklist de entrada ou de saída é finalizado, o e-mail vai sozinho ao dono; sem serviço de e-mail configurado, a tela avisa e fica o envio manual
          const r = await sb.functions.invoke('chk-email', { body: { id, link: linkValidacao(c) } }).then((x) => x.data, () => null)
          avisar(r?.enviado ? `Checklist finalizado. E-mail enviado ao dono (${r.enviado}) com o link de validação.`
            : 'Checklist finalizado. O e-mail automático ao dono não saiu' + (r?.erro === 'nao_configurado' ? ' (o serviço de e-mail da empresa ainda não foi configurado)' : r?.erro ? ` (${r.erro})` : '') + ': envie o link de validação por “Abrir e-mail” ou “Copiar link”.', r?.enviado ? 'ok' : 'alerta') }
        if (c.tipo === 'saida' && await confirmar('O checklist de saída não tira o equipamento da obra sozinho: enquanto ele não for movimentado, continua alocado aqui. Registrar agora a saída para o pátio / devolução, com a data e a leitura deste checklist? Se o destino for outra obra, responda não e use “Movimentar” na frota.', { titulo: 'Retirar o equipamento da obra', ok: 'Registrar a saída' })) {
          try { await q(sb.rpc('equip_mover', { p_equip: c.equipamento_id, p_obra: null, p_servico: null, p_medidor: Number(c.medidor), p_data: new Date(c.data_hora).toLocaleDateString('en-CA', { timeZone: 'America/Sao_Paulo' }), p_obs: 'Saída pelo checklist' })); avisar('Equipamento retirado da obra.', 'ok') }
          catch (x) { avisar('O checklist foi finalizado, mas a saída não foi registrada: ' + x.message + ' Use “Movimentar” na frota.', 'erro') } }
        await carregar()
      } else avisar('Rascunho salvo.', 'ok')
    } catch (x) { setErr(x.message) } finally { setOcupado(false) }
  }
  const subir = async (arq, tipo, item) => { if (!arq) return
    if (arq.size > 12 * 1024 * 1024) return avisar('Foto acima de 12 MB.')
    await tentar(async () => { const p = `${obra.id}/${id}/${tipo}-${Date.now()}-${arq.name.replace(/[^\w.\-]/g, '_')}`
      const { error } = await sb.storage.from('equip').upload(p, arq); if (error) throw new Error(error.message)
      if (item) { await q(sb.from('chk_respostas').update({ foto_path: p }).eq('chk_id', id).eq('item_id', item)); setResp((rs) => rs.map((r) => (r.item_id === item ? { ...r, foto_path: p } : r))) }
      else { const f = await q(sb.from('chk_fotos').insert({ chk_id: id, tipo, path: p }).select().single()); setFotos((fs) => [...fs, f]) } }) }
  const excluir = async () => { const m = await pedirMotivo('Este rascunho de checklist será excluído.', 'Excluir rascunho'); m && tentar(() => excluirMotivo('chk', id, m), () => onClose(true)) }
  const sit = situacaoVal(c, obra.chk_prazo_dias)
  const link = linkValidacao(c)
  const destino = eq.propriedade === 'proprio' ? (sede?.email_equipamentos || eq.email_dono || '') : (eq.email_dono || '')
  const enviou = () => sb.rpc('chk_registrar_envio', { p_id: c.id }).then(() => {}, () => {})   // guarda a data do envio; o prazo de resposta conta dela
  // envio pelo servidor: só funciona depois de a empresa configurar o serviço de e-mail; sem isso, cai no e-mail manual
  const emailAuto = () => tentar(async () => { const { data, error } = await sb.functions.invoke('chk-email', { body: { id: c.id, link } }); if (error) throw new Error('Não foi possível chamar o envio automático. Use “Abrir e-mail”.')
    if (data?.erro === 'nao_configurado') throw new Error('O envio automático ainda não foi configurado pela empresa (serviço de e-mail e remetente). Use “Abrir e-mail” ou “Copiar link”.'); if (data?.erro) throw new Error(data.erro)
    avisar('E-mail enviado para ' + data.enviado + '. O envio ficou registrado.', 'ok') })
  // implantação: a frota já está na obra, e o apontamento só vale a partir da data do checklist de entrada
  const dataReal = async () => { const r = await perguntar('Data real de entrada na obra', [{ k: 'data', label: 'O equipamento está na obra desde', type: 'date', req: true, def: new Date(c.data_hora).toLocaleDateString('en-CA', { timeZone: 'America/Sao_Paulo' }) }, { k: 'motivo', label: 'Motivo do registro posterior', type: 'textarea', req: true, def: 'Equipamento já estava na obra no início do uso do sistema.' }],
    { msg: 'Os apontamentos, abastecimentos e a medição deste equipamento passam a ser aceitos a partir desta data. As fotos e os itens abaixo registram a condição de hoje.', ok: 'Gravar data' })
    r && tentar(() => q(sb.rpc('chk_data_real', { p_id: c.id, p_data: r.data, p_motivo: r.motivo })), carregar, 'Data real de entrada gravada.') }
  const mailto = `mailto:${encodeURIComponent(destino)}?subject=${encodeURIComponent(`Checklist de ${TIPO[c.tipo].toLowerCase()} · ${eq.codigo} · ${obra.codigo}`)}&body=${encodeURIComponent(`Olá,\n\nO checklist de ${TIPO[c.tipo].toLowerCase()} do equipamento ${eq.codigo} · ${eq.descricao} na obra ${obra.codigo} foi finalizado em ${dataHora(c.finalizado_em)}.\nHorímetro/odômetro: ${c.medidor} · Tanque: ${c.tanque}\n\nPara validar ou contestar, acesse:\n${link}\n\nSem resposta em ${obra.chk_prazo_dias} dias, o checklist é considerado validado.`)}`
  const faltaFoto = OBRIG.filter((t) => !fotos.some((f) => f.tipo === t))

  return (
    <Modal titulo={`${TIPO[c.tipo]} · ${eq.codigo} · ${eq.descricao}`} onClose={() => onClose(true)} largo>
      <div className="linha"><Selo tom={c.status === 'finalizado' ? 'ok' : 'alerta'}>{c.status === 'finalizado' ? 'Finalizado por ' + c.feito_por + ' em ' + dataHora(c.finalizado_em) : 'Rascunho'}</Selo>
        {sit && <Selo tom={VAL[sit][1]}>{VAL[sit][0]}</Selo>}<span className="nota">{c.tipo === 'entrada' ? 'Entrada em' : 'Aberto em'} {dataHora(c.data_hora)}</span>
        {c.tipo === 'entrada' && c.status === 'rascunho' && eh('diretor', 'engenheiro') && <button data-grava className="link" onClick={dataReal}>O equipamento já estava na obra? Informar a data real de entrada</button>}</div>
      {pend.length > 0 && <div className="aviso"><b>{pend.length} pendência(s) em aberto neste equipamento</b> (item NÃO OK ou manutenção ainda não resolvida). Confira cada uma neste checklist; elas saem daqui quando a ocorrência for marcada como resolvida.
        <ul style={{ margin: '6px 0 0', paddingLeft: 18 }}>{pend.map((p) => <li key={p.id}>{p.descricao} <small className="nota">· desde {dataHora(p.parada_em)}</small></li>)}</ul></div>}
      {c.validacao_comentario && <p className={c.validacao === 'contestado' ? 'erro' : 'aviso'}>Dono do equipamento em {dataHora(c.respondido_em)}: {c.validacao_comentario}</p>}
      {c.status === 'finalizado' && c.tipo !== 'diario' && <div className="aviso"><b>Validação pelo dono do equipamento.</b> Envie este link a ele; a página abre sem senha e registra a leitura e a resposta{c.lido_em ? ` (lido em ${dataHora(c.lido_em)})` : ' (ainda não lido)'}.
        <div className="linha" style={{ marginTop: 6 }}><input readOnly value={link} style={{ flex: 1, minWidth: 220 }} aria-label="Link de validação" onFocus={(e) => e.target.select()} />
          <button data-grava className="sec" onClick={() => { enviou(); navigator.clipboard?.writeText(link).then(() => avisar('Link copiado. O envio ficou registrado.', 'ok')) }}>Copiar link</button><a data-grava className="botao" href={mailto} onClick={enviou}>Abrir e-mail{destino ? ' para ' + destino : ''}</a><button data-grava className="sec" onClick={emailAuto} title="Envia pelo servidor, quando o serviço de e-mail da empresa estiver configurado">Enviar e-mail automático</button></div></div>}
      {ent && <p className="aviso">Comparação com a entrada de {dataBR(ent.data_hora)}: horímetro {num(ent.medidor)} → {c.medidor ?? '?'}{c.medidor != null && c.medidor !== '' ? ` (${num(c.medidor - ent.medidor)} h ou km)` : ''} · tanque {ent.tanque} → {c.tanque || '?'}. Avarias novas viram ocorrência.</p>}
      <div className="form">
        <label><span>Horímetro / odômetro *</span><input data-edita type="number" step="any" disabled={!edita} value={c.medidor ?? ''} onChange={(e) => setC({ ...c, medidor: e.target.value })} /></label>
        <label><span>Leitura final (quando o checklist cobre um deslocamento ou teste)</span><input data-edita type="number" step="any" disabled={!edita} value={c.medidor_fim ?? ''} onChange={(e) => setC({ ...c, medidor_fim: e.target.value })} /></label>
        <label><span>Tanque {c.tipo !== 'diario' && '*'}</span><select data-edita disabled={!edita} value={c.tanque || ''} onChange={(e) => setC({ ...c, tanque: e.target.value })}><option value="">—</option>{TANQUE.map((t) => <option key={t}>{t}</option>)}</select></label>
        {c.tipo !== 'diario' && <label><span>{c.tipo === 'entrada' ? 'De onde veio *' : 'Para onde vai *'}</span><input data-edita disabled={!edita} value={c.origem_destino || ''} onChange={(e) => setC({ ...c, origem_destino: e.target.value })} /></label>}
        <label><span>Operador</span><input data-edita disabled={!edita} value={c.operador || ''} onChange={(e) => setC({ ...c, operador: e.target.value })} /></label>
        {Object.keys(c.acessorios || {}).length > 0 && <fieldset className="cheio"><legend>Acessórios que {c.tipo === 'saida' ? 'saíram' : 'vieram'} com o equipamento</legend><div className="linha">
          {Object.keys(c.acessorios).map((a) => <label key={a} style={{ flexDirection: 'row', gap: 6 }}><input data-edita type="checkbox" disabled={!edita} checked={!!c.acessorios[a]} onChange={(e) => setC({ ...c, acessorios: { ...c.acessorios, [a]: e.target.checked } })} />{a}</label>)}</div></fieldset>}
      </div>
      {c.tipo !== 'diario' && <><h4>Fotos {edita && faltaFoto.length > 0 ? <Selo tom="alerta">faltam {faltaFoto.length} obrigatórias</Selo> : <Selo tom="ok">{fotos.length} foto(s)</Selo>}</h4>
        <div className="fotos">{FOTOS.map(([t, l]) => { const fs = fotos.filter((f) => f.tipo === t)
          return <div key={t} className={'foto' + (OBRIG.includes(t) && !fs.length ? ' falta' : '')}><b>{l}{OBRIG.includes(t) && ' *'}</b>
            {fs.map((f, i) => <button key={f.id} className="link" onClick={() => abrirFoto(f.path)}>ver {fs.length > 1 ? i + 1 : 'foto'}</button>)}
            {edita && <input type="file" accept="image/*" capture="environment" aria-label={'Foto ' + l} onChange={(e) => { subir(e.target.files[0], t); e.target.value = '' }} />}</div> })}</div></>}
      <h4>Itens do checklist</h4>
      <div className="rolagem"><table><tbody>
        {grupos.flatMap((g) => [<tr key={g} className="nivel1"><td colSpan="4">{g}</td></tr>, ...resp.filter((r) => r.grupo === g).map((r) => <tr key={r.item_id} className={r.resposta === 'nao_ok' ? 'chk-ruim' : ''}>
          <td>{r.descricao}</td>
          <td style={{ whiteSpace: 'nowrap' }}>{[['ok', 'OK'], ['nao_ok', 'NÃO OK'], ['na', 'NÃO APLICA']].map(([v, l]) => <label key={v} className={'opcao ' + v + (r.resposta === v ? ' sel' : '')}><input data-edita type="radio" name={'r' + r.item_id} disabled={!edita} checked={r.resposta === v} onChange={() => setR(r.item_id, 'resposta', v)} aria-label={`${l}: ${r.descricao}`} />{l}</label>)}</td>
          <td><input data-edita type="text" style={{ textAlign: 'left', minWidth: 150 }} placeholder="Observação" disabled={!edita} value={r.obs || ''} onChange={(e) => setR(r.item_id, 'obs', e.target.value)} aria-label={'Observação: ' + r.descricao} /></td>
          <td className="acoes">{r.foto_path && <button className="link" onClick={() => abrirFoto(r.foto_path)}>ver foto</button>}
            {edita && r.resposta === 'nao_ok' && <input type="file" accept="image/*" capture="environment" style={{ maxWidth: 190 }} aria-label={'Foto do item: ' + r.descricao} onChange={(e) => { subir(e.target.files[0], 'item', r.item_id); e.target.value = '' }} />}
            {r.resposta === 'nao_ok' && !r.foto_path && <Selo tom="ruim">exige foto</Selo>}</td></tr>)])}
      </tbody></table></div>
      <label className="form"><span className="nota">Outras observações</span><textarea data-edita className="cheio" disabled={!edita} value={c.obs || ''} onChange={(e) => setC({ ...c, obs: e.target.value })} /></label>
      {edita && <div className="linha" style={{ alignItems: 'flex-start', gap: 24 }}>
        <div><h4>Assinatura de quem fez o checklist{c.tipo !== 'diario' ? ' *' : ''}</h4><Assinatura onPronto={(cv) => (assin.current = cv)} /></div>
        <div><h4>Assinatura do operador ou motorista{c.tipo !== 'diario' ? ' *' : ''}</h4><Assinatura onPronto={(cv) => (assinOp.current = cv)} /></div></div>}
      {edita && <p className="nota">{c.tipo !== 'diario' ? 'Na entrada e na saída as duas assinaturas são obrigatórias. ' : 'No checklist diário a assinatura é opcional. '}O sistema registra também o usuário, a data e a hora.{c.tipo === 'saida' ? ' Ao finalizar a saída, o que mudou em relação à entrada (item que estava OK, tanque mais baixo, acessório faltando) vira ocorrência.' : ''}</p>}
      <div className="linha">{c.assinatura_path && <button className="link" onClick={() => abrirFoto(c.assinatura_path)}>Ver assinatura de quem fez</button>}
        {c.assinatura_operador_path && <button className="link" onClick={() => abrirFoto(c.assinatura_operador_path)}>Ver assinatura do operador</button>}</div>
      <Erro msg={err} />
      {edita && <div className="form-acoes"><button data-grava className="link perigo" onClick={excluir}>Excluir rascunho</button><button data-grava className="sec" disabled={ocupado} onClick={() => acao(false)}>Salvar rascunho</button><button data-grava disabled={ocupado} onClick={() => acao(true)}>{ocupado ? 'Gravando…' : 'Finalizar checklist'}</button></div>}
    </Modal>
  )
}

export function Checklists() {
  const { obra, eh } = useApp()
  const pode = eh('adm_equip', 'engenheiro', 'diretor')
  const [ficha, setFicha] = useState(null); const [filtro, setFiltro] = useState('')
  const { dados, erro, recarregar } = useDados(async () => {
    const hoje0 = new Date(); hoje0.setHours(0, 0, 0, 0)
    const [mov, diarios, chks, equips, resp, ocs] = await Promise.all([
      // entradas, saídas e diários de hoje em consultas próprias: a lista abaixo traz só os 500 mais recentes
      todos(() => sb.from('chk').select('id, equipamento_id, tipo, data_hora').eq('obra_id', obra.id).eq('status', 'finalizado').in('tipo', ['entrada', 'saida']).order('data_hora', { ascending: false }).order('id')),
      q(sb.from('chk').select('equipamento_id').eq('obra_id', obra.id).eq('status', 'finalizado').eq('tipo', 'diario').gte('data_hora', hoje0.toISOString())),
      q(sb.from('chk').select('*').eq('obra_id', obra.id).order('data_hora', { ascending: false }).limit(500)), q(sb.from('equipamentos').select('*').or(`obra_id.eq.${obra.id},obra_id.is.null`).order('codigo')),
      todos(() => sb.from('chk_respostas').select('chk_id, resposta, chk!inner(obra_id)').eq('chk.obra_id', obra.id).eq('resposta', 'nao_ok').order('chk_id').order('item_id')), q(sb.from('ocorrencias').select('equipamento_id').eq('obra_id', obra.id).eq('status', 'aberta')),
    ])
    return { mov, diarios, chks, equips, resp, ocs }
  }, [obra.id])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const fin = dados.mov
  const naObra = (e) => { const en = fin.filter((c) => c.equipamento_id === e.id && c.tipo === 'entrada')[0]; return en && !fin.some((c) => c.equipamento_id === e.id && c.tipo === 'saida' && c.data_hora > en.data_hora) }
  const presentes = dados.equips.filter(naObra)
  const semDiario = presentes.filter((e) => !dados.diarios.some((c) => c.equipamento_id === e.id))
  const semEntrada = dados.equips.filter((e) => e.ativo && e.obra_id === obra.id && !naObra(e))
  const novo = async () => { const r = await perguntar('Novo checklist', [{ k: 'equip', label: 'Equipamento', req: true, options: dados.equips.filter((e) => e.ativo).map((e) => ({ v: e.id, l: `${e.codigo} · ${e.descricao}` })) },
      { k: 'tipo', label: 'Momento', req: true, def: 'diario', options: Object.entries(TIPO).map(([v, l]) => ({ v, l })) }], { msg: 'Entrada e saída são completos (fotos, horímetro, tanque, acessórios). O diário é feito antes de começar o turno.', ok: 'Abrir checklist' })
    r && tentar(async () => setFicha(await q(sb.rpc('chk_novo', { p_equip: r.equip, p_obra: obra.id, p_tipo: r.tipo }))), recarregar) }
  const lista = dados.chks.filter((c) => !filtro || c.tipo === filtro)
  const eq = (id) => dados.equips.find((e) => e.id === id) || {}

  return (
    <>
      <section className="bloco">
        <div className="bloco-topo"><h3>Checklists de {obra.codigo}</h3>
          <select value={filtro} onChange={(e) => setFiltro(e.target.value)} aria-label="Tipo"><option value="">Todos os momentos</option>{Object.entries(TIPO).map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select>
          {pode && <button data-grava onClick={novo}>+ Novo checklist</button>}</div>
        <div className="cartoes">
          <div className="kpi"><span>Equipamentos na obra</span><b>{presentes.length}</b><small>com checklist de entrada</small></div>
          <div className={'kpi' + (semEntrada.length ? ' destaque' : '')}><span>Sem checklist de entrada</span><b>{semEntrada.length}</b><small>{semEntrada.map((e) => e.codigo).join(', ') || 'não recebem apontamento'}</small></div>
          <div className={'kpi' + (semDiario.length ? ' destaque' : '')}><span>Sem checklist do dia</span><b>{semDiario.length}</b><small>{semDiario.map((e) => e.codigo).join(', ') || 'todos em dia'}</small></div>
          <div className={'kpi' + (dados.ocs.length ? ' destaque' : '')}><span>Itens NÃO OK em aberto</span><b>{dados.ocs.length}</b><small>ocorrências para o mecânico</small></div>
        </div>
        <p className="nota">Sem checklist de entrada finalizado o equipamento não recebe apontamento de horas nem diesel. O checklist de saída encerra o equipamento na obra.</p>
        <div className="rolagem"><table>
          <thead><tr><th>Data</th><th>Equipamento</th><th>Momento</th><th className="dir">Horímetro</th><th>Tanque</th><th>Itens NÃO OK</th><th>Situação</th><th>Feito por</th><th /></tr></thead>
          <tbody>{lista.map((c) => { const nok = dados.resp.filter((r) => r.chk_id === c.id).length; const sit = situacaoVal(c, obra.chk_prazo_dias)
            return <tr key={c.id} className="clicavel" onClick={() => setFicha(c.id)}><td>{dataHora(c.data_hora)}</td><td>{eq(c.equipamento_id).codigo} · {eq(c.equipamento_id).descricao}</td><td>{TIPO[c.tipo]}</td><td className="dir">{num(c.medidor)}</td><td>{c.tanque || '—'}</td>
              <td>{nok ? <Selo tom="ruim">{nok}</Selo> : '—'}</td><td>{c.status === 'rascunho' ? <Selo tom="alerta">Rascunho</Selo> : sit ? <Selo tom={VAL[sit][1]}>{VAL[sit][0]}</Selo> : <Selo tom="ok">Finalizado</Selo>}</td><td>{c.feito_por}</td><td className="acoes">Abrir</td></tr> })}
            {!lista.length && <tr><td colSpan="9" className="vazio">Nenhum checklist.</td></tr>}</tbody>
        </table></div>
      </section>
      {ficha && <Ficha id={ficha} equips={dados.equips} onClose={() => { setFicha(null); recarregar() }} />}
    </>
  )
}

export function Ocorrencias() {
  const { obra, eh } = useApp()
  const { dados: equips } = useDados(() => q(sb.from('equipamentos').select('id, codigo, descricao').or(`obra_id.eq.${obra.id},obra_id.is.null`).order('codigo')), [obra.id])
  const [n, setN] = useState(0)
  const { dados: ocs } = useDados(() => todos(() => sb.from('ocorrencias').select('equipamento_id, status, custo, parada_em, liberado_em').eq('obra_id', obra.id).order('id')), [obra.id, n])
  const { dados: pecas } = useDados(() => todos(() => sb.rpc('ocorrencia_custos', { p_obra: obra.id }).order('ocorrencia_id')).catch(() => []), [obra.id, n])
  if (!equips) return <Carregando />
  const porEq = equips.map((e) => { const l = (ocs || []).filter((o) => o.equipamento_id === e.id); const h = l.filter((o) => o.liberado_em).reduce((a, o) => a + (new Date(o.liberado_em) - new Date(o.parada_em)) / 36e5, 0)
    return { e, abertas: l.filter((o) => o.status === 'aberta').length, total: l.length, custo: l.reduce((a, o) => a + Number(o.custo || 0), 0), h } }).filter((x) => x.total)
  return (<>
    {porEq.length > 0 && <section className="bloco"><div className="bloco-topo"><h3>Histórico de manutenção por equipamento</h3></div>
      <table><thead><tr><th>Equipamento</th><th className="dir">Em aberto</th><th className="dir">Ocorrências</th><th className="dir">Horas parado (resolvidas)</th><th className="dir">Custo estimado</th></tr></thead>
        <tbody>{porEq.sort((a, b) => b.abertas - a.abertas || b.total - a.total).map((x) => <tr key={x.e.id}><td>{x.e.codigo} · {x.e.descricao}</td><td className="dir">{x.abertas ? <Selo tom="ruim">{x.abertas}</Selo> : 0}</td><td className="dir">{x.total}</td><td className="dir">{num(x.h, 1)}</td><td className="dir">{brl(x.custo)}</td></tr>)}</tbody></table>
      <p className="nota">Para ver as ocorrências de um equipamento, digite o código dele na busca da tabela abaixo.</p></section>}
    <p className="nota">Cada quebra ou manutenção: parada, liberação, mecânico e custo. Todo item NÃO OK de um checklist abre uma ocorrência aqui. As peças e os serviços entram no custo pela compra (NF), no serviço onde o equipamento está alocado.</p>
    <Crud table="ocorrencias" titulo="Ocorrências mecânicas e manutenção" filter={{ obra_id: obra.id }} order="parada_em" asc={false} podeEditar={eh('adm_equip', 'engenheiro', 'diretor')} podeExcluir={false} aoMudar={() => setN(n + 1)}
      antesSalvar={(r) => { if (r.status === 'resolvida' && !r.liberado_em) r.liberado_em = new Date().toISOString(); if (!r.parada_em) delete r.parada_em; r.custo = r.custo || 0; return r }} cols={[
        { k: 'equipamento_id', label: 'Equipamento', type: 'select', req: true, options: equips.map((e) => ({ v: e.id, l: `${e.codigo} · ${e.descricao}` })) },
        { k: 'tipo', label: 'Tipo', type: 'select', req: true, def: 'corretiva', options: [['preventiva', 'Preventiva'], ['corretiva', 'Corretiva'], ['avaria', 'Avaria']].map(([v, l]) => ({ v, l })) },
        { k: 'descricao', label: 'Descrição', type: 'textarea', req: true }, { k: 'urgente', label: 'Urgente', type: 'bool', dica: 'Chamado de mecânico: o ADM de equipamentos é avisado; se urgente, o engenheiro também.' }, { k: 'parada_em', label: 'Parada em (data e hora reais)', type: 'datetime', fmt: (v) => dataHora(v), dica: 'Em branco: agora.' }, { k: 'mecanico', label: 'Mecânico' }, { k: 'mecanico_tipo', label: 'Mecânico é', type: 'select', hide: true, options: [{ v: 'proprio', l: 'Próprio' }, { v: 'terceiro', l: 'Terceiro' }] },
        { k: 'solucao', label: 'Solução / peças usadas', type: 'textarea', hide: true }, { k: 'custo', label: 'Custo estimado', type: 'money', def: 0 },
        { k: 'pecas', label: 'Peças e serviços comprados', ro: true, fmt: (_v, r) => { const x = (pecas || []).find((p) => p.ocorrencia_id === r.id); return x ? <span title={x.descricao}>{brl(x.valor)} · {x.itens} item(ns)</span> : '—' } },
        { k: 'status', label: 'Situação', type: 'select', req: true, def: 'aberta', options: [{ v: 'aberta', l: 'Aberta' }, { v: 'resolvida', l: 'Resolvida' }], fmt: (v) => <Selo tom={v === 'aberta' ? 'ruim' : 'ok'}>{v === 'aberta' ? 'Aberta' : 'Resolvida'}</Selo> },
        { k: 'liberado_em', label: 'Liberado em (data e hora reais)', type: 'datetime', hide: false, fmt: (v) => (v ? dataHora(v) : '—'), dica: 'Em branco, ao marcar “resolvida” vale o momento da gravação.' }, { k: 'aberto_por', label: 'Aberta por', ro: true }]} /></>)
}

// checklist diário em branco, para o operador preencher no papel e o ADM de equipamentos digitar depois
async function imprimirChecklist(m) {
  const itens = await q(sb.from('chk_itens').select('*').eq('modelo_id', m.id).order('ordem'))
  const esc = (x) => String(x ?? '').replace(/[&<>]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' }[c]))
  const grupos = [...new Set(itens.map((i) => i.grupo))]
  const w = window.open('', '_blank'); if (!w) return avisar('O navegador bloqueou a janela de impressão. Libere pop-ups para este site.')
  w.document.write(`<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><title>Checklist diário · ${esc(m.nome)}</title><style>
    body{font:12px Arial,sans-serif;margin:14mm;color:#111} h1{font-size:16px;margin:0 0 2px} .sub{color:#555;margin:0 0 10px}
    table{border-collapse:collapse;width:100%;margin-bottom:8px} td,th{border:1px solid #555;padding:4px 6px;text-align:left} th{background:#eee}
    .cab td{height:22px} .g td{background:#ddd;font-weight:bold} .c{width:34px;text-align:center} .o{width:34%} .ass td{height:46px;vertical-align:bottom;font-size:11px}
    @media print{button{display:none}}</style></head><body>
    <h1>EAR · DAS Engenharia · Checklist diário · ${esc(m.nome)}</h1><p class="sub">Preencher antes de ligar o equipamento. Item NÃO OK precisa de observação. Entregar ao ADM de equipamentos.</p>
    <table class="cab"><tr><td>Frota / placa:</td><td>Data: ____/____/______</td><td>Obra:</td></tr><tr><td>Operador:</td><td>Horímetro / odômetro inicial:</td><td>Horímetro / odômetro final:</td></tr></table>
    <table><tr><th>Item</th><th class="c">OK</th><th class="c">Não OK</th><th class="c">N/A</th><th class="o">Observação</th></tr>
    ${grupos.map((g) => `<tr class="g"><td colspan="5">${esc(g)}</td></tr>` + itens.filter((i) => i.grupo === g).map((i) => `<tr><td>${esc(i.descricao)}</td><td class="c"></td><td class="c"></td><td class="c"></td><td></td></tr>`).join('')).join('')}</table>
    <table class="ass"><tr><td>Assinatura do operador</td><td>Visto do encarregado</td><td>Recebido pelo ADM de equipamentos</td></tr></table>
    <button onclick="print()">Imprimir</button></body></html>`); w.document.close()
}

export function Modelos() {
  const { eh } = useApp()
  const pode = eh('adm_equip', 'engenheiro', 'diretor')
  const [sel, setSel] = useState(null); const [n, setN] = useState(0)
  const { dados } = useDados(() => q(sb.from('chk_modelos').select('*').order('nome')), [n])
  if (!dados) return <Carregando />
  const m = dados.find((x) => x.id === sel) || dados[0]
  const acess = async () => { const r = await perguntar('Acessórios do tipo ' + m.nome, [{ k: 'lista', label: 'Um por linha', type: 'textarea', def: (m.acessorios || []).join('\n') }], { msg: 'No checklist de entrada e de saída, marca-se o que veio com o equipamento.', ok: 'Salvar' })
    r && tentar(() => q(sb.from('chk_modelos').update({ acessorios: r.lista.split('\n').map((x) => x.trim()).filter(Boolean) }).eq('id', m.id)), () => setN(n + 1)) }
  return (<><p className="nota">Um modelo por tipo de equipamento. Crie novos tipos (escavadeira, motoniveladora, usina) e novos itens sem programador. Mudanças valem para os próximos checklists; os já feitos não mudam.</p>
    <Crud table="chk_modelos" titulo="Tipos de equipamento" order="nome" podeEditar={pode} podeExcluir={false} aoMudar={() => setN(n + 1)} acoes={(r) => <button className="link" onClick={() => setSel(r.id)}>Itens</button>} cols={[
      { k: 'nome', label: 'Tipo de equipamento', req: true }, { k: 'acessorios', label: 'Acessórios', ro: true, fmt: (v) => (v || []).join(', ') || '—' }, { k: 'ativo', label: 'Ativo', type: 'bool', def: true }]} />
    {m && <><div className="linha"><b>{m.nome}</b>{pode && <button data-grava className="sec" onClick={acess}>Editar acessórios</button>}<button className="sec" onClick={() => tentar(() => imprimirChecklist(m))}>Imprimir checklist diário em branco</button></div>
      <Crud key={m.id} table="chk_itens" titulo={'Itens de ' + m.nome} filter={{ modelo_id: m.id }} order="ordem" podeEditar={pode} cols={[{ k: 'grupo', label: 'Grupo', req: true }, { k: 'descricao', label: 'Item', req: true }, { k: 'ordem', label: 'Ordem', type: 'number', def: 999 }]} /></>}</>)
}
