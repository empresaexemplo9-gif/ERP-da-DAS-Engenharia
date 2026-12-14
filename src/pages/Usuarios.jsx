import { useState } from 'react'
import { sb, q } from '../lib/sb'
import { useDados, Erro, Modal, PERFIS, Selo, dataHora } from '../lib/util'
import { useApp } from '../App'

export default function Usuarios() {
  const { obras } = useApp()
  const { dados, erro, recarregar } = useDados(async () => {
    const [perfis, uo] = await Promise.all([q(sb.from('perfis').select('*').order('criado_em')), q(sb.from('usuario_obras').select('*'))])
    return perfis.map((p) => ({ ...p, obras: uo.filter((x) => x.user_id === p.user_id).map((x) => x.obra_id) }))
  }, [])
  const [ed, setEd] = useState(null); const [err, setErr] = useState(null)
  const salvar = async (e) => {
    e.preventDefault(); setErr(null)
    try { await q(sb.rpc('usuario_definir', { p_user: ed.user_id, p_perfil: ed.perfil, p_nome: ed.nome, p_obras: ed.obras })); setEd(null); recarregar() }
    catch (x) { setErr(x.message) }
  }
  return (
    <section className="bloco">
      <div className="bloco-topo"><h3>Usuários</h3></div>
      <p className="nota">Cada pessoa cria a própria conta na tela de entrada e fica pendente até o diretor definir o perfil e as obras. Diretor e financeiro veem todas as obras.</p>
      <Erro msg={erro} />
      <table><thead><tr><th>Nome</th><th>E-mail</th><th>Perfil</th><th>Obras</th><th>Criado em</th><th /></tr></thead><tbody>
        {dados?.map((u) => <tr key={u.user_id}><td>{u.nome || '—'}</td><td>{u.email}</td>
          <td><Selo tom={u.perfil === 'pendente' ? 'alerta' : 'azul'}>{PERFIS[u.perfil]}</Selo></td>
          <td>{['diretor', 'financeiro'].includes(u.perfil) ? 'Todas' : u.obras.map((id) => obras.find((o) => o.id === id)?.codigo).filter(Boolean).join(', ') || '—'}</td>
          <td>{dataHora(u.criado_em)}</td><td className="acoes"><button className="link" onClick={() => { setEd({ ...u }); setErr(null) }}>Definir acesso</button></td></tr>)}
      </tbody></table>
      {ed && <Modal titulo={'Acesso · ' + (ed.nome || ed.email)} onClose={() => setEd(null)}>
        <form className="form" onSubmit={salvar}>
          <label><span>Nome</span><input value={ed.nome || ''} onChange={(e) => setEd({ ...ed, nome: e.target.value })} /></label>
          <label><span>Perfil</span><select value={ed.perfil} onChange={(e) => setEd({ ...ed, perfil: e.target.value })}>
            {Object.entries(PERFIS).map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select></label>
          <fieldset className="cheio"><legend>Obras com acesso</legend>
            {obras.map((o) => <label key={o.id} style={{ flexDirection: 'row', gap: 6 }}>
              <input type="checkbox" checked={ed.obras.includes(o.id)} onChange={(e) => setEd({ ...ed, obras: e.target.checked ? [...ed.obras, o.id] : ed.obras.filter((x) => x !== o.id) })} />
              {o.codigo} · {o.nome}</label>)}
          </fieldset>
          <Erro msg={err} />
          <div className="form-acoes"><button type="button" className="sec" onClick={() => setEd(null)}>Cancelar</button><button>Salvar</button></div>
        </form>
      </Modal>}
    </section>
  )
}
