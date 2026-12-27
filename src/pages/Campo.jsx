// Lançamentos de campo sem internet: ficha do apontador, requisição de compra e abastecimento.
// Tudo o que é lançado aqui fica primeiro guardado no aparelho e é enviado quando há conexão (na hora, se já houver).
import { useEffect, useState } from 'react'
import { sb } from '../lib/sb'
import { useApp } from '../App'
import { Selo, brl, num, dataBR, dataHora, hojeISO, avisar, confirmar, perguntar, tentar, useDados } from '../lib/util'
import { lerFila, aoMudarFila, enfileirar, removerItem, sincronizar, podeCampo, novoId, aparelho, nomearAparelho } from '../lib/campo'
import { Editor as EditorFicha, TIPOS as TIPOS_FICHA, cabPadrao, aplicarParametros, defEstaca } from './Fichas'
import { Formulario as FormRequisicao, TIPOS as TIPOS_REQ } from './Requisicoes'
import { Formulario as FormAbastecimento } from './Abastecimentos'

const NOME = { ficha: 'Ficha de campo', requisicao: 'Requisição de compra', abastecimento: 'Abastecimento' }
// o navegador oferece "instalar" quando o endereço ainda não está na tela inicial
let convite = null
if (typeof window !== 'undefined') window.addEventListener('beforeinstallprompt', (e) => { e.preventDefault(); convite = e; window.dispatchEvent(new Event('ear-instalar')) })

function useConexao() {
  const [on, setOn] = useState(navigator.onLine)
  useEffect(() => { const a = () => setOn(true), b = () => setOn(false); window.addEventListener('online', a); window.addEventListener('offline', b)
    return () => { window.removeEventListener('online', a); window.removeEventListener('offline', b) } }, [])
  return on
}

export default function Campo() {
  const { obra, eu, perfil, servicos, ccs, regra, pacote, offline, atualizarPacote, eh } = useApp()
  const online = useConexao(); const uid = eu.user_id
  const [fila, setFila] = useState(null); const [form, setForm] = useState(null); const [ocupado, setOcupado] = useState(false); const [podeInstalar, setPodeInstalar] = useState(!!convite); const [, redesenhar] = useState(0)
  useEffect(() => { const ler = () => lerFila(uid).then(setFila); ler(); return aoMudarFila(ler) }, [uid])
  useEffect(() => { const f = () => setPodeInstalar(!!convite); window.addEventListener('ear-instalar', f); return () => window.removeEventListener('ear-instalar', f) }, [])
  // com internet, quem acompanha a obra vê o que chegou dos aparelhos
  const { dados: recebidos, recarregar } = useDados(async () => (online && !offline ? sb.from('sinc_envios').select('*').eq('obra_id', obra.id).order('recebido_em', { ascending: false }).limit(60).then((r) => r.data || []) : []), [obra.id, online, offline])
  const nEnviados = (fila || []).filter((x) => x.situacao === 'enviado').length
  useEffect(() => { if (nEnviados) recarregar() /* eslint-disable-next-line */ }, [nEnviados])
  defEstaca(obra.estaca_m, obra.localiza_por)
  const cad = pacote?.porObra?.[obra.id] || null
  const tipos = ['ficha', 'requisicao', 'abastecimento'].filter((t) => podeCampo(perfil, t))
  const daObra = (fila || []).filter((x) => x.obra_id === obra.id); const outras = (fila || []).filter((x) => x.obra_id !== obra.id && x.situacao !== 'enviado').length
  const aguardando = daObra.filter((x) => x.situacao !== 'enviado')

  const contar = (r) => { if (!r || r.avisado) return; r.avisado = true
    if (r.enviados) avisar(`${r.enviados} lançamento(s) ${r.enviados > 1 ? 'enviados' : 'enviado'} ao sistema.`, 'ok')
    if (r.falhas) avisar(`${r.falhas} lançamento(s) não ${r.falhas > 1 ? 'foram aceitos' : 'foi aceito'}. O motivo está na lista.`, 'alerta')
    if (!r.enviados && !r.falhas) avisar(r.semRede ? 'Sem conexão com o sistema. Os lançamentos continuam guardados neste aparelho.' : r.semSessao ? 'Entre de novo no sistema para enviar os lançamentos guardados.' : 'Nada pendente para enviar.', r.semRede || r.semSessao ? 'alerta' : 'ok') }
  const enviarAgora = async () => { setOcupado(true); try { contar(await sincronizar(uid)); recarregar() } finally { setOcupado(false) } }
  // guarda no aparelho e, se houver conexão, já envia
  const guardar = async (tipo, x) => {
    await enfileirar({ ...x, tipo, obra, user_id: uid })
    if (!navigator.onLine) return avisar('Guardado neste aparelho. Será enviado quando a conexão voltar.', 'ok')
    const r = await sincronizar(uid, { comErros: false }); if (r.semRede || r.semSessao) { r.avisado = true; return avisar('Guardado neste aparelho. Será enviado quando a conexão voltar.', 'ok') }
    contar(r); recarregar()
  }
  const descartar = async (it) => (await confirmar(`“${it.titulo}” será apagado deste aparelho${it.situacao === 'enviado' ? '. O lançamento já está no sistema e continua lá.' : ' sem ser enviado ao sistema.'}`, { titulo: it.situacao === 'enviado' ? 'Tirar da lista' : 'Descartar lançamento', ok: it.situacao === 'enviado' ? 'Tirar da lista' : 'Descartar' })) && removerItem(it.id)

  const novaFicha = async () => {
    const r = await perguntar('Nova ficha de campo', [{ k: 'tipo', label: 'Ficha', req: true, options: Object.entries(TIPOS_FICHA).map(([v, t]) => ({ v, l: t.nome })) }, { k: 'data', label: 'Data', type: 'date', req: true, def: hojeISO() },
      { k: 'servico', label: 'Serviço', req: true, options: servicos.map((s) => ({ v: s.codigo, l: `${s.codigo} · ${s.nome}` })) }, { k: 'frente', label: 'Frente / equipe' }], { msg: 'Digite na mesma ordem do papel. A ficha fica guardada no aparelho e segue para a conferência quando houver internet.', ok: 'Abrir ficha' })
    if (!r) return
    if (r.data > hojeISO()) return avisar('A data da ficha não pode ser futura.')
    const cab = aplicarParametros(r.tipo, cabPadrao(r.tipo), cad?.ficha?.parametros || {})
    setForm({ tipo: 'ficha', novo: true, item: { id: novoId(), obra_id: obra.id, dados: { tipo: r.tipo, data: r.data, servico: r.servico, frente: r.frente || null, cabecalho: cab, obs: null }, linhas: [], fotos: [] } })
  }
  const abrir = (it) => setForm({ tipo: it.tipo, item: it })
  const novo = (tipo) => (tipo === 'ficha' ? novaFicha() : setForm({ tipo, item: null }))

  const tituloReq = (l) => `${TIPOS_REQ[l.tipo]?.[0] || 'Requisição'} · ${l.descricao} · ${brl(l.valor)}`
  const tituloAb = (r) => { const e = (cad?.abastecimento?.eqs || []).find((x) => x.id === r.equipamento_id); return `${e ? [e.codigo, e.placa].filter(Boolean).join(' · ') : 'Equipamento'} · ${num(r.litros, 1)} L · ${dataBR(r.data)}` }
  const it = form?.item
  const semCad = (t) => !cad?.[t]

  return (<>
    <section className="bloco">
      <div className="bloco-topo"><h3>Lançar no campo, com ou sem internet</h3>
        <div className="linha"><Selo tom={online ? 'ok' : 'alerta'}>{online ? 'Com internet' : 'Sem internet'}</Selo>
          {podeInstalar && <button className="sec" onClick={async () => { const c = convite; convite = null; setPodeInstalar(false); c?.prompt() }}>Instalar o aplicativo neste aparelho</button>}</div></div>
      <p className="nota">O que você lançar aqui fica guardado neste aparelho e é enviado ao sistema sozinho assim que houver conexão. Reenviar não duplica: cada lançamento tem identificação própria. Depois de enviado, ele segue o caminho normal (conferência da ficha, aprovação da requisição, baixa do tanque).</p>
      <div className="campo-botoes">
        {tipos.includes('ficha') && <button data-grava onClick={() => novo('ficha')} disabled={semCad('ficha')}>Ficha de campo</button>}
        {tipos.includes('requisicao') && <button data-grava onClick={() => novo('requisicao')} disabled={semCad('requisicao')}>Requisição de compra</button>}
        {tipos.includes('abastecimento') && <button data-grava onClick={() => novo('abastecimento')} disabled={semCad('abastecimento')}>Abastecimento</button>}
        {!tipos.length && <span className="nota">O seu perfil não faz lançamentos de campo.</span>}
      </div>
      {tipos.length > 0 && <p className="nota">{cad ? <>Cadastros desta obra copiados para o aparelho em <b>{dataHora(pacote.em)}</b> (serviços, equipamentos, tanques, fornecedores e materiais usados nos formulários). </> : pacote ? 'Os cadastros desta obra ainda não estão neste aparelho. ' : online ? 'Copiando os cadastros para o aparelho… ' : 'Este aparelho ainda não tem os cadastros: abra esta tela uma vez com internet. '}
        {online && !offline && <button className="link" disabled={ocupado} onClick={() => { setOcupado(true); tentar(() => atualizarPacote(), null, 'Cadastros atualizados neste aparelho.').finally(() => setOcupado(false)) }}>Atualizar agora</button>}
        {' '}Aparelho: <b>{aparelho()}</b> <button className="link" onClick={async () => { const r = await perguntar('Nome deste aparelho', [{ k: 'n', label: 'Nome', def: aparelho() }], { msg: 'Aparece no registro de cada lançamento enviado (por exemplo, “Celular do apontador da usina”).', ok: 'Gravar' }); if (r) { nomearAparelho(r.n); redesenhar((x) => x + 1) } }}>trocar o nome</button></p>}
      {!podeInstalar && <p className="nota">Para usar como aplicativo: abra este endereço no navegador do celular e escolha “Adicionar à tela inicial” (ou “Instalar aplicativo”). Depois do primeiro acesso com internet, ele abre mesmo sem sinal.</p>}
    </section>

    <section className="bloco">
      <div className="bloco-topo"><h3>Neste aparelho {aguardando.length ? `· ${aguardando.length} aguardando envio` : ''}</h3>
        <button data-grava disabled={ocupado || !online || !aguardando.length} onClick={enviarAgora} title={online ? 'Envia o que está guardado, inclusive o que foi recusado antes' : 'Sem internet'}>{ocupado ? 'Enviando…' : 'Sincronizar agora'}</button></div>
      {outras > 0 && <p className="aviso">Há {outras} lançamento(s) de outra obra guardado(s) neste aparelho. Troque a obra no alto da tela para vê-los; o envio é feito para todas.</p>}
      <div className="campo-fila">{daObra.slice().reverse().map((x) => <div key={x.id} className={'campo-item ' + x.situacao}>
        <div><Selo>{NOME[x.tipo]}</Selo> <b>{x.titulo}</b>{x.fotos?.length ? <small> · {x.fotos.length} foto(s)</small> : null}<br /><small>Digitado em {dataHora(x.digitado_em)}</small></div>
        <div>{x.situacao === 'enviado' ? <Selo tom="ok">Enviado em {dataHora(x.enviado_em)}</Selo> : x.situacao === 'erro' ? <><Selo tom="ruim">Não aceito pelo sistema</Selo><br /><small className="neg">{x.erro}</small></> : <Selo tom="alerta">Aguardando envio</Selo>}</div>
        <div className="campo-acoes">{x.situacao !== 'enviado' && <button data-grava className="sec" onClick={() => abrir(x)}>{x.situacao === 'erro' ? 'Corrigir' : 'Abrir'}</button>}<button className="link perigo" onClick={() => descartar(x)}>{x.situacao === 'enviado' ? 'Tirar da lista' : 'Descartar'}</button></div></div>)}
        {fila && !daObra.length && <p className="vazio">Nenhum lançamento guardado neste aparelho para esta obra.</p>}</div>
      <p className="nota">O que já foi enviado sai desta lista sozinho depois de 14 dias. Se o sistema não aceitar um lançamento (data em mês fechado, cadastro incompleto, tanque não informado), o motivo aparece aqui: corrija e sincronize de novo.</p>
    </section>

    {online && !offline && <section className="bloco">
      <div className="bloco-topo"><h3>Recebidos dos aparelhos nesta obra</h3></div>
      <div className="rolagem" style={{ maxHeight: 320 }}><table><thead><tr><th>Lançamento</th><th>Por</th><th>Aparelho</th><th>Digitado em</th><th>Recebido em</th><th className="dir">Espera</th></tr></thead>
        <tbody>{(recebidos || []).map((r) => { const min = Math.max(0, Math.round((Date.parse(r.recebido_em) - Date.parse(r.digitado_em)) / 60000)); return <tr key={r.id}><td>{NOME[r.tipo]}</td><td>{r.por || '—'}</td><td>{r.aparelho || '—'}</td><td>{dataHora(r.digitado_em)}</td><td>{dataHora(r.recebido_em)}</td>
          <td className="dir">{min < 2 ? 'na hora' : min < 120 ? `${min} min` : `${num(min / 60, 1)} h`}</td></tr> })}
          {recebidos && !recebidos.length && <tr><td colSpan="6" className="vazio">Nada chegou dos aparelhos ainda.</td></tr>}</tbody></table></div>
      <p className="nota">{eh('diretor', 'engenheiro', 'controller') ? 'Todos os lançamentos da obra que vieram desta tela, de qualquer aparelho.' : 'Os seus lançamentos que vieram desta tela.'} A espera é o tempo entre digitar e o sistema receber.</p>
    </section>}

    {form?.tipo === 'ficha' && cad?.ficha && <EditorFicha itens={[]} insumos={cad.ficha.insumos || []} depositos={cad.ficha.depositos || []} veiculos={cad.ficha.veiculos || []} equipamentos={cad.ficha.equipamentos || []} onClose={() => setForm(null)}
      local={{ item: it, novo: form.novo, materiais: cad.ficha.materiais || [], descartar: () => removerItem(it.id),
        guardar: (x) => guardar('ficha', { id: it.id, titulo: `${TIPOS_FICHA[x.dados.tipo].nome} · ${dataBR(x.dados.data)} · ${x.dados.servico}${x.dados.frente ? ' · ' + x.dados.frente : ''}`, ...x }) }} />}
    {form?.tipo === 'requisicao' && cad?.requisicao && <FormRequisicao r={it?.dados || {}} obra={obra} forn={cad.requisicao.forn || []} eqs={cad.requisicao.eqs || []} contratos={cad.requisicao.contratos || []} servicos={servicos} ccs={ccs} regra={regra}
      onClose={() => setForm(null)} salvo={() => setForm(null)} gravar={(linha) => guardar('requisicao', { id: it?.id, titulo: tituloReq(linha), dados: linha })} />}
    {form?.tipo === 'abastecimento' && cad?.abastecimento && <FormAbastecimento mes={hojeISO().slice(0, 7)} eqs={cad.abastecimento.eqs || []} ops={cad.abastecimento.ops || []} deps={cad.abastecimento.deps || []} combs={cad.abastecimento.combs || []} servicos={servicos} obra={obra}
      exigeFoto={regra('abast_foto_obrigatoria', false) === true} onClose={() => setForm(null)} aoSalvar={() => setForm(null)}
      a={it ? { data: it.dados.data, hora: it.dados.abast_hora, equipamento_id: it.dados.equipamento_id, servico: it.dados.servico, litros: it.dados.litros, medidor: it.dados.medidor_abast, origem: it.dados.abast_origem, deposito_id: it.dados.deposito_id,
        comb_insumo_id: it.dados.comb_insumo_id, encerrante_ini: it.dados.encerrante_ini, encerrante_fim: it.dados.encerrante_fim, responsavel: it.dados.abast_resp, operador_id: it.dados.operador_id, obs: it.dados.obs, fotosGuardadas: it.fotos?.length || 0 } : {}}
      gravar={(reg, arqs) => guardar('abastecimento', { id: it?.id, titulo: tituloAb(reg), dados: reg, fotos: arqs.length ? arqs : undefined })} />}
  </>)
}
