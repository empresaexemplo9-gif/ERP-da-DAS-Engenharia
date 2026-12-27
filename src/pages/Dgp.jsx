import { useState } from 'react'
import { sb, q } from '../lib/sb'
import { useDados, Erro, Modal, Carregando, Selo, brl, num, mesBR, dataHora, dataBR, tentar, perguntar } from '../lib/util'
import { useApp } from '../App'
import { todos } from './Colaboradores'

const ST = { aguardando_engenheiro: ['Aguardando engenheiro', 'alerta'], devolvido: ['Devolvido', 'ruim'], aguardando_dp: ['Aguardando DP', 'azul'], programado: ['Programado', 'azul'], pago: ['Pago', 'ok'] }
const TIPO = { he50: 'Horas a 50%', he100: 'Horas a 100%', valor: 'Valor a pagar', desconto: 'Desconto' }

export default function Dgp() {
  const { obra, eh, ccs } = useApp()
  const [novo, setNovo] = useState(null); const [err, setErr] = useState(null)
  const { dados, erro, recarregar } = useDados(async () => {
    const [lista, cols] = await Promise.all([
      q(sb.from('dgp').select('*, colaboradores(nome, chapa)').eq('obra_id', obra.id).order('aberto_em', { ascending: false })),
      eh('adm', 'diretor') ? todos(() => sb.from('colaboradores').select('id, nome, chapa').eq('obra_id', obra.id).in('situacao', ['ativo', 'desligado']).order('nome').order('id')) : [],
    ])
    return { lista, cols }
  }, [obra.id])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const acao = async (d, a, pede) => { let motivo = null
    if (pede) { const r = await perguntar('Devolver DGP', [{ k: 'motivo', label: 'Motivo', type: 'textarea', req: true }], { ok: 'Devolver' }); if (!r) return; motivo = r.motivo }
    tentar(() => q(sb.rpc('dgp_transicao', { p_id: d.id, p_acao: a, p_motivo: motivo })), recarregar) }
  const abrir = async (e) => {
    e.preventDefault(); setErr(null)
    try {
      const hora = ['he50', 'he100'].includes(novo.tipo)
      if (!novo.arq && !novo.anexo_path) throw new Error('Anexe o documento que comprova o ajuste.')
      let caminho = novo.anexo_path
      if (novo.arq) { caminho = `${obra.id}/dgp/${Date.now()}-${novo.arq.name.replace(/[^\w.\-]/g, '_')}`; const up = await sb.storage.from('pessoal').upload(caminho, novo.arq); if (up.error) throw new Error(up.error.message) }
      // desconto sai sempre na próxima folha (não existe título avulso a receber do colaborador)
      const reg = { obra_id: obra.id, colaborador_id: novo.colaborador_id, competencia_ref: novo.mes + '-01', tipo: novo.tipo, quantidade: hora ? Number(novo.qtd) : null, valor: hora ? null : Number(novo.qtd), motivo: novo.motivo, anexo_path: caminho, forma: novo.tipo === 'desconto' ? 'proxima_folha' : novo.forma || 'avulso', cc: !hora && novo.cc ? novo.cc : null }
      if (novo.id) { await q(sb.from('dgp').update(reg).eq('id', novo.id)); await q(sb.rpc('dgp_transicao', { p_id: novo.id, p_acao: 'reenviar', p_motivo: null })) }   // DGP devolvido: corrige e reenvia ao engenheiro
      else await q(sb.from('dgp').insert(reg))
      setNovo(null); recarregar()
    } catch (x) { setErr(x.message) }
  }
  const verAnexo = (d) => tentar(async () => { const { data, error } = await sb.storage.from('pessoal').createSignedUrl(d.anexo_path, 300); if (error) throw new Error(error.message); window.open(data.signedUrl, '_blank', 'noopener') })
  const botoes = (d) => {
    const b = []
    if (d.status === 'aguardando_engenheiro' && eh('engenheiro', 'diretor')) b.push(['Aprovar', () => acao(d, 'aprovar')], ['Devolver', () => acao(d, 'devolver', true)])
    if (d.status === 'aguardando_dp' && eh('dp', 'diretor')) b.push(['Calcular e programar', () => acao(d, 'programar')], ['Devolver', () => acao(d, 'devolver', true)])
    if (d.status === 'devolvido' && eh('adm', 'diretor')) b.push(['Corrigir e reenviar', () => { setNovo({ id: d.id, colaborador_id: d.colaborador_id, mes: String(d.competencia_ref).slice(0, 7), tipo: d.tipo, qtd: d.quantidade ?? d.valor ?? '', motivo: d.motivo, forma: d.forma, cc: d.cc || '', anexo_path: d.anexo_path }); setErr(null) }], ['Reenviar sem alterar', () => acao(d, 'reenviar')])
    return b
  }
  return (
    <section className="bloco">
      <div className="bloco-topo"><h3>DGP: ajustes depois da folha paga</h3>{eh('adm', 'diretor') && <button data-grava onClick={() => { setNovo({ colaborador_id: '', mes: '', tipo: 'he50', qtd: '', motivo: '' }); setErr(null) }}>+ Abrir DGP</button>}</div>
      <p className="nota">O custo do DGP entra no <b>mês em que ocorreu o erro</b> (mês de referência), mesmo que o RD já esteja fechado: nesse caso vira ajuste pós-fechamento, com a versão original preservada. O pagamento sai na data em que for pago. Horas e valores pagos levam junto os encargos e provisões do ano de referência.</p>
      <div className="rolagem"><table>
        <thead><tr><th>Aberto em</th><th>Colaborador</th><th>Referência</th><th>Tipo</th><th className="dir">Qtd / valor</th><th>Motivo</th><th className="dir">Valor calculado</th><th>Situação</th><th /></tr></thead>
        <tbody>{dados.lista.map((d) => <tr key={d.id}><td>{dataHora(d.aberto_em)}<br /><small className="nota">{d.aberto_por}</small></td><td>{d.colaboradores?.chapa} · {d.colaboradores?.nome}</td><td>{mesBR(d.competencia_ref)}</td>
          <td>{TIPO[d.tipo]}</td><td className="dir">{d.quantidade != null ? num(d.quantidade) + ' h' : brl(d.valor)}</td>
          <td style={{ maxWidth: 280 }}>{d.motivo}{d.anexo_path && <><br /><button className="link" onClick={() => verAnexo(d)}>Abrir documento</button></>}{d.motivo_devolucao && <><br /><Selo tom="ruim">{d.motivo_devolucao}</Selo></>}</td>
          <td className="dir">{brl(d.valor_calculado)}{Number(d.encargos_calculado) > 0 && <><br /><small className="nota">+ {brl(d.encargos_calculado)} de encargos</small></>}{d.pago_em && <><br /><small className="nota">pago em {dataBR(d.pago_em)}</small></>}{d.forma === 'proxima_folha' && <><br /><small className="nota">{d.folha_competencia ? 'na folha de ' + mesBR(d.folha_competencia) : 'pagar na próxima folha'}</small></>}</td>
          <td><Selo tom={ST[d.status][1]}>{ST[d.status][0]}</Selo></td>
          <td className="acoes">{botoes(d).map(([l, f]) => <button data-grava key={l} className="link" onClick={f}>{l}</button>)}</td></tr>)}
          {!dados.lista.length && <tr><td colSpan="9" className="vazio">Nenhum DGP aberto.</td></tr>}</tbody>
      </table></div>
      {novo && <Modal titulo={novo.id ? 'Corrigir DGP devolvido' : 'Abrir DGP'} onClose={() => setNovo(null)}>
        <form className="form" onSubmit={abrir}>
          <label><span>Colaborador *</span><select required value={novo.colaborador_id} onChange={(e) => setNovo({ ...novo, colaborador_id: e.target.value })}><option value="">—</option>{dados.cols.map((c) => <option key={c.id} value={c.id}>{c.chapa} · {c.nome}</option>)}</select></label>
          <label><span>Mês de referência do erro *</span><input type="month" required value={novo.mes} onChange={(e) => setNovo({ ...novo, mes: e.target.value })} /></label>
          <label><span>Tipo *</span><select value={novo.tipo} onChange={(e) => setNovo({ ...novo, tipo: e.target.value })}>{Object.entries(TIPO).map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select></label>
          <label><span>{['he50', 'he100'].includes(novo.tipo) ? 'Quantidade de horas *' : 'Valor (R$) *'}</span><input type="number" step="any" min="0.01" required value={novo.qtd} onChange={(e) => setNovo({ ...novo, qtd: e.target.value })} /></label>
          {!['he50', 'he100'].includes(novo.tipo) && <label><span>Componente ajustado (centro de custo)</span><select value={novo.cc || ''} onChange={(e) => setNovo({ ...novo, cc: e.target.value })}><option value="">Salário (mão de obra, com encargos)</option>{(ccs || []).map((c) => <option key={c.codigo} value={c.codigo}>{c.codigo} · {c.nome}</option>)}</select>
            <small>Ex.: reembolso de passagem vai para despesas de viagem. Com centro de custo escolhido, o ajuste não leva encargos.</small></label>}
          <label><span>Como pagar *</span><select disabled={novo.tipo === 'desconto'} value={novo.tipo === 'desconto' ? 'proxima_folha' : novo.forma || 'avulso'} onChange={(e) => setNovo({ ...novo, forma: e.target.value })}><option value="avulso">Pagamento avulso (título no financeiro)</option><option value="proxima_folha">Na próxima folha</option></select>
            <small>{novo.tipo === 'desconto' ? 'Desconto sai sempre na próxima folha do colaborador. ' : ''}Na próxima folha, o ajuste entra como lançamento complementar do período de ponto em aberto (hora extra continua hora extra, com DSR). O custo e os encargos ficam no mês em que o erro ocorreu, e o DGP passa a “pago” quando essa folha é fechada.</small></label>
          <label className="cheio"><span>Motivo *</span><textarea required value={novo.motivo} onChange={(e) => setNovo({ ...novo, motivo: e.target.value })} placeholder="Ex.: 2 h trabalhadas em 03/09 que não foram digitadas" /></label>
          <label className="cheio"><span>Documento que comprova o ajuste * (folha de ponto, recibo ou autorização)</span><input type="file" required={!novo.anexo_path} accept=".pdf,image/*" onChange={(e) => setNovo({ ...novo, arq: e.target.files[0] })} aria-label="Documento do DGP" />{novo.anexo_path && <small>Já há um documento anexado. Escolha outro arquivo só para substituir.</small>}</label>
          <Erro msg={err} />
          <div className="form-acoes"><button type="button" className="sec" onClick={() => setNovo(null)}>Cancelar</button><button data-grava>{novo.id ? 'Salvar e reenviar' : 'Abrir DGP'}</button></div>
        </form>
      </Modal>}
    </section>
  )
}
