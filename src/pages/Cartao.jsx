import { useRef, useState } from 'react'
import { sb, q, todos } from '../lib/sb'
import { useDados, Erro, Carregando, Selo, Modal, brl, num, dataBR, mesBR, fimDoMes, soma, tentar, avisar, confirmar, perguntar } from '../lib/util'
import { lerCartaoCombustivel } from '../lib/importar'
import { useApp } from '../App'

// Extrato do cartão combustível: importa o CSV da operadora e confere, por equipamento, com o diesel apontado no campo.
export default function Cartao({ mes, eqs, edita }) {
  const { obra, servicos } = useApp()
  const comp = mes + '-01'; const fim = fimDoMes(comp)
  const arq = useRef(null); const [previa, setPrevia] = useState(null); const [ocupado, setOcupado] = useState(false)
  const { dados, erro, recarregar } = useDados(async () => {
    const [conf, trans] = await Promise.all([
      q(sb.rpc('comb_conferencia', { p_obra: obra.id, p_ini: comp, p_fim: fim })),
      todos(() => sb.from('comb_cartao').select('*').eq('obra_id', obra.id).gte('data', comp).lte('data', fim).order('data').order('hora').order('id'))])
    return { conf: conf.sort((a, b) => (a.equipamento ? 0 : 1) - (b.equipamento ? 0 : 1) || (a.equipamento || '').localeCompare(b.equipamento || '')), trans }
  }, [obra.id, mes])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />

  const abrir = async (e) => {
    const f = e.target.files[0]; e.target.value = ''
    if (!f) return
    if (/\.xlsx?$/i.test(f.name)) return avisar('O extrato precisa estar em CSV. No Excel, use “Salvar como” e escolha “CSV (separado por ponto e vírgula)”.', 'erro')
    try {
      const buf = await f.arrayBuffer(); let txt = new TextDecoder('utf-8', { fatal: false }).decode(buf)
      if (txt.includes('�')) txt = new TextDecoder('windows-1252').decode(buf)        // arquivo salvo pelo Excel em ANSI
      const r = lerCartaoCombustivel(txt)
      if (!r.linhas.length) throw new Error('Nenhuma transação válida no arquivo.' + (r.erros.length ? ' ' + r.erros.slice(0, 3).join('; ') : ''))
      setPrevia({ ...r, nome: f.name })
    } catch (x) { avisar(x.message, 'erro') }
  }
  const importar = async () => { setOcupado(true)
    await tentar(async () => {
      const r = await q(sb.rpc('comb_importar', { p_obra: obra.id, p_arquivo: previa.nome, p_linhas: previa.linhas }))
      avisar(`${r.novas} transação(ões) importada(s)` + (r.repetidas ? `, ${r.repetidas} já estava(m) no sistema` : '') + (r.sem_equipamento ? `. ${r.sem_equipamento} com placa não reconhecida: atribua o equipamento na lista.` : '.'), r.sem_equipamento ? 'alerta' : 'ok')
      setPrevia(null)
    }, recarregar); setOcupado(false) }
  // lançamento manual de um abastecimento no cartão (sem arquivo): entra na mesma conferência
  const manual = async () => { const r = await perguntar('Lançar abastecimento do cartão', [{ k: 'data', label: 'Data', type: 'date', req: true, def: comp }, { k: 'hora', label: 'Hora (hh:mm)' }, { k: 'placa', label: 'Placa ou frota', req: true },
      { k: 'litros', label: 'Litros', type: 'number', req: true }, { k: 'valor', label: 'Valor (R$)', type: 'number', req: true }, { k: 'medidor', label: 'Hodômetro / horímetro', type: 'number' }, { k: 'servico', label: 'Serviço', type: 'select', options: servicos.map((x) => ({ v: x.codigo, l: x.codigo })), dica: 'Em branco: o serviço do cadastro do equipamento.' }, { k: 'posto', label: 'Posto' }, { k: 'cupom', label: 'Nº do cupom' }],
      { msg: 'Use quando não há arquivo da operadora. A placa é reconhecida pelo cadastro de frota, como na importação.', ok: 'Lançar' }); if (!r) return
    if (!(Number(r.litros) > 0)) return avisar('Informe os litros.', 'erro')
    const placa = String(r.placa).trim().toUpperCase()
    tentar(async () => { const x = await q(sb.rpc('comb_importar', { p_obra: obra.id, p_arquivo: 'lançamento manual', p_linhas: [{ data: r.data, hora: r.hora || '', placa, litros: Number(r.litros), valor: Number(r.valor) || 0, medidor: r.medidor === '' || r.medidor == null ? null : Number(r.medidor), posto: r.posto || '', produto: 'Diesel', motorista: '', cupom: r.cupom || '',
        chave: ['manual', r.data, r.hora || '', placa, r.litros, r.cupom || ''].join('|') }] }))
      if (x.novas && r.servico) await q(sb.from('comb_cartao').update({ servico: r.servico }).eq('obra_id', obra.id).eq('chave', ['manual', r.data, r.hora || '', placa, r.litros, r.cupom || ''].join('|')))
      avisar(x.novas ? 'Abastecimento lançado.' + (x.sem_equipamento ? ' Placa não reconhecida: atribua o equipamento na lista.' : '') : 'Este abastecimento já estava lançado.', x.novas && !x.sem_equipamento ? 'ok' : 'alerta') }, recarregar) }
  // leva os litros da transação para o apontamento do equipamento (entra no consumo e no diesel por serviço, sem redigitar)
  const lancar = (t) => tentar(() => q(sb.rpc('comb_para_apontamento', { p_id: t.id })), recarregar, 'Abastecimento lançado no apontamento do equipamento.')
  const atribuir = (t, id) => tentar(() => q(sb.from('comb_cartao').update({ equipamento_id: id || null }).eq('id', t.id)), recarregar, 'Equipamento atribuído.')
  const servicoDe = (t, v) => tentar(() => q(sb.from('comb_cartao').update({ servico: v || null }).eq('id', t.id)), recarregar, 'Serviço da transação gravado.')
  const excluir = async (t) => (await confirmar(`A transação de ${dataBR(t.data)} (${t.placa}, ${num(t.litros)} L) sai da conferência. Ela volta se o arquivo for importado de novo.`, { titulo: 'Excluir transação', ok: 'Excluir', perigo: true })) &&
    tentar(() => q(sb.rpc('excluir_com_motivo', { p_tabela: 'comb_cartao', p_id: t.id, p_motivo: 'Transação retirada da conferência do cartão' })), recarregar, 'Transação excluída.')
  const foraDoMes = previa ? previa.linhas.filter((l) => l.data < comp || l.data > fim).length : 0
  const semEq = dados.trans.filter((t) => !t.equipamento_id).length

  return (
    <>
      <section className="bloco">
        <div className="bloco-topo"><h3>Cartão combustível × diesel apontado · {mesBR(mes)}</h3>
          {edita && <><input ref={arq} type="file" accept=".csv,.txt" hidden onChange={abrir} aria-label="Arquivo do cartão combustível" /><button data-grava onClick={() => arq.current.click()}>Importar extrato (CSV)</button><button data-grava className="sec" onClick={manual}>Lançar manualmente</button></>}</div>
        <div className="cartoes">
          <div className="kpi"><span>Litros no cartão</span><b>{num(soma(dados.conf, (c) => c.litros_cartao))} L</b></div>
          <div className="kpi"><span>Litros apontados</span><b>{num(soma(dados.conf, (c) => c.litros_apontados))} L</b></div>
          <div className="kpi"><span>Valor no cartão</span><b>{brl(soma(dados.conf, (c) => c.valor_cartao))}</b></div>
          <div className={'kpi' + (semEq ? ' destaque' : '')}><span>Placas não reconhecidas</span><b>{semEq}</b><small>transações</small></div>
        </div>
        <div className="rolagem"><table>
          <thead><tr><th>Equipamento</th><th className="dir">Transações</th><th className="dir">Litros no cartão</th><th className="dir">Litros apontados</th><th className="dir">Diferença (L)</th><th className="dir">Preço médio</th><th className="dir">Valor no cartão</th></tr></thead>
          <tbody>{dados.conf.map((c) => { const lim = Math.max(Number(c.litros_apontados), Number(c.litros_cartao)) * 0.05; const d = Number(c.diferenca)
            return <tr key={c.equipamento_id || 'sem'}><td>{c.equipamento || <Selo tom="alerta">Placa não reconhecida</Selo>}</td><td className="dir">{c.transacoes}</td><td className="dir">{num(c.litros_cartao)}</td><td className="dir">{num(c.litros_apontados)}</td>
              <td className="dir">{Math.abs(d) < 0.005 ? <Selo tom="ok">confere</Selo> : <Selo tom={Math.abs(d) > lim ? 'ruim' : 'alerta'}>{d > 0 ? '+' : '−'}{num(Math.abs(d))}</Selo>}</td>
              <td className="dir">{c.preco_medio ? brl(c.preco_medio) : '—'}</td><td className="dir">{brl(c.valor_cartao)}</td></tr> })}
            {!dados.conf.length && <tr><td colSpan="7" className="vazio">Sem extrato importado e sem diesel apontado neste mês.</td></tr>}</tbody>
        </table></div>
        <p className="nota">Diferença positiva = o cartão registrou mais litros do que o campo apontou. Em vermelho, diferença acima de 5%. O extrato serve só para conferência: o custo do combustível entra pela fatura da operadora, em “Compras e NF”.</p>
      </section>
      <section className="bloco"><div className="bloco-topo"><h3>Transações do cartão em {mesBR(mes)}</h3></div>
        <div className="rolagem"><table>
          <thead><tr><th>Data</th><th>Hora</th><th>Placa / frota</th><th>Equipamento</th><th>Serviço</th><th className="dir">Litros</th><th className="dir">Valor</th><th className="dir">R$/L</th><th className="dir">Medidor</th><th>Posto</th><th>Produto</th><th>Motorista</th><th /></tr></thead>
          <tbody>{dados.trans.map((t) => <tr key={t.id}><td>{dataBR(t.data)}</td><td>{t.hora || ''}</td><td>{t.placa}</td>
            <td>{edita && !t.apontamento_id ? <select data-edita value={t.equipamento_id || ''} onChange={(e) => atribuir(t, e.target.value)} aria-label={'Equipamento da transação ' + t.placa} style={{ maxWidth: 220 }}><option value="">— não reconhecida —</option>{eqs.map((e) => <option key={e.id} value={e.id}>{e.codigo} · {e.descricao}</option>)}</select>
              : eqs.find((e) => e.id === t.equipamento_id)?.codigo || <Selo tom="alerta">não reconhecida</Selo>}</td>
            <td>{edita && !t.apontamento_id ? <select data-edita value={t.servico || ''} onChange={(e) => servicoDe(t, e.target.value)} aria-label={'Serviço da transação ' + t.placa} style={{ maxWidth: 130 }}><option value="">{eqs.find((e) => e.id === t.equipamento_id)?.servico ? 'do equipamento (' + eqs.find((e) => e.id === t.equipamento_id).servico + ')' : '— escolher —'}</option>{servicos.map((x) => <option key={x.codigo} value={x.codigo}>{x.codigo}</option>)}</select> : t.servico || eqs.find((e) => e.id === t.equipamento_id)?.servico || '—'}</td>
            <td className="dir">{num(t.litros)}</td><td className="dir">{brl(t.valor)}</td><td className="dir">{Number(t.litros) ? num(t.valor / t.litros, 3) : '—'}</td><td className="dir">{t.medidor == null ? '' : num(t.medidor)}</td><td>{t.posto || ''}</td><td>{t.produto || ''}</td><td>{t.motorista || ''}</td>
            <td className="acoes">{t.apontamento_id ? <Selo tom="ok">no apontamento{t.servico ? ' · ' + t.servico : ''}</Selo> : edita && t.equipamento_id && <button data-grava className="link" onClick={() => lancar(t)} title="Use quando o abastecimento ainda não foi apontado no equipamento; se já foi, lançar de novo duplica os litros">Lançar no apontamento</button>}{edita && !t.apontamento_id && <button data-grava className="link perigo" onClick={() => excluir(t)}>Excluir</button>}</td></tr>)}
            {!dados.trans.length && <tr><td colSpan="11" className="vazio">Nenhuma transação importada neste mês.</td></tr>}</tbody>
        </table></div>
        <p className="nota">O equipamento é reconhecido pela placa ou pelo código de frota do cadastro. Importar o mesmo arquivo outra vez não duplica as transações.</p>
      </section>
      {previa && <Modal titulo={'Importar ' + previa.nome} onClose={() => setPrevia(null)} largo>
        <p><b>{previa.linhas.length}</b> transação(ões) lida(s) · {num(soma(previa.linhas, (l) => l.litros))} L · {brl(soma(previa.linhas, (l) => l.valor))} · de {dataBR(previa.linhas.reduce((a, l) => (l.data < a ? l.data : a), '9999'))} a {dataBR(previa.linhas.reduce((a, l) => (l.data > a ? l.data : a), ''))}</p>
        {foraDoMes > 0 && <p className="aviso">{foraDoMes} transação(ões) são de outro mês: serão importadas e aparecem na conferência do mês delas.</p>}
        {previa.erros.length > 0 && <p className="erro">{previa.erros.length} linha(s) do arquivo não serão importadas: {previa.erros.slice(0, 5).join('; ')}{previa.erros.length > 5 ? '…' : ''}</p>}
        {!previa.colunas.includes('valor') && <p className="aviso">O arquivo não tem coluna de valor: só os litros serão conferidos.</p>}
        <div className="rolagem" style={{ maxHeight: 320 }}><table>
          <thead><tr><th>Data</th><th>Placa / frota</th><th className="dir">Litros</th><th className="dir">Valor</th><th>Posto</th><th>Produto</th></tr></thead>
          <tbody>{previa.linhas.slice(0, 50).map((l, i) => <tr key={i}><td>{dataBR(l.data)} {l.hora}</td><td>{l.placa}</td><td className="dir">{num(l.litros)}</td><td className="dir">{brl(l.valor)}</td><td>{l.posto}</td><td>{l.produto}</td></tr>)}</tbody>
        </table></div>
        {previa.linhas.length > 50 && <p className="nota">Mostrando as 50 primeiras.</p>}
        <div className="form-acoes"><button className="sec" onClick={() => setPrevia(null)}>Cancelar</button><button data-grava disabled={ocupado} onClick={importar}>{ocupado ? 'Importando…' : 'Importar transações'}</button></div>
      </Modal>}
    </>
  )
}
