import { useState } from 'react'
import { sb, q, todos } from '../lib/sb'
import { useDados, Erro, Modal, PERFIS, Selo, dataHora } from '../lib/util'
import { useApp } from '../App'
import Backup from './Backup'
import { SETORES, QuemAlimenta } from './Inicio'

export default function Usuarios() {
  const { obras, eu, recarregarApp } = useApp()
  const { dados, erro, recarregar } = useDados(async () => {
    const [perfis, uo, cols] = await Promise.all([q(sb.from('perfis').select('*').order('criado_em')), q(sb.from('usuario_obras').select('*')), todos(() => sb.from('colaboradores').select('id, chapa, nome, situacao').order('nome').order('id')).catch(() => [])])
    // quem aguarda liberação aparece primeiro
    return Object.assign(perfis.map((p) => ({ ...p, obras: uo.filter((x) => x.user_id === p.user_id).map((x) => x.obra_id) })).sort((a, b) => (b.perfil === 'pendente') - (a.perfil === 'pendente')), { cols })
  }, [])
  const [ed, setEd] = useState(null); const [err, setErr] = useState(null)
  const pend = (dados || []).filter((u) => u.perfil === 'pendente').length
  const contagem = (dados || []).reduce((a, u) => ({ ...a, [u.perfil]: (a[u.perfil] || 0) + 1 }), {})
  const salvar = async (e) => {
    e.preventDefault(); setErr(null)
    try { await q(sb.rpc('usuario_definir', { p_user: ed.user_id, p_perfil: ed.super ? 'diretor' : ed.perfil, p_nome: ed.nome, p_obras: ed.obras, p_cargo: ed.cargo || '' }))
      if ((ed.colaborador_id || null) !== (dados.find((u) => u.user_id === ed.user_id)?.colaborador_id || null)) await q(sb.rpc('usuario_vincular', { p_user: ed.user_id, p_colab: ed.colaborador_id || null }))
      setEd(null); recarregar(); if (ed.user_id === eu.user_id) recarregarApp() }
    catch (x) { setErr(x.message) }
  }
  return (<>
    <section className="bloco">
      <div className="bloco-topo"><h3>Usuários</h3>{pend > 0 && <Selo tom="alerta">{pend} aguardando liberação</Selo>}</div>
      <p className="nota">Cada pessoa cria a própria conta na tela de entrada (“Criar conta”) e fica aguardando até alguém com acesso total definir o setor e as obras. Presidência, diretoria e financeiro veem todas as obras; os demais, só as obras marcadas. A conta de superadministrador é única, tem acesso total e nenhum outro usuário altera o acesso dela.</p>
      <Erro msg={erro} />
      <div className="rolagem"><table><thead><tr><th>Nome</th><th>E-mail</th><th>Setor</th><th>Obras</th><th>Criado em</th><th /></tr></thead><tbody>
        {dados?.map((u) => <tr key={u.user_id}><td>{u.nome || '—'}{u.cargo ? <><br /><small>{u.cargo}</small></> : null}</td><td>{u.email}</td>
          <td><Selo tom={u.perfil === 'pendente' ? 'alerta' : u.perfil === 'diretor' ? 'ok' : 'azul'}>{u.perfil === 'pendente' ? 'Aguardando liberação' : SETORES[u.perfil]?.nome || PERFIS[u.perfil]}</Selo>{u.super ? <><br /><Selo tom="ok">Superadministrador</Selo></> : null}{u.perfil === 'diretor' ? <><br /><small>acesso total</small></> : null}</td>
          <td>{['diretor', 'financeiro'].includes(u.perfil) ? 'Todas' : u.obras.map((id) => obras.find((o) => o.id === id)?.codigo).filter(Boolean).join(', ') || '—'}</td>
          <td>{dataHora(u.criado_em)}</td><td className="acoes">{u.super && !eu.super ? <small>conta protegida</small> : <button className="link" onClick={() => { setEd({ ...u }); setErr(null) }}>{u.perfil === 'pendente' ? 'Liberar acesso' : 'Definir acesso'}</button>}</td></tr>)}
      </tbody></table></div>
      {ed && <Modal titulo={'Acesso · ' + (ed.nome || ed.email)} onClose={() => setEd(null)}>
        <form className="form" onSubmit={salvar}>
          <label><span>Nome</span><input value={ed.nome || ''} onChange={(e) => setEd({ ...ed, nome: e.target.value })} /></label>
          <label><span>Cargo</span><input value={ed.cargo || ''} maxLength={60} list="cargos-sugeridos" placeholder="Ex.: Presidente (CEO)" onChange={(e) => setEd({ ...ed, cargo: e.target.value })} />
            <datalist id="cargos-sugeridos">{['Presidente (CEO)', 'Diretor', 'Engenheiro residente', 'Controller', 'Coordenador de DP', 'Analista financeiro', 'Encarregado de equipamentos', 'Administrativo da obra', 'Apontador'].map((c) => <option key={c} value={c} />)}</datalist></label>
          <label className="cheio"><span>Setor (define as telas que a pessoa enxerga e alimenta)</span><select value={ed.super ? 'diretor' : ed.perfil} disabled={!!ed.super} onChange={(e) => setEd({ ...ed, perfil: e.target.value })}>
            <option value="pendente">Sem acesso (aguardando liberação)</option>
            {Object.keys(SETORES).map((v) => <option key={v} value={v}>{SETORES[v].nome}{v === 'diretor' ? ' · acesso total' : ''}</option>)}</select>
            <small>{ed.super ? 'A conta de superadministrador tem sempre acesso total.' : ed.perfil === 'pendente' ? 'A pessoa entra, mas não vê nenhuma tela.' : SETORES[ed.perfil]?.o_que}</small></label>
          <label className="cheio"><span>Funcionário (cadastro de pessoal)</span><select value={ed.colaborador_id || ''} onChange={(e) => setEd({ ...ed, colaborador_id: e.target.value || null })}><option value="">— sem vínculo —</option>{(dados.cols || []).map((c) => <option key={c.id} value={c.id}>{c.chapa ? c.chapa + ' · ' : ''}{c.nome}{c.situacao === 'desligado' ? ' (desligado)' : ''}</option>)}</select>
            <small>Liga o usuário à pessoa do cadastro. Com a regra “tirar o acesso quando o funcionário é desligado”, o desligamento bloqueia este usuário.</small></label>
          <fieldset className="cheio"><legend>Obras com acesso</legend>
            {(ed.super || ['diretor', 'financeiro'].includes(ed.perfil)) && <small>Este setor vê todas as obras; não é preciso marcar.</small>}
            {!obras.length && <small>Ainda não há obra cadastrada. Cadastre a obra em Cadastros → Obras e volte aqui para liberar.</small>}
            {obras.map((o) => <label key={o.id} style={{ flexDirection: 'row', gap: 6 }}>
              <input type="checkbox" checked={ed.obras.includes(o.id)} onChange={(e) => setEd({ ...ed, obras: e.target.checked ? [...ed.obras, o.id] : ed.obras.filter((x) => x !== o.id) })} />
              {o.codigo} · {o.nome}</label>)}
          </fieldset>
          <Erro msg={err} />
          <div className="form-acoes"><button type="button" className="sec" onClick={() => setEd(null)}>Cancelar</button><button>Salvar</button></div>
        </form>
      </Modal>}
    </section>
    <QuemAlimenta contagem={contagem} />
    <Backup />
  </>)
}
