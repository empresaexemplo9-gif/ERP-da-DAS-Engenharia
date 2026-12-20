import { useEffect, useState } from 'react'
import { sb } from './sb'
import { Erro, Modal, Carregando, avisar, confirmar, senhaFraca } from './util'

// Verificação em duas etapas com aplicativo autenticador (código de 6 dígitos que muda a cada 30 segundos)
const verificar = async (factorId, codigo) => {
  const { data: ch, error: e1 } = await sb.auth.mfa.challenge({ factorId }); if (e1) throw new Error(e1.message)
  const { error: e2 } = await sb.auth.mfa.verify({ factorId, challengeId: ch.id, code: codigo.replace(/\D/g, '') })
  if (e2) throw new Error(/invalid|expired/i.test(e2.message) ? 'Código inválido ou vencido. Confira o código atual no aplicativo.' : e2.message)
}

// depois do login: quem tem a segunda etapa ativada precisa informar o código antes de entrar
export function PortaDuasEtapas({ children, marca }) {
  const [estado, setEstado] = useState('vendo'); const [fator, setFator] = useState(null); const [cod, setCod] = useState(''); const [err, setErr] = useState(null); const [ocupado, setOcupado] = useState(false)
  useEffect(() => { (async () => {
    try {
      const { data, error } = await sb.auth.mfa.getAuthenticatorAssuranceLevel(); if (error) throw error
      if (data.nextLevel === 'aal2' && data.currentLevel !== 'aal2') {
        const { data: fs } = await sb.auth.mfa.listFactors(); const f = (fs?.totp || []).find((x) => x.status === 'verified')
        if (f) { setFator(f); setEstado('pedir'); return }
      }
      setEstado('ok')
    } catch { setEstado('ok') }   // se a consulta falhar, o acesso segue o login por senha (a segunda etapa é opcional por usuário)
  })() }, [])
  if (estado === 'vendo') return <div className="login"><Carregando /></div>
  if (estado === 'ok') return children
  const enviar = async (e) => { e.preventDefault(); setErr(null); setOcupado(true)
    try { await verificar(fator.id, cod); setEstado('ok') } catch (x) { setErr(x.message) } finally { setOcupado(false) } }
  return (<div className="login"><form className="cartao" onSubmit={enviar}>{marca}<div className="faixa" />
    <h1>Segunda etapa</h1><p className="sub">Abra o aplicativo autenticador no seu celular e digite o código de 6 dígitos do EAR.</p>
    <label><span>Código</span><input inputMode="numeric" autoComplete="one-time-code" autoFocus required pattern="[0-9 ]{6,7}" value={cod} onChange={(e) => setCod(e.target.value)} aria-label="Código de verificação" /></label>
    <Erro msg={err} /><button disabled={ocupado}>{ocupado ? 'Conferindo…' : 'Entrar'}</button>
    <button type="button" className="link" onClick={() => sb.auth.signOut()}>Sair e entrar com outra conta</button>
    <small>Perdeu o celular? A segunda etapa só é removida pelo administrador da conta, no painel do serviço de autenticação. Avise o diretor.</small></form></div>)
}

// nova senha, com a mesma regra da criação da conta; usada na troca (botão Segurança) e na redefinição pelo link do e-mail
export function NovaSenha({ aoGravar, rotulo = 'Gravar a nova senha' }) {
  const [s1, setS1] = useState(''); const [s2, setS2] = useState(''); const [err, setErr] = useState(null); const [ocupado, setOcupado] = useState(false)
  const enviar = async (e) => { e.preventDefault(); setErr(null)
    const fraca = senhaFraca(s1); if (fraca) return setErr(fraca)
    if (s1 !== s2) return setErr('As duas senhas digitadas não são iguais.')
    setOcupado(true)
    try { const { error } = await sb.auth.updateUser({ password: s1 })
      if (error) throw new Error(/different from the old/i.test(error.message) ? 'A nova senha precisa ser diferente da atual.' : /reauthenticat|aal2/i.test(error.message) ? 'Por segurança, saia, entre de novo e repita a troca da senha.' : error.message)
      setS1(''); setS2(''); avisar('Senha alterada.', 'ok'); aoGravar && aoGravar() } catch (x) { setErr(x.message) } finally { setOcupado(false) } }
  return (<form className="form" style={{ gridTemplateColumns: '1fr' }} onSubmit={enviar}>
    <label><span>Nova senha</span><input type="password" autoComplete="new-password" required minLength={10} value={s1} onChange={(e) => setS1(e.target.value)} /><small>Ao menos 10 caracteres, com letras e números.</small></label>
    <label><span>Repita a nova senha</span><input type="password" autoComplete="new-password" required minLength={10} value={s2} onChange={(e) => setS2(e.target.value)} /></label>
    <Erro msg={err} /><div className="form-acoes"><button disabled={ocupado}>{ocupado ? 'Gravando…' : rotulo}</button></div></form>)
}

// ativar ou desativar a segunda etapa na própria conta
export function DuasEtapas({ onClose }) {
  const [fs, setFs] = useState(null); const [novo, setNovo] = useState(null); const [senha, setSenha] = useState(false); const [cod, setCod] = useState(''); const [err, setErr] = useState(null); const [ocupado, setOcupado] = useState(false)
  const carregar = async () => { const { data, error } = await sb.auth.mfa.listFactors(); if (error) setErr(error.message); else setFs(data.all || []) }
  useEffect(() => { carregar() }, [])
  const ativo = (fs || []).find((f) => f.factor_type === 'totp' && f.status === 'verified')
  const iniciar = async () => { setErr(null); setOcupado(true)
    try { for (const f of (fs || []).filter((x) => x.status !== 'verified')) await sb.auth.mfa.unenroll({ factorId: f.id })   // sobras de tentativas não concluídas
      const { data, error } = await sb.auth.mfa.enroll({ factorType: 'totp', friendlyName: 'EAR ' + new Date().toISOString().slice(0, 16) }); if (error) throw new Error(error.message)
      setNovo(data); setCod('') } catch (x) { setErr(/not enabled|disabled/i.test(x.message) ? 'A verificação em duas etapas está desligada no painel do Supabase deste projeto (Authentication › Multi-Factor). Ligue lá a opção de aplicativo autenticador (TOTP) e tente de novo.' : x.message) } finally { setOcupado(false) } }
  const confirmarCod = async (e) => { e.preventDefault(); setErr(null); setOcupado(true)
    try { await verificar(novo.id, cod); avisar('Verificação em duas etapas ativada. No próximo login o sistema pede o código.', 'ok'); setNovo(null); await carregar() } catch (x) { setErr(x.message) } finally { setOcupado(false) } }
  const desativar = async () => { if (!(await confirmar('A sua conta volta a entrar só com a senha.', { titulo: 'Desativar a segunda etapa', ok: 'Desativar', perigo: true }))) return
    setErr(null); const { error } = await sb.auth.mfa.unenroll({ factorId: ativo.id }); if (error) setErr(error.message); else { avisar('Segunda etapa desativada.', 'ok'); await carregar() } }
  return (<Modal titulo="Segurança da conta" onClose={onClose}>
    <h4 style={{ margin: '0 0 6px' }}>Verificação em duas etapas</h4>
    {!fs && !err && <Carregando />}
    {fs && !novo && (ativo
      ? <><p className="aviso">Ativada nesta conta. A cada login o sistema pede o código do aplicativo autenticador.</p>
        <div className="form-acoes"><button className="sec" onClick={onClose}>Fechar</button><button className="perigo" onClick={desativar}>Desativar</button></div></>
      : <><p>Além da senha, o login passa a pedir um código de 6 dígitos gerado no seu celular. Recomendado para diretor e financeiro, que aprovam e pagam.</p>
        <p className="nota">Você precisa de um aplicativo autenticador no celular (Google Authenticator, Microsoft Authenticator, Authy ou outro).</p>
        <div className="form-acoes"><button className="sec" onClick={onClose}>Agora não</button><button disabled={ocupado} onClick={iniciar}>{ocupado ? 'Preparando…' : 'Ativar'}</button></div></>)}
    {novo && <form className="form" style={{ gridTemplateColumns: '1fr' }} onSubmit={confirmarCod}>
      <p>1. No aplicativo autenticador, adicione uma conta lendo este código:</p>
      <img src={novo.totp.qr_code} alt="Código QR para o aplicativo autenticador" style={{ width: 190, height: 190, background: '#fff', padding: 8, borderRadius: 8, justifySelf: 'center' }} />
      <p className="nota">Não consegue ler? Digite a chave manualmente: <code style={{ wordBreak: 'break-all' }}>{novo.totp.secret}</code></p>
      <label><span>2. Digite o código de 6 dígitos que o aplicativo mostra</span><input inputMode="numeric" autoComplete="one-time-code" required pattern="[0-9 ]{6,7}" value={cod} onChange={(e) => setCod(e.target.value)} aria-label="Código de verificação" /></label>
      <div className="form-acoes"><button type="button" className="sec" onClick={() => setNovo(null)}>Cancelar</button><button disabled={ocupado}>{ocupado ? 'Conferindo…' : 'Confirmar e ativar'}</button></div></form>}
    <Erro msg={err} />
    {!novo && <><h4 style={{ margin: '18px 0 6px' }}>Senha</h4>
      {senha ? <NovaSenha rotulo="Trocar a senha" aoGravar={() => setSenha(false)} /> : <div className="form-acoes"><button className="sec" onClick={() => setSenha(true)}>Trocar senha</button></div>}</>}
  </Modal>)
}
