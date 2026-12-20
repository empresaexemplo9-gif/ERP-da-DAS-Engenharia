import { useState } from 'react'
import { sb, q, todos } from '../lib/sb'
import { useDados, Erro, Modal, PERFIS, Selo, dataHora } from '../lib/util'
import { useApp } from '../App'
import Backup from './Backup'

export default function Usuarios() {
  const { obras } = useApp()
  const { dados, erro, recarregar } = useDados(async () => {
    const [perfis, uo, cols] = await Promise.all([q(sb.from('perfis').select('*').order('criado_em')), q(sb.from('usuario_obras').select('*')), todos(() => sb.from('colaboradores').select('id, chapa, nome, situacao').order('nome').order('id')).catch(() => [])])
    return Object.assign(perfis.map((p) => ({ ...p, obras: uo.filter((x) => x.user_id === p.user_id).map((x) => x.obra_id) })), { cols })
  }, [])
  const [ed, setEd] = useState(null); const [err, setErr] = useState(null)
  const salvar = async (e) => {
    e.preventDefault(); setErr(null)
    try { await q(sb.rpc('usuario_definir', { p_user: ed.user_id, p_perfil: ed.perfil, p_nome: ed.nome, p_obras: ed.obras }))
      if ((ed.colaborador_id || null) !== (dados.find((u) => u.user_id === ed.user_id)?.colaborador_id || null)) await q(sb.rpc('usuario_vincular', { p_user: ed.user_id, p_colab: ed.colaborador_id || null }))
      setEd(null); recarregar() }
    catch (x) { setErr(x.message) }
  }
  return (<>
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
          <label className="cheio"><span>Funcionário (cadastro de pessoal)</span><select value={ed.colaborador_id || ''} onChange={(e) => setEd({ ...ed, colaborador_id: e.target.value || null })}><option value="">— sem vínculo —</option>{(dados.cols || []).map((c) => <option key={c.id} value={c.id}>{c.chapa ? c.chapa + ' · ' : ''}{c.nome}{c.situacao === 'desligado' ? ' (desligado)' : ''}</option>)}</select>
            <small>Liga o usuário à pessoa do cadastro. Com a regra “tirar o acesso quando o funcionário é desligado”, o desligamento bloqueia este usuário.</small></label>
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
    <Backup />
  </>)
}
