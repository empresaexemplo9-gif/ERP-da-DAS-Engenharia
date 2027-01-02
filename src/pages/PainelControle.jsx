import { useState } from 'react'
import { sb, q } from '../lib/sb'
import { useDados, Erro, Carregando, Selo, avisar, perguntar, dataHora, PERFIS } from '../lib/util'
import { useApp, Icone, FRASES } from '../App'
import { ABAS, RECURSOS, chaveAba, nomeDaChave } from '../lib/ferramentas'

// Painel de controle: só o superadministrador abre. Liga e desliga telas, abas e recursos gerais para a empresa.
// As chaves mexidas ficam num rascunho e só valem depois de "Aplicar alterações" (uma gravação só, com histórico).
// Desligar não apaga nada: a ferramenta some das telas das demais contas e volta, com os dados, quando é ligada de novo.

const GRUPOS = ['Obra', 'Campo', 'Pessoal', 'Gestão', 'Sistema']
const setores = (perfis) => (!perfis ? 'todos os setores' : perfis.map((p) => PERFIS[p] || p).join(', '))
// telas de que as outras dependem: o painel avisa antes de desligar
const BASE = {
  cadastros: 'sem ela a empresa não cadastra obras, fornecedores, insumos nem serviços',
  usuarios: 'sem ela a empresa não libera nem ajusta o acesso das pessoas',
}

function Chave({ ligada, aoMudar, rotulo }) {
  return (
    <label className={'chave' + (ligada ? ' on' : '')} title={ligada ? 'Ligada: clique para desligar' : 'Desligada: clique para ligar'}>
      <input type="checkbox" role="switch" checked={ligada} onChange={(e) => aoMudar(e.target.checked)} aria-label={rotulo} /><span aria-hidden="true" />
    </label>
  )
}

export default function PainelControle() {
  const { eu, todasTelas, recarregarApp, comoEmpresa, definirComoEmpresa } = useApp()
  const [rasc, setRasc] = useState({})   // chave → ligada: só o que foi mexido e ainda não aplicado
  const [abertas, setAbertas] = useState({}); const [busca, setBusca] = useState(''); const [so, setSo] = useState('todas'); const [ocupado, setOcupado] = useState(false)
  const { dados, erro, recarregar } = useDados(async () => {
    const [estado, hist] = await Promise.all([q(sb.from('controle_ferramentas').select('chave, ligada')),
      q(sb.from('controle_historico').select('*').order('quando', { ascending: false }).limit(30))])
    return { fora: new Set(estado.filter((x) => !x.ligada).map((x) => x.chave)), hist }
  }, [])
  if (!eu?.super) return <Erro msg="O painel de controle é exclusivo do superadministrador." />
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />

  const gravada = (c) => !dados.fora.has(c)                    // como está no banco
  const on = (c) => (c in rasc ? rasc[c] : gravada(c))         // como está na tela, com o rascunho
  const mexida = (c) => c in rasc && rasc[c] !== gravada(c)
  const por = (cs, v) => setRasc((r) => { const n = { ...r }; [].concat(cs).forEach((c) => { if (v === gravada(c)) delete n[c]; else n[c] = v }); return n })
  const mudancas = Object.entries(rasc).filter(([c, v]) => v !== gravada(c)).map(([chave, ligada]) => ({ chave, ligada }))

  const abasDaTela = (t) => ABAS[t.id] || []
  const chavesAbas = (t) => abasDaTela(t).map(([a]) => chaveAba(t.id, a))
  const chTelas = todasTelas.map((t) => 'tela:' + t.id); const chAbas = todasTelas.flatMap(chavesAbas); const chRec = RECURSOS.map((r) => 'recurso:' + r.id)
  const catalogo = [...chTelas, ...chAbas, ...chRec]
  const orfas = [...dados.fora].filter((c) => !catalogo.includes(c)).sort()   // gravadas, mas fora do catálogo de hoje
  const conta = (cs) => `${cs.filter(on).length} de ${cs.length}`
  // a tela com todas as abas desligadas some do menu, mesmo com a chave dela ligada
  const semAbas = (t) => abasDaTela(t).length > 0 && chavesAbas(t).every((c) => !on(c))

  const texto = busca.trim().toLowerCase()
  const bate = (nome) => !texto || String(nome).toLowerCase().includes(texto)
  const noFiltro = (c) => so === 'todas' || (so === 'ligadas' && on(c)) || (so === 'desligadas' && !on(c)) || (so === 'alteradas' && mexida(c))
  const abasVisiveis = (t) => abasDaTela(t).filter(([a, nome]) => noFiltro(chaveAba(t.id, a)) && (bate(nome) || bate(t.nome)))
  const telaVisivel = (t) => (noFiltro('tela:' + t.id) && (bate(t.nome) || bate(FRASES[t.id] || ''))) || ((texto || so !== 'todas') && abasVisiveis(t).length > 0)
  const filtrando = !!texto || so !== 'todas'

  const aplicar = async () => {
    const nomes = (lig) => mudancas.filter((m) => m.ligada === lig).map((m) => nomeDaChave(m.chave, todasTelas))
    const des = nomes(false); const lig = nomes(true)
    const alertas = mudancas.filter((m) => !m.ligada && m.chave.startsWith('tela:') && BASE[m.chave.slice(5)]).map((m) => `${nomeDaChave(m.chave, todasTelas)}: ${BASE[m.chave.slice(5)]}.`)
    const msg = (<>
      {des.length > 0 && <><b>Desligar ({des.length}):</b> {des.join('; ')}.<br /></>}
      {lig.length > 0 && <><b>Ligar ({lig.length}):</b> {lig.join('; ')}.<br /></>}
      {alertas.length > 0 && <><br /><b>Atenção, tela de base.</b> {alertas.join(' ')}<br /></>}
      <br />O que for desligado some das telas da empresa quando cada pessoa trocar de tela ou entrar de novo. Nenhum dado é apagado: ao ligar de novo, tudo volta como estava.
    </>)
    const r = await perguntar('Aplicar alterações', [{ k: 'obs', label: 'Observação (opcional)', type: 'textarea', dica: 'Fica só no histórico deste painel. Ex.: contrato inicial, módulos essenciais.' }], { msg, ok: 'Aplicar' })
    if (!r) return
    setOcupado(true)
    try {
      const n = await q(sb.rpc('controle_definir', { p_mudancas: mudancas, p_observacao: (r.obs || '').slice(0, 500) || null }))
      avisar(`${n} ferramenta(s) alterada(s). As pessoas da empresa passam a ver a mudança ao trocar de tela.`, 'ok')
      setRasc({}); recarregar(); await recarregarApp()
    } catch (e) { avisar(e.message) } finally { setOcupado(false) }
  }

  const resumo = (mud) => {
    const nomes = (lig) => (mud || []).filter((m) => m.ligada === lig).map((m) => nomeDaChave(m.chave, todasTelas))
    const des = nomes(false); const lig = nomes(true)
    return <>{des.length > 0 && <div><b>Desligou:</b> {des.join('; ')}</div>}{lig.length > 0 && <div><b>Ligou:</b> {lig.join('; ')}</div>}</>
  }

  return (<>
    <section className="bloco">
      <div className="bloco-topo"><h3>O que está ativo para a empresa</h3>
        <Selo tom={chTelas.every(on) ? 'ok' : 'alerta'}>Telas: {conta(chTelas)}</Selo><Selo tom={chAbas.every(on) ? 'ok' : 'alerta'}>Abas: {conta(chAbas)}</Selo><Selo tom={chRec.every(on) ? 'ok' : 'alerta'}>Recursos: {conta(chRec)}</Selo></div>
      <p className="nota">Esta tela só aparece para superadministradores. Desligue o que não faz parte do que foi contratado e ligue quando a empresa passar a usar: a ferramenta desligada some do menu, das abas e dos botões de <b>todas as outras contas</b>, inclusive de quem tem acesso total na empresa.
        <b> Nada é apagado</b>: o que já foi lançado continua guardado e reaparece ao ligar de novo. Você continua vendo tudo, com a marca “desligada”. As chaves só valem depois de <b>Aplicar alterações</b>.</p>
      <div className="linha ctl-filtros">
        <input className="busca" type="search" placeholder="Procurar tela, aba ou recurso" value={busca} onChange={(e) => setBusca(e.target.value)} aria-label="Procurar ferramenta" />
        <select value={so} onChange={(e) => setSo(e.target.value)} aria-label="Mostrar">
          <option value="todas">Mostrar todas</option><option value="ligadas">Só as ligadas</option><option value="desligadas">Só as desligadas</option><option value="alteradas">Só as alteradas agora</option></select>
        <button className="sec" onClick={() => por(catalogo, true)} disabled={catalogo.every(on)}>Ligar tudo</button>
        <button className="sec" onClick={() => definirComoEmpresa(!comoEmpresa)} title="Mostra o menu, as abas e os botões como as contas da empresa veem, com o que está gravado hoje">{comoEmpresa ? 'Voltar à visão completa' : 'Ver como a empresa vê'}</button>
      </div>
    </section>

    {GRUPOS.map((g) => { const doGrupo = todasTelas.filter((t) => t.grupo === g); const vis = doGrupo.filter(telaVisivel); const chs = doGrupo.map((t) => 'tela:' + t.id)
      if (!vis.length) return null
      return (
        <section className="bloco" key={g}>
          <div className="bloco-topo"><h3>{g}</h3><Selo tom={chs.every(on) ? 'ok' : 'alerta'}>{conta(chs)} telas ligadas</Selo>
            <button className="link" onClick={() => por([...chs, ...doGrupo.flatMap(chavesAbas)], true)}>Ligar o grupo</button><button className="link" onClick={() => por(chs, false)}>Desligar o grupo</button></div>
          <ul className="ctl-lista">{vis.map((t) => { const ct = 'tela:' + t.id; const abas = abasDaTela(t); const nFora = chavesAbas(t).filter((c) => !on(c)).length
            const aberta = abertas[t.id] ?? (filtrando && abasVisiveis(t).length > 0 && abas.length > 0)
            return (
              <li key={t.id} className={'ctl-item' + (on(ct) && !semAbas(t) ? '' : ' off')}>
                <Chave ligada={on(ct)} aoMudar={(v) => por(ct, v)} rotulo={`${t.nome}: ligar ou desligar a tela`} />
                <span className="ctl-icone"><Icone id={t.id} /></span>
                <div className="ctl-txt"><b>{t.nome}{BASE[t.id] && <Selo tom="azul">tela de base</Selo>}{mexida(ct) && <Selo tom="alerta">por aplicar</Selo>}
                  {on(ct) && semAbas(t) && <Selo tom="ruim">sem aba ligada: some do menu</Selo>}</b>
                  <small>{FRASES[t.id]}</small><small>Quem vê: {setores(t.perfis)}</small></div>
                {abas.length > 0 && <button className="link ctl-abrir" aria-expanded={!!aberta} onClick={() => setAbertas({ ...abertas, [t.id]: !aberta })}>{abas.length} abas{nFora ? ` · ${nFora} desligada${nFora > 1 ? 's' : ''}` : ''} {aberta ? '▴' : '▾'}</button>}
                {aberta && abas.length > 0 && <ul className={'ctl-abas' + (on(ct) ? '' : ' inativa')}>
                  {(filtrando ? abasVisiveis(t) : abas).map(([a, nome]) => { const ca = chaveAba(t.id, a)
                    return <li key={a} className={on(ca) ? '' : 'off'}><Chave ligada={on(ca)} aoMudar={(v) => por(ca, v)} rotulo={`${t.nome}, aba ${nome}: ligar ou desligar`} /><span>{nome}</span>{mexida(ca) && <Selo tom="alerta">por aplicar</Selo>}</li> })}
                  <li className="ctl-abas-acoes">{!on(ct) && <small>A tela está desligada: as abas só aparecem quando ela for ligada.</small>}
                    <button className="link" onClick={() => por(chavesAbas(t), true)}>Ligar todas as abas</button><button className="link" onClick={() => por(chavesAbas(t), false)}>Desligar todas</button></li>
                </ul>}
              </li>) })}</ul>
        </section>) })}

    {RECURSOS.some((r) => noFiltro('recurso:' + r.id) && (bate(r.nome) || bate(r.d))) && <section className="bloco">
      <div className="bloco-topo"><h3>Recursos gerais</h3><Selo tom={chRec.every(on) ? 'ok' : 'alerta'}>{conta(chRec)} ligados</Selo></div>
      <p className="nota">Recursos que aparecem em mais de uma tela. O botão <b>Microsoft</b> do alto das telas acompanha a tela “Microsoft 365”, no grupo Sistema.</p>
      <ul className="ctl-lista">{RECURSOS.filter((r) => noFiltro('recurso:' + r.id) && (bate(r.nome) || bate(r.d))).map((r) => { const c = 'recurso:' + r.id
        return <li key={r.id} className={'ctl-item sem-icone' + (on(c) ? '' : ' off')}>
          <Chave ligada={on(c)} aoMudar={(v) => por(c, v)} rotulo={`${r.nome}: ligar ou desligar`} />
          <div className="ctl-txt"><b>{r.nome}{mexida(c) && <Selo tom="alerta">por aplicar</Selo>}</b><small>{r.d}</small></div></li> })}</ul>
    </section>}

    {orfas.length > 0 && <section className="bloco">
      <div className="bloco-topo"><h3>Desligadas fora do catálogo atual</h3></div>
      <p className="nota">Chaves gravadas como desligadas que não correspondem mais a nenhuma tela, aba ou recurso desta versão. Não têm efeito; ligue para limpar.</p>
      <ul className="ctl-lista">{orfas.map((c) => <li key={c} className={'ctl-item sem-icone' + (on(c) ? '' : ' off')}><Chave ligada={on(c)} aoMudar={(v) => por(c, v)} rotulo={`${c}: ligar`} /><div className="ctl-txt"><b>{c}{mexida(c) && <Selo tom="alerta">por aplicar</Selo>}</b></div></li>)}</ul>
    </section>}

    <section className="bloco">
      <div className="bloco-topo"><h3>Histórico</h3><Selo>{dados.hist.length ? `${dados.hist.length} aplicaç${dados.hist.length > 1 ? 'ões' : 'ão'} mais recente${dados.hist.length > 1 ? 's' : ''}` : 'nenhuma alteração ainda'}</Selo></div>
      <p className="nota">Só superadministradores veem este histórico. Ele não aparece na Auditoria da empresa nem vai para o backup que a empresa baixa no computador.</p>
      {dados.hist.length > 0 && <div className="rolagem"><table>
        <thead><tr><th>Quando</th><th>Quem</th><th>O que mudou</th><th>Observação</th></tr></thead>
        <tbody>{dados.hist.map((h) => <tr key={h.id}><td>{dataHora(h.quando)}</td><td>{h.quem_nome || '—'}</td><td>{resumo(h.mudancas)}</td><td>{h.observacao || '—'}</td></tr>)}</tbody>
      </table></div>}
    </section>

    {mudancas.length > 0 && <div className="ctl-barra nao-imprime" role="status">
      <span><b>{mudancas.length} alteraç{mudancas.length > 1 ? 'ões' : 'ão'} por aplicar</b>{(() => { const d = mudancas.filter((m) => !m.ligada).length; const l = mudancas.length - d
        return ` · ${[d && `${d} a desligar`, l && `${l} a ligar`].filter(Boolean).join(', ')}` })()}</span>
      <button className="sec" onClick={() => setRasc({})} disabled={ocupado}>Descartar</button>
      <button onClick={aplicar} disabled={ocupado}>{ocupado ? 'Aplicando…' : 'Aplicar alterações'}</button>
    </div>}
  </>)
}
