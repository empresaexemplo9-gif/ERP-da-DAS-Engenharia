import { useState } from 'react'
import { sb, q } from '../lib/sb'
import { useDados, Erro, Carregando, Selo, Modal, brl, num, dataBR, mesBR, dataHora, tentar, avisar, confirmar, perguntar } from '../lib/util'
import { useApp } from '../App'
import { situacaoVal } from './Checklist'

const ST = { rascunho: ['Rascunho', ''], aguardando_engenheiro: ['Aguardando engenheiro', 'alerta'], aguardando_diretor: ['Aguardando diretor', 'alerta'], aprovada: ['Aprovada', 'ok'], devolvida: ['Devolvida', 'ruim'], cancelada: ['Cancelada', ''] }
const VAL = { nao_enviado: 'ainda não enviado ao dono', pendente: 'aguardando o dono', validado: 'validado pelo dono', contestado: 'contestado pelo dono', sem_resposta: 'validado por falta de resposta no prazo' }

// Medição de locação: documento por equipamento alugado e mês, com descontos, fatura do locador e aprovação antes de virar conta a pagar
export default function MedLocacao({ comp, mes }) {
  const { obra, eh } = useApp()
  const [ab, setAb] = useState(null)
  const edita = eh('diretor', 'engenheiro', 'adm_equip')
  const { dados, erro, recarregar } = useDados(() => q(sb.from('equip_medicoes').select('*, equipamentos(codigo, descricao, valor, valor_unidade, locador, tanque_l), ce:chk!equip_medicoes_chk_entrada_fkey(data_hora, medidor, tanque, validacao, enviado_em, link_enviado_em), cs:chk!equip_medicoes_chk_saida_fkey(data_hora, medidor, tanque, validacao, enviado_em, link_enviado_em, validacao_comentario)')
    .eq('obra_id', obra.id).eq('competencia', comp).neq('status', 'cancelada').order('criado_em')), [obra.id, comp])
  // preço médio do litro nas compras dos últimos 90 dias, para valorizar o acerto de diesel com o locador
  const { dados: precoDiesel } = useDados(() => q(sb.rpc('diesel_preco', { p_obra: obra.id, p_data: comp.slice(0, 8) + String(new Date(Number(comp.slice(0, 4)), Number(comp.slice(5, 7)), 0).getDate()).padStart(2, '0') })).catch(() => null), [obra.id, comp])
  const FR = { vazio: 0, '1/4': 0.25, '1/2': 0.5, '3/4': 0.75, cheio: 1 }
  const acerto = (m) => { if (!m.ce?.tanque || !m.cs?.tanque || m.ce.tanque === m.cs.tanque) return null
    const cap = Number(m.equipamentos.tanque_l); if (!cap) return <><br /><Selo tom="alerta">acertar diesel com o locador</Selo><br /><small className="nota">informe a capacidade do tanque no cadastro para calcular</small></>
    const l = (FR[m.cs.tanque] - FR[m.ce.tanque]) * cap; const v = precoDiesel ? Math.abs(l) * Number(precoDiesel) : null
    return <><br /><Selo tom="alerta">{l > 0 ? 'devolvido com mais diesel' : 'devolvido com menos diesel'}</Selo><br /><small className="nota">{num(Math.abs(l), 0)} L{v != null ? ` × ${brl(precoDiesel)} = ${brl(v)}` : ' (sem compra de diesel nos últimos 90 dias para dar o preço)'} · {l > 0 ? 'a receber do locador' : 'a pagar ao locador'}</small></> }
  const gerar = () => tentar(async () => { const n = await q(sb.rpc('equip_medicao_gerar', { p_obra: obra.id, p_comp: comp })); avisar(n ? `${n} medição(ões) de locação gerada(s) ou atualizada(s).` : 'Nenhum equipamento alugado com custo fechado neste mês. Gere antes o custo do mês.', n ? 'ok' : 'erro') }, recarregar)
  const transicao = async (m, a) => {
    let motivo = null
    if (a === 'devolver' || a === 'cancelar') { const r = await perguntar(a === 'devolver' ? 'Devolver a medição' : 'Cancelar a medição', [{ k: 'motivo', label: 'Motivo', type: 'textarea', req: true }], { perigo: a === 'cancelar' }); if (!r) return; motivo = r.motivo }
    else if (a === 'aprovar' && m.status === 'aguardando_diretor' && m.cs?.validacao === 'contestado') {   // última medição com o checklist de saída contestado pelo dono: só fecha com o registro de como foi tratado
      const r = await perguntar('Checklist de saída contestado pelo dono', [{ k: 'motivo', label: 'Como a contestação foi tratada', type: 'textarea', req: true }], { msg: `${m.cs.validacao_comentario ? `O dono escreveu: “${m.cs.validacao_comentario}”. ` : ''}Aprovando, a conta a pagar ao locador é liberada por ${brl(m.valor_final)} e esta justificativa fica na medição.`, ok: 'Aprovar' }); if (!r) return; motivo = r.motivo }
    else if (a === 'aprovar' && m.status === 'aguardando_diretor' && !(await confirmar(`A conta a pagar ao locador será liberada por ${brl(m.valor_final)}.`, { titulo: 'Aprovar medição de locação', ok: 'Aprovar' }))) return
    tentar(() => q(sb.rpc('equip_medicao_transicao', { p_id: m.id, p_acao: a, p_motivo: motivo })), recarregar)
  }
  const abrir = (m) => tentar(async () => { const { data, error } = await sb.storage.from('equip').createSignedUrl(m.anexo_path, 300); if (error) throw new Error(error.message); window.open(data.signedUrl, '_blank', 'noopener') })
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const aberta = (m) => ['rascunho', 'devolvida'].includes(m.status)
  const chk = (c) => (c ? <>{dataBR(c.data_hora)} · medidor {num(c.medidor)}<br /><small className="nota">{VAL[situacaoVal(c, obra.chk_prazo_dias)]}</small></> : <small className="nota">sem checklist</small>)
  return (
    <section className="bloco">
      <div className="bloco-topo"><h3>Medições de locação de {mesBR(mes)}</h3>{edita && <button data-grava className="sec" onClick={gerar}>Gerar ou atualizar medições</button>}</div>
      <p className="nota">Uma medição por equipamento alugado, com o valor apurado nos apontamentos. Locação mensal paga só os dias em que o equipamento esteve na obra (checklists de entrada e saída e período de locação).
        Enquanto a medição não é aprovada pelo engenheiro e pelo diretor, a conta a pagar ao locador não aparece no financeiro.</p>
      <div className="rolagem"><table>
        <thead><tr><th>Equipamento</th><th>Período na obra</th><th>Checklist de entrada</th><th>Checklist de saída</th><th className="dir">Horas</th><th className="dir">Valor unitário</th><th>Tanque (entrada → saída)</th><th className="dir">Apurado</th><th className="dir">Descontos e créditos</th><th className="dir">Valor final</th><th>Fatura</th><th>Situação</th><th /></tr></thead>
        <tbody>{dados.map((m) => <tr key={m.id}><td>{m.equipamentos.codigo}<br /><small className="nota">{m.equipamentos.descricao} · {m.equipamentos.locador || 'locador'}</small></td>
          <td>{dataBR(m.ini).slice(0, 5)} a {dataBR(m.fim).slice(0, 5)}<br /><small className="nota">{m.dias_obra} dia(s)</small></td><td>{chk(m.ce)}</td><td>{chk(m.cs)}</td>
          <td className="dir">{num(m.horas)}{Number(m.horas_paradas) > 0 && <><br /><small className="nota">{num(m.horas_paradas)} h paradas</small></>}</td><td className="dir">{brl(m.equipamentos.valor)}<br /><small className="nota">por {m.equipamentos.valor_unidade === 'mes' ? 'mês' : m.equipamentos.valor_unidade}</small></td>
          <td>{m.ce?.tanque || m.cs?.tanque ? <>{m.ce?.tanque || '—'} → {m.cs?.tanque || '—'}{acerto(m)}</> : '—'}</td><td className="dir">{brl(m.bruto)}</td>
          <td className="dir">{Number(m.bruto) + Number(m.creditos || 0) - Number(m.valor_final) ? brl(Number(m.bruto) + Number(m.creditos || 0) - Number(m.valor_final)) : '—'}{Number(m.creditos) > 0 && <><br /><small className="nota">+ {brl(m.creditos)} de créditos</small></>}{m.obs && <><br /><small className="nota" style={{ whiteSpace: 'pre-line' }}>{m.obs}</small></>}</td><td className="dir"><b>{brl(m.valor_final)}</b></td>
          <td>{m.documento || '—'}{m.anexo_path && <><br /><button className="link" onClick={() => abrir(m)}>Abrir</button></>}</td>
          <td><Selo tom={ST[m.status][1]}>{ST[m.status][0]}</Selo>{m.motivo && aberta(m) && <><br /><small className="nota">{m.motivo}</small></>}{m.aprovado_por && <><br /><small className="nota">{m.aprovado_por} · {dataHora(m.aprovado_em)}</small></>}</td>
          <td className="acoes">{edita && aberta(m) && <><button data-grava className="link" onClick={() => setAb(m)}>Preencher</button><button data-grava className="link" onClick={() => transicao(m, 'enviar')}>Enviar</button><button data-grava className="link perigo" onClick={() => transicao(m, 'cancelar')}>Cancelar</button></>}
            {((m.status === 'aguardando_engenheiro' && eh('engenheiro', 'diretor')) || (m.status === 'aguardando_diretor' && eh('diretor'))) && <><button data-grava className="link" onClick={() => transicao(m, 'aprovar')}>Aprovar</button><button data-grava className="link" onClick={() => transicao(m, 'devolver')}>Devolver</button></>}</td></tr>)}
          {!dados.length && <tr><td colSpan="11" className="vazio">Nenhuma medição de locação neste mês. Primeiro use “Fechar medição do mês → custo”, no quadro “Medição de {mesBR(mes)}” mais abaixo nesta tela; depois, “Gerar ou atualizar medições”.</td></tr>}</tbody>
      </table></div>
      {ab && <Preencher m={ab} obra={obra} onClose={() => { setAb(null); recarregar() }} />}
    </section>
  )
}

function Preencher({ m, obra, onClose }) {
  const [f, setF] = useState({ desc_paradas: m.desc_paradas, desc_outros: m.desc_outros, obs: m.obs || '', documento: m.documento || '', anexo_path: m.anexo_path })
  const n = (x) => Number(String(x || '').replace(',', '.')) || 0
  const final = Number(m.bruto) - Number(m.desc_proporcional) - n(f.desc_paradas) - n(f.desc_outros) + Number(m.creditos || 0)
  const { dados: reqs } = useDados(() => sb.from('requisicoes').select('numero, descricao, valor, efeito').eq('equip_medicao_id', m.id).order('numero').then((r) => r.data || []), [m.id])
  const reqD = (reqs || []).filter((r) => r.efeito !== 'soma'), reqC = (reqs || []).filter((r) => r.efeito === 'soma')
  const salvar = (e) => { e.preventDefault(); tentar(() => q(sb.from('equip_medicoes').update({ desc_paradas: n(f.desc_paradas), desc_outros: n(f.desc_outros), obs: f.obs || null, documento: f.documento || null, anexo_path: f.anexo_path || null }).eq('id', m.id)), onClose, 'Medição salva.') }
  const anexar = (arq) => arq && tentar(async () => { const caminho = `${obra.id}/locacao/${m.id}/${Date.now()}-${arq.name.replace(/[^\w.\-]/g, '_')}`; const { error } = await sb.storage.from('equip').upload(caminho, arq); if (error) throw new Error(error.message); setF((x) => ({ ...x, anexo_path: caminho })) }, null, 'Fatura anexada. Salve para gravar.')
  return (
    <Modal titulo={`Medição de locação · ${m.equipamentos.codigo}`} onClose={onClose}>
      <form className="form" onSubmit={salvar}>
        <label><span>Valor apurado nos apontamentos</span><input disabled value={brl(m.bruto)} /></label>
        <label><span>Desconto por dias fora da obra</span><input disabled value={brl(m.desc_proporcional)} /><small>{m.dias_obra} dia(s) na obra no mês.</small></label>
        <label><span>Desconto por parada (R$)</span><input inputMode="decimal" value={f.desc_paradas} onChange={(e) => setF({ ...f, desc_paradas: e.target.value })} /><small>{num(m.horas_paradas)} h paradas apontadas no mês.</small></label>
        <label><span>Outros descontos (R$)</span><input inputMode="decimal" value={f.desc_outros} onChange={(e) => setF({ ...f, desc_outros: e.target.value })} />{reqD.length > 0 && <small>Inclui {brl(reqD.reduce((t, r) => t + Number(r.valor), 0))} de requisição(ões) aprovada(s): {reqD.map((r) => 'R-' + String(r.numero).padStart(4, '0')).join(', ')}.</small>}</label>
        {Number(m.creditos) > 0 && <label><span>Créditos de requisições</span><input disabled value={brl(m.creditos)} /><small>{reqC.map((r) => 'R-' + String(r.numero).padStart(4, '0') + ' · ' + r.descricao).join('; ')}. Somam no valor a pagar e no custo.</small></label>}
        <label className="cheio"><span>Observação{n(f.desc_paradas) + n(f.desc_outros) > 0 ? ' * (explique o desconto)' : ''}</span><textarea required={n(f.desc_paradas) + n(f.desc_outros) > 0} value={f.obs} onChange={(e) => setF({ ...f, obs: e.target.value })} /></label>
        <label><span>Número da fatura ou medição do locador</span><input value={f.documento} onChange={(e) => setF({ ...f, documento: e.target.value })} /></label>
        <label><span>Fatura do locador {f.anexo_path ? '· já anexada' : '· obrigatória para enviar'}</span><input type="file" accept=".pdf,image/*" onChange={(e) => anexar(e.target.files[0])} aria-label="Fatura do locador" /></label>
        <p className="nota cheio">Valor final a pagar ao locador: <b>{brl(final)}</b></p>
        <div className="form-acoes"><button type="button" className="sec" onClick={onClose}>Fechar</button><button data-grava>Salvar</button></div>
      </form>
    </Modal>
  )
}
