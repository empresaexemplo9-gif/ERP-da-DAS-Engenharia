import { useEffect, useState, createContext, useContext } from 'react'
import { sb, q, configurado, modoTeste } from './lib/sb'
import { PERFIS, Erro } from './lib/util'
import Painel from './pages/Painel'
import Cadastros from './pages/Cadastros'
import Contrato from './pages/Contrato'
import Planejamento from './pages/Planejamento'
import Producao from './pages/Producao'
import Equipamentos from './pages/Equipamentos'
import Compras from './pages/Compras'
import Medicoes from './pages/Medicoes'
import OutrosCustos from './pages/OutrosCustos'
import Fechamento from './pages/Fechamento'
import Projecao from './pages/Projecao'
import Usuarios from './pages/Usuarios'
import Auditoria from './pages/Auditoria'

export const Ctx = createContext(null)
export const useApp = () => useContext(Ctx)

const TELAS = [
  { id: 'painel', nome: 'Painel da obra', C: Painel, perfis: null },
  { id: 'contrato', nome: 'Contrato e RPFO', C: Contrato, perfis: ['diretor', 'engenheiro', 'controller', 'financeiro'] },
  { id: 'planejamento', nome: 'Planejamento', C: Planejamento, perfis: ['diretor', 'engenheiro', 'controller'] },
  { id: 'producao', nome: 'Produção diária', C: Producao, perfis: ['diretor', 'engenheiro', 'controller'] },
  { id: 'equipamentos', nome: 'Equipamentos e diesel', C: Equipamentos, perfis: ['diretor', 'engenheiro', 'controller', 'adm_equip'] },
  { id: 'compras', nome: 'Compras e NF', C: Compras, perfis: ['diretor', 'engenheiro', 'controller', 'adm', 'financeiro'] },
  { id: 'outros', nome: 'Folha, terceiros e caixa', C: OutrosCustos, perfis: ['diretor', 'engenheiro', 'controller'] },
  { id: 'medicoes', nome: 'Medição do cliente', C: Medicoes, perfis: ['diretor', 'engenheiro', 'controller', 'financeiro'] },
  { id: 'fechamento', nome: 'Fechamento mensal (RD)', C: Fechamento, perfis: ['diretor', 'engenheiro', 'controller'] },
  { id: 'projecao', nome: 'Projeção anual', C: Projecao, perfis: ['diretor', 'engenheiro'] },
  { id: 'cadastros', nome: 'Cadastros', C: Cadastros, perfis: null },
  { id: 'usuarios', nome: 'Usuários e acessos', C: Usuarios, perfis: ['diretor'] },
  { id: 'auditoria', nome: 'Auditoria', C: Auditoria, perfis: ['diretor', 'engenheiro'] },
]

function Login() {
  const [modo, setModo] = useState('entrar')
  const [email, setEmail] = useState(''); const [senha, setSenha] = useState(''); const [nome, setNome] = useState('')
  const [erro, setErro] = useState(null); const [aviso, setAviso] = useState(null); const [ocupado, setOcupado] = useState(false)
  const enviar = async (e) => {
    e.preventDefault(); setErro(null); setAviso(null); setOcupado(true)
    try {
      if (modo === 'entrar') {
        const { error } = await sb.auth.signInWithPassword({ email, password: senha })
        if (error) throw new Error(error.message === 'Invalid login credentials' ? 'E-mail ou senha incorretos.'
          : error.message === 'Email not confirmed' ? 'Confirme o seu e-mail pelo link enviado antes de entrar.' : error.message)
      } else {
        const { data, error } = await sb.auth.signUp({ email, password: senha, options: { data: { nome }, emailRedirectTo: window.location.origin } })
        if (error) throw new Error(error.message)
        if (!data.session) { setAviso('Conta criada. Confirme pelo link enviado ao seu e-mail e depois entre.'); setModo('entrar') }
      }
    } catch (x) { setErro(x.message) } finally { setOcupado(false) }
  }
  return (
    <div className="login">
      <form onSubmit={enviar} className="cartao">
        <h1>ERP DAS Engenharia</h1>
        <p className="sub">Gestão de obras rodoviárias</p>
        {modo === 'criar' && <label><span>Nome</span><input value={nome} onChange={(e) => setNome(e.target.value)} required /></label>}
        <label><span>E-mail</span><input type="email" value={email} onChange={(e) => setEmail(e.target.value)} required autoComplete="username" /></label>
        <label><span>Senha</span><input type="password" value={senha} onChange={(e) => setSenha(e.target.value)} required minLength={8}
          autoComplete={modo === 'entrar' ? 'current-password' : 'new-password'} /></label>
        <Erro msg={erro} />{aviso && <div className="aviso">{aviso}</div>}
        <button disabled={ocupado}>{modo === 'entrar' ? 'Entrar' : 'Criar conta'}</button>
        <button type="button" className="link" onClick={() => { setModo(modo === 'entrar' ? 'criar' : 'entrar'); setErro(null) }}>
          {modo === 'entrar' ? 'Primeiro acesso? Criar conta' : 'Já tenho conta'}
        </button>
        <small>Contas novas ficam sem acesso até o diretor liberar o perfil e as obras.</small>
      </form>
    </div>
  )
}

export default function App() {
  const [sessao, setSessao] = useState(undefined)
  const [app, setApp] = useState(null)
  const [erro, setErro] = useState(null)
  const [tela, setTela] = useState(() => location.hash.slice(1) || 'painel')
  const [obraId, setObraId] = useState(() => localStorage.getItem('obra') || '')
  const [menu, setMenu] = useState(false)

  useEffect(() => {
    if (!configurado) return
    if (modoTeste) { setSessao({ teste: true }); return }
    sb.auth.getSession().then(({ data }) => setSessao(data.session))
    const { data: sub } = sb.auth.onAuthStateChange((_e, s) => setSessao(s))
    return () => sub.subscription.unsubscribe()
  }, [])
  useEffect(() => { const f = () => setTela(location.hash.slice(1) || 'painel'); window.addEventListener('hashchange', f); return () => window.removeEventListener('hashchange', f) }, [])

  const carregar = async () => {
    try {
      const [perfis, obras, servicos, ccs] = await Promise.all([
        q(sb.from('perfis').select('*')), q(sb.from('obras').select('*').order('codigo')),
        q(sb.from('servicos').select('*').order('ordem')), q(sb.from('centros_custo').select('*').order('ordem')),
      ])
      let eu
      if (modoTeste) { const p = await q(sb.rpc('meu_perfil')); eu = perfis.find((x) => x.perfil === p) || { perfil: p, nome: 'Teste' } }
      else eu = perfis.find((p) => p.user_id === sessao.user.id) || { perfil: 'pendente', nome: '' }
      setApp({ eu, obras, servicos, ccs })
    } catch (e) { setErro(e.message) }
  }
  useEffect(() => { if (sessao) carregar(); else setApp(null) /* eslint-disable-next-line */ }, [sessao?.user?.id, sessao?.teste])

  if (!configurado) return <div className="login"><div className="cartao"><h1>ERP DAS Engenharia</h1><Erro msg="Aplicação sem conexão configurada com o banco de dados (variáveis VITE_SUPABASE_URL e VITE_SUPABASE_KEY)." /></div></div>
  if (sessao === undefined) return <div className="login"><p>Carregando…</p></div>
  if (!sessao) return <Login />
  if (erro) return <div className="login"><div className="cartao"><Erro msg={erro} /><button onClick={() => sb.auth.signOut()}>Sair</button></div></div>
  if (!app) return <div className="login"><p>Carregando…</p></div>

  const sair = () => sb.auth.signOut()
  if (app.eu.perfil === 'pendente') return (
    <div className="login"><div className="cartao">
      <h1>Acesso pendente</h1>
      <p>A sua conta foi criada, mas ainda não tem perfil liberado. Peça ao diretor para definir o seu perfil e as obras em “Usuários e acessos”.</p>
      <button onClick={carregar}>Verificar de novo</button><button className="link" onClick={sair}>Sair</button>
    </div></div>
  )

  const p = app.eu.perfil
  const telas = TELAS.filter((t) => !t.perfis || t.perfis.includes(p))
  const atual = telas.find((t) => t.id === tela) || telas[0]
  const obra = app.obras.find((o) => o.id === obraId) || app.obras[0] || null
  const escolherObra = (id) => { setObraId(id); localStorage.setItem('obra', id) }
  const ctx = { ...app, perfil: p, obra, eh: (...ps) => ps.includes(p), recarregarApp: carregar }
  const C = atual.C

  return (
    <Ctx.Provider value={ctx}>
      <div className="app">
        <aside className={menu ? 'aberto' : ''}>
          <div className="marca">ERP DAS<small>Engenharia</small></div>
          <nav>{telas.map((t) => <a key={t.id} href={'#' + t.id} className={t.id === atual.id ? 'ativo' : ''} onClick={() => setMenu(false)}>{t.nome}</a>)}</nav>
          <div className="quem"><b>{app.eu.nome || app.eu.email}</b><span>{PERFIS[p]}</span>{!modoTeste && <button className="link" onClick={sair}>Sair</button>}</div>
        </aside>
        <main>
          <header>
            <button className="so-movel sec" onClick={() => setMenu(!menu)} aria-label="Menu">☰</button>
            <h2>{atual.nome}</h2>
            <label className="obra-sel"><span>Obra</span>
              <select value={obra?.id || ''} onChange={(e) => escolherObra(e.target.value)}>
                {!app.obras.length && <option value="">Nenhuma obra liberada</option>}
                {app.obras.map((o) => <option key={o.id} value={o.id}>{o.codigo} · {o.nome}</option>)}
              </select>
            </label>
          </header>
          <div className="conteudo">
            {!obra && !['cadastros', 'usuarios', 'auditoria'].includes(atual.id)
              ? <div className="aviso">Nenhuma obra disponível. {p === 'diretor' ? 'Cadastre a primeira obra em Cadastros → Obras.' : 'Peça ao diretor para liberar o seu acesso a uma obra.'}</div>
              : <C key={(obra?.id || '') + atual.id} />}
          </div>
        </main>
      </div>
    </Ctx.Provider>
  )
}
