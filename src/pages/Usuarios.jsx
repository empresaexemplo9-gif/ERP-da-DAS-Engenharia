import { useState } from 'react'
import { sb, q, todos } from '../lib/sb'
import { useDados, Erro, Modal, PERFIS, Selo, dataHora, dataBR } from '../lib/util'
import { useApp } from '../App'
import Backup from './Backup'
import { SETORES, QuemAlimenta, telasDoSetor } from './Inicio'
import { ligada } from '../lib/ferramentas'

export default function Usuarios() {
  const { obras, eu, recarregarApp, telas } = useApp()
  const { dados, erro, recarregar } = useDados(async () => {
    const [perfis, uo, cols, reservas] = await Promise.all([q(sb.from('perfis').select('*').order('criado_em')), q(sb.from('usuario_obras').select('*')), todos(() => sb.from('colaboradores').select('id, chapa, nome, situacao').order('nome').order('id')).catch(() => []),
      eu.super ? q(sb.rpc('super_reservas_abertas')).catch(() => null) : null])
    // quem aguarda liberação aparece primeiro
    return Object.assign(perfis.map((p) => ({ ...p, obras: uo.filter((x) => x.user_id === p.user_id).map((x) => x.obra_id) })).sort((a, b) => (b.perfil === 'pendente') - (a.perfil === 'pendente')), { cols, reservas })
  }, [])
  const [ed, setEd] = useState(null); const [err, setErr] = useState(null)
  const pend = (dados || []).filter((u) => u.perfil === 'pendente').length
  const contagem = (dados || []).reduce((a, u) => ({ ...a, [u.perfil]: (a[u.perfil] || 0) + 1 }), {})
  const salvar = async (e) => {
    e.preventDefault(); setErr(null)
    try { await q(sb.rpc('usuario_definir', { p_user: ed.user_id, p_perfil: ed.super ? 'diretor' : ed.perfil, p_nome: ed.nome, p_obras: ed.obras, p_cargo: ed.cargo || '' }))
      if ((ed.colaborador_id || null) !== (dados.find((u) => u.user_id === ed.user_id)?.colaborador_id || null)) await q(sb.rpc('usuario_vincular', { p_user: ed.user_id, p_colab: ed.colaborador_id || null }))
      const antes = dados.find((u) => u.user_id === ed.user_id); const ocultas = (ed.telas_ocultas || []).filter((id) => telasDoSetor(telas, ed.perfil).some((t) => t.id === id)).sort()
      if (!ed.super && ed.user_id !== eu.user_id && (!!ed.somente_consulta !== !!antes?.somente_consulta || ocultas.join() !== [...(antes?.telas_ocultas || [])].sort().join()))
        await q(sb.rpc('usuario_nivel', { p_user: ed.user_id, p_consulta: !!ed.somente_consulta, p_ocultas: ocultas }))
      setEd(null); recarregar(); if (ed.user_id === eu.user_id) recarregarApp() }
    catch (x) { setErr(x.message) }
  }
  return (<>
    <section className="bloco">
      <div className="bloco-topo"><h3>Usuários</h3>{pend > 0 && <Selo tom="alerta">{pend} aguardando liberação</Selo>}</div>
      <p className="nota">Cada pessoa cria a própria conta na tela de entrada (“Criar conta”) e fica aguardando até alguém com acesso total definir o setor e as obras. Presidência, diretoria e financeiro veem todas as obras; os demais, só as obras marcadas. Para cada pessoa, quem tem acesso total define o setor, as obras, as telas que ela vê e se ela edita ou só consulta. As contas de superadministrador têm acesso total e só outro superadministrador altera os dados delas; esse nível é dado na implantação, não pela tela.</p>
      {dados?.reservas?.abertas > 0 && <p className="aviso" role="status"><b>{dados.reservas.abertas} conta(s) de superadministrador reservada(s)</b>, aguardando a criação da conta. O nível entra sozinho quando a pessoa cria a conta com o e-mail reservado, em “Primeiro acesso? Criar conta”, e confirma o endereço pelo e-mail que recebe. A reserva vale até {dataBR(String(dados.reservas.expira_em).slice(0, 10))}.</p>}
      <Erro msg={erro} />
      <div className="rolagem"><table><thead><tr><th>Nome</th><th>E-mail</th><th>Setor</th><th>Obras</th><th>Criado em</th><th /></tr></thead><tbody>
        {dados?.map((u) => <tr key={u.user_id}><td>{u.nome || '—'}{u.cargo ? <><br /><small>{u.cargo}</small></> : null}</td><td>{u.email}</td>
          <td><Selo tom={u.perfil === 'pendente' ? 'alerta' : u.perfil === 'diretor' ? 'ok' : 'azul'}>{u.perfil === 'pendente' ? 'Aguardando liberação' : SETORES[u.perfil]?.nome || PERFIS[u.perfil]}</Selo>{u.super ? <><br /><Selo tom="ok">Superadministrador</Selo></> : null}{u.perfil === 'diretor' && !u.somente_consulta ? <><br /><small>acesso total</small></> : null}{u.somente_consulta ? <><br /><small>somente consulta</small></> : null}{u.telas_ocultas?.length ? <><br /><small>{u.telas_ocultas.length} tela(s) oculta(s)</small></> : null}</td>
          <td>{['diretor', 'financeiro'].includes(u.perfil) ? 'Todas' : u.obras.map((id) => obras.find((o) => o.id === id)?.codigo).filter(Boolean).join(', ') || '—'}</td>
          <td>{dataHora(u.criado_em)}</td><td className="acoes">{u.super && !eu.super ? <small>conta protegida</small> : <button data-grava className="link" onClick={() => { setEd({ ...u }); setErr(null) }}>{u.perfil === 'pendente' ? 'Liberar acesso' : 'Definir acesso'}</button>}</td></tr>)}
      </tbody></table></div>
      {ed && <Modal titulo={'Acesso · ' + (ed.nome || ed.email)} onClose={() => setEd(null)}>
        <form className="form" onSubmit={salvar}>
          <label><span>Nome</span><input value={ed.nome || ''} onChange={(e) => setEd({ ...ed, nome: e.target.value })} /></label>
          <label><span>Cargo</span><input value={ed.cargo || ''} maxLength={60} list="cargos-sugeridos" placeholder="Ex.: Presidente (CEO)" onChange={(e) => setEd({ ...ed, cargo: e.target.value })} />
            <datalist id="cargos-sugeridos">{['Presidente (CEO)', 'Diretor', 'Engenheiro residente', 'Controller', 'Coordenador de DP', 'Analista financeiro', 'Encarregado de equipamentos', 'Administrativo da obra', 'Apontador'].map((c) => <option key={c} value={c} />)}</datalist></label>
          <label className="cheio"><span>Setor (define as telas que a pessoa enxerga e alimenta)</span><select value={ed.super ? 'diretor' : ed.perfil} disabled={!!ed.super} onChange={(e) => setEd({ ...ed, perfil: e.target.value })}>
            <option value="pendente">Sem acesso (aguardando liberação)</option>
            {Object.keys(SETORES).map((v) => <option key={v} value={v}>{SETORES[v].nome}{v === 'diretor' ? ' · acesso total' : ''}</option>)}</select>
            <small>{ed.super ? 'Uma conta de superadministrador tem sempre acesso total.' : ed.perfil === 'pendente' ? 'A pessoa entra, mas não vê nenhuma tela.' : SETORES[ed.perfil]?.o_que}</small></label>
          <label className="cheio"><span>Funcionário (cadastro de pessoal)</span><select value={ed.colaborador_id || ''} onChange={(e) => setEd({ ...ed, colaborador_id: e.target.value || null })}><option value="">— sem vínculo —</option>{(dados.cols || []).map((c) => <option key={c.id} value={c.id}>{c.chapa ? c.chapa + ' · ' : ''}{c.nome}{c.situacao === 'desligado' ? ' (desligado)' : ''}</option>)}</select>
            <small>Liga o usuário à pessoa do cadastro. Com a regra “tirar o acesso quando o funcionário é desligado”, o desligamento bloqueia este usuário.</small></label>
          {!ed.super && ed.user_id !== eu.user_id && ed.perfil !== 'pendente' && <>
            <label className="cheio"><span>Nível de acesso</span><select value={ed.somente_consulta ? 'consulta' : 'edicao'} onChange={(e) => setEd({ ...ed, somente_consulta: e.target.value === 'consulta' })}>
              <option value="edicao">Consulta e edição: vê e lança nas telas do setor</option><option value="consulta">Somente consulta: vê, mas não lança nem altera nada</option></select>
              <small>{ed.somente_consulta ? 'O banco recusa qualquer lançamento, alteração, exclusão ou envio de arquivo desta pessoa.' : 'A pessoa lança e altera o que o setor dela permite.'}</small></label>
            <fieldset className="cheio"><legend>Telas visíveis</legend>
              <small>Desmarque as telas do setor que esta pessoa não deve ver; elas saem do menu dela.</small>
              {telasDoSetor(telas, ed.perfil).map((t) => <label key={t.id} style={{ flexDirection: 'row', gap: 6 }}>
                <input type="checkbox" checked={!(ed.telas_ocultas || []).includes(t.id)} onChange={(e) => setEd({ ...ed, telas_ocultas: e.target.checked ? (ed.telas_ocultas || []).filter((x) => x !== t.id) : [...(ed.telas_ocultas || []), t.id] })} />
                {t.nome}</label>)}
            </fieldset></>}
          <fieldset className="cheio"><legend>Obras com acesso</legend>
            {(ed.super || ['diretor', 'financeiro'].includes(ed.perfil)) && <small>Este setor vê todas as obras; não é preciso marcar.</small>}
            {!obras.length && <small>Ainda não há obra cadastrada. Cadastre a obra em Cadastros → Obras e volte aqui para liberar.</small>}
            {obras.map((o) => <label key={o.id} style={{ flexDirection: 'row', gap: 6 }}>
              <input type="checkbox" checked={ed.obras.includes(o.id)} onChange={(e) => setEd({ ...ed, obras: e.target.checked ? [...ed.obras, o.id] : ed.obras.filter((x) => x !== o.id) })} />
              {o.codigo} · {o.nome}</label>)}
          </fieldset>
          <Erro msg={err} />
          <div className="form-acoes"><button type="button" className="sec" onClick={() => setEd(null)}>Cancelar</button><button data-grava>Salvar</button></div>
        </form>
      </Modal>}
    </section>
    {ligada('recurso:convites') && <Convites obras={obras} telas={telas} aoMudar={recarregar} />}
    <QuemAlimenta contagem={contagem} />
    {ligada('recurso:backup_computador') && <Backup />}
  </>)
}

// Link de criação de conta: quem tem acesso total envia o link já com o setor, as obras e o nível da pessoa.
// O link vale para um e-mail, uma vez, por 7 dias; quem cria a conta por ele entra sem esperar liberação.
const NOVO = { email: '', nome: '', cargo: '', perfil: 'diretor', obras: [], somente_consulta: false, telas_ocultas: [] }
function Convites({ obras, telas }) {
  const { dados, erro, recarregar } = useDados(() => q(sb.from('convites').select('id, email, nome, cargo, perfil, obras, somente_consulta, telas_ocultas, criado_por_nome, criado_em, expira_em, usado_em, cancelado_em').order('criado_em', { ascending: false }).limit(50)), [])
  const [novo, setNovo] = useState(null); const [link, setLink] = useState(null); const [err, setErr] = useState(null); const [copiado, setCopiado] = useState(false)
  const criar = async (e) => {
    e.preventDefault(); setErr(null)
    try { const tok = await q(sb.rpc('convite_criar', { p_email: novo.email, p_perfil: novo.perfil, p_obras: novo.obras, p_nome: novo.nome, p_cargo: novo.cargo, p_consulta: novo.somente_consulta,
        p_ocultas: novo.telas_ocultas.filter((id) => telasDoSetor(telas, novo.perfil).some((t) => t.id === id)) }))
      setLink({ url: window.location.origin + window.location.pathname + '#convite=' + tok, email: novo.email.trim().toLowerCase(), setor: SETORES[novo.perfil]?.nome }); setCopiado(false); setNovo(null); recarregar() }
    catch (x) { setErr(x.message) }
  }
  const cancelar = async (c) => { setErr(null); try { await q(sb.rpc('convite_cancelar', { p_id: c.id })); recarregar() } catch (x) { setErr(x.message) } }
  const copiar = async () => { try { await navigator.clipboard.writeText(link.url); setCopiado(true) } catch { document.getElementById('link-convite')?.select(); setCopiado(false) } }
  const situacao = (c) => c.usado_em ? ['ok', 'Conta criada em ' + new Date(c.usado_em).toLocaleDateString('pt-BR')] : c.cancelado_em ? ['', 'Cancelado'] : new Date(c.expira_em) < new Date() ? ['', 'Vencido']
    : ['alerta', 'Aguardando · vale até ' + new Date(c.expira_em).toLocaleDateString('pt-BR')]
  return (
    <section className="bloco">
      <div className="bloco-topo"><h3>Convites: link de criação de conta</h3><button data-grava onClick={() => { setNovo({ ...NOVO }); setErr(null) }}>Criar link de convite</button></div>
      <p className="nota">Envie o link para a pessoa criar a própria conta. Ela define a senha e já entra com o setor, as obras e o nível escolhidos aqui, sem esperar liberação. O link vale para o e-mail informado, uma única vez, por 7 dias.</p>
      <Erro msg={erro || (!novo && err)} />
      {dados?.length > 0 && <div className="rolagem"><table><thead><tr><th>E-mail</th><th>Setor</th><th>Criado por</th><th>Situação</th><th /></tr></thead><tbody>
        {dados.map((c) => { const [tom, txt] = situacao(c); const aberto = !c.usado_em && !c.cancelado_em && new Date(c.expira_em) >= new Date()
          return <tr key={c.id}><td>{c.email}{c.nome ? <><br /><small>{c.nome}{c.cargo ? ' · ' + c.cargo : ''}</small></> : null}</td>
            <td>{SETORES[c.perfil]?.nome || PERFIS[c.perfil]}{c.somente_consulta ? <><br /><small>somente consulta</small></> : null}</td>
            <td>{c.criado_por_nome || '—'}<br /><small>{dataHora(c.criado_em)}</small></td><td><Selo tom={tom}>{txt}</Selo></td>
            <td className="acoes">{aberto && <button data-grava className="link" onClick={() => cancelar(c)}>Cancelar</button>}</td></tr> })}
      </tbody></table></div>}
      {novo && <Modal titulo="Novo link de convite" onClose={() => setNovo(null)}>
        <form className="form" onSubmit={criar}>
          <label className="cheio"><span>E-mail da pessoa</span><input type="email" required value={novo.email} onChange={(e) => setNovo({ ...novo, email: e.target.value })} placeholder="O link só vale para a conta criada com este e-mail" /></label>
          <label><span>Nome</span><input value={novo.nome} onChange={(e) => setNovo({ ...novo, nome: e.target.value })} /></label>
          <label><span>Cargo</span><input value={novo.cargo} maxLength={60} placeholder="Ex.: Presidente (CEO)" onChange={(e) => setNovo({ ...novo, cargo: e.target.value })} /></label>
          <label className="cheio"><span>Setor (define as telas que a pessoa enxerga e alimenta)</span><select value={novo.perfil} onChange={(e) => setNovo({ ...novo, perfil: e.target.value, telas_ocultas: [] })}>
            {Object.keys(SETORES).map((v) => <option key={v} value={v}>{SETORES[v].nome}{v === 'diretor' ? ' · acesso total' : ''}</option>)}</select>
            <small>{SETORES[novo.perfil]?.o_que}</small></label>
          <label className="cheio"><span>Nível de acesso</span><select value={novo.somente_consulta ? 'consulta' : 'edicao'} onChange={(e) => setNovo({ ...novo, somente_consulta: e.target.value === 'consulta' })}>
            <option value="edicao">Consulta e edição: vê e lança nas telas do setor</option><option value="consulta">Somente consulta: vê, mas não lança nem altera nada</option></select></label>
          <fieldset className="cheio"><legend>Telas visíveis</legend>
            {telasDoSetor(telas, novo.perfil).map((t) => <label key={t.id} style={{ flexDirection: 'row', gap: 6 }}>
              <input type="checkbox" checked={!novo.telas_ocultas.includes(t.id)} onChange={(e) => setNovo({ ...novo, telas_ocultas: e.target.checked ? novo.telas_ocultas.filter((x) => x !== t.id) : [...novo.telas_ocultas, t.id] })} />
              {t.nome}</label>)}
          </fieldset>
          <fieldset className="cheio"><legend>Obras com acesso</legend>
            {['diretor', 'financeiro'].includes(novo.perfil) && <small>Este setor vê todas as obras; não é preciso marcar.</small>}
            {!obras.length && <small>Ainda não há obra cadastrada. As obras podem ser liberadas depois, em “Definir acesso”.</small>}
            {obras.map((o) => <label key={o.id} style={{ flexDirection: 'row', gap: 6 }}>
              <input type="checkbox" checked={novo.obras.includes(o.id)} onChange={(e) => setNovo({ ...novo, obras: e.target.checked ? [...novo.obras, o.id] : novo.obras.filter((x) => x !== o.id) })} />
              {o.codigo} · {o.nome}</label>)}
          </fieldset>
          <Erro msg={err} />
          <div className="form-acoes"><button type="button" className="sec" onClick={() => setNovo(null)}>Cancelar</button><button data-grava>Criar link</button></div>
        </form>
      </Modal>}
      {link && <Modal titulo="Link de convite criado" onClose={() => setLink(null)}>
        <div className="form">
          <p className="cheio">Envie este link para <b>{link.email}</b> ({link.setor}). Ele aparece só agora: copie antes de fechar. Se perder, crie outro convite para o mesmo e-mail e o anterior deixa de valer.</p>
          <label className="cheio"><span>Link de criação de conta</span><input id="link-convite" readOnly value={link.url} onFocus={(e) => e.target.select()} /></label>
          <div className="form-acoes"><button type="button" className="sec" onClick={() => setLink(null)}>Fechar</button><button type="button" onClick={copiar}>{copiado ? 'Copiado' : 'Copiar link'}</button></div>
        </div>
      </Modal>}
    </section>
  )
}
