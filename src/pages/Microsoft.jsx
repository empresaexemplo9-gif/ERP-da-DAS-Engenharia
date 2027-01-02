// Microsoft 365 — vínculo da EAR com a conta Microsoft da empresa.
// Quem tem acesso total informa o aplicativo cadastrado na Microsoft e liga os serviços; cada pessoa conecta a própria
// conta uma vez por navegador. A partir daí o menu "Microsoft" do cabeçalho de todas as telas salva a planilha no
// OneDrive/SharePoint, envia por e-mail, agenda no calendário, publica no Teams e cria tarefas. O que entra na EAR (aba
// Receber) e o que roda no servidor (aba Servidor e avisos) ficam em ./MicrosoftMais.jsx. Ver docs/microsoft-365.md.
import { useEffect, useState } from 'react'
import { useApp } from '../App'
import { sb, q } from '../lib/sb'
import { useDados, Erro, Selo, Carregando, avisar, confirmar, tentar, dataHora } from '../lib/util'
import { SERVICOS, ligadoPorPadrao, emailValido, GUID, DIRETORIO, lerConfig, escoposDe, enderecoDeRetorno, retornoDaEntrada, entradaMicrosoft, limparPasta, sdk, usar, conectar, desconectar, contaConectada, contaConhecida, aoMudarConta } from '../lib/ms'
import { IconeMicrosoft } from '../lib/MenuMicrosoft'
import { ConfigTarefas, Receber, Servidor } from './MicrosoftMais'
import { abasDe, abaValida, SemAbas } from '../lib/ferramentas'

const NOME_SERVICO = { onedrive: 'OneDrive / SharePoint', email: 'E-mail (Outlook)', calendario: 'Calendário (Outlook)', teams: 'Teams', conta: 'Conta', tarefas: 'Tarefas (To Do e Planner)', entrada: 'Receber da Microsoft',
  tarefa: 'Tarefa (To Do e Planner)', excel: 'Excel (planilha fixa)', automatico: 'Automático (servidor)' }
// o que aparece no registro de envios
const TIPOS_DE_ENVIO = ['onedrive', 'excel', 'email', 'calendario', 'teams', 'tarefa', 'automatico']
const copiar = (t, msg) => navigator.clipboard.writeText(t).then(() => avisar(msg, 'ok'), () => avisar('Não foi possível copiar. Selecione o texto e copie.'))
const Copiavel = ({ texto, rotulo }) => <span className="ms-copia"><code>{texto}</code><button type="button" className="link" onClick={() => copiar(texto, `${rotulo} copiado.`)}>Copiar</button></span>
const erroDeRede = (e) => (/Failed to fetch|NetworkError|Load failed/i.test(e.message) ? 'Sem conexão. Verifique a internet e tente de novo.' : e.message)

// ---------- Minha conexão
function MinhaConexao({ cfg, eu, consulta, edita }) {
  const [conta, setConta] = useState(() => contaConhecida(eu)); const [ocupado, setOcupado] = useState(null); const [teste, setTeste] = useState(null)
  useEffect(() => aoMudarConta(setConta), [])
  useEffect(() => { if (cfg) { sdk().catch(() => null); contaConectada(cfg, eu).catch(() => setConta(null)) } }, [cfg?.clientId, cfg?.tenant])
  if (!cfg) return <section className="bloco"><div className="bloco-topo"><h3>Minha conexão</h3><Selo tom="alerta">não configurado</Selo></div>
    <p>O vínculo com a Microsoft 365 ainda não foi configurado para a empresa.</p>
    <p className="nota">{edita ? 'Abra a aba Configuração, informe o aplicativo cadastrado na Microsoft e grave. O passo a passo está lá.' : 'Quem tem acesso total (presidência ou diretoria) configura em Microsoft 365 → Configuração. Depois disso, conecte aqui a sua conta.'}</p></section>
  const rodar = (rotulo, f) => async () => { if (ocupado) return; setOcupado(rotulo); try { await f() } catch (e) { avisar(erroDeRede(e)) } finally { setOcupado(null) } }
  const ligar = rodar('Conectando…', async () => { setTeste(null); const c = await conectar(cfg, eu); avisar(`Conta ${c.conta} conectada.`, 'ok') })
  const desligar = rodar('Desconectando…', async () => {
    if (!(await confirmar('A conexão com a Microsoft é apagada deste navegador e o vínculo sai da lista da empresa. A sua conta Microsoft continua aberta nas outras abas e programas.', { titulo: 'Desconectar a conta Microsoft', ok: 'Desconectar' }))) return
    await desconectar(cfg, eu); setTeste(null); avisar('Conta Microsoft desconectada deste navegador.', 'ok') })
  const testar = rodar('Testando…', async () => { const { m } = await usar(cfg, eu); setTeste(await m.testar(cfg)) })
  const ligados = SERVICOS.filter((s) => cfg.servicos[s.k])
  return (<>
    <section className="bloco"><div className="bloco-topo"><h3>Minha conexão</h3>
      {!cfg.ativo ? <Selo tom="alerta">vínculo desligado pela empresa</Selo> : conta === undefined ? <Selo>conferindo…</Selo> : conta ? <Selo tom="ok">conectada</Selo> : <Selo tom="alerta">não conectada</Selo>}</div>
      {conta ? <p>Conectado como <b>{conta.conta}</b>{conta.nome ? ` (${conta.nome})` : ''}. Tudo o que você enviar pela EAR sai no seu nome, com as permissões que a sua conta já tem na Microsoft.</p>
        : <p>Conecte a sua conta Microsoft da empresa. Abre uma janela da Microsoft para você escolher a conta e autorizar, de uma vez, os serviços abaixo. A senha é digitada na Microsoft; a EAR não a vê nem a guarda.</p>}
      {consulta ? <p className="nota">O seu acesso é somente de consulta: o envio pela Microsoft fica disponível para quem lança.</p>
        : <div className="linha">
          {!conta && <button data-grava onClick={ligar} disabled={!!ocupado || conta === undefined || !cfg.ativo}><IconeMicrosoft /> {ocupado === 'Conectando…' ? ocupado : 'Conectar a conta Microsoft'}</button>}
          {conta && <button data-grava onClick={testar} disabled={!!ocupado}>{ocupado === 'Testando…' ? ocupado : 'Testar os serviços'}</button>}
          {conta && <button data-grava className="sec" onClick={ligar} disabled={!!ocupado}>Trocar de conta</button>}
          {conta && <button data-grava className="sec" onClick={desligar} disabled={!!ocupado}>Desconectar</button>}
        </div>}
      <p className="nota">A conexão fica guardada neste navegador e só vale para o seu usuário da EAR: ao sair da EAR, ela é apagada daqui. Em outro computador ou navegador, conecte de novo.</p>
    </section>
    {teste && <section className="bloco"><div className="bloco-topo"><h3>Resultado do teste</h3></div>
      <table><thead><tr><th style={{ width: '26%' }}>Serviço</th><th style={{ width: 120 }}>Situação</th><th>Detalhe</th></tr></thead>
        <tbody>{teste.map((t) => <tr key={t.k}><td>{NOME_SERVICO[t.k]}</td><td><Selo tom={t.ok ? 'ok' : 'ruim'}>{t.ok ? 'funcionando' : 'falhou'}</Selo></td><td>{t.texto}</td></tr>)}</tbody></table>
      <p className="nota">O teste só consulta a sua conta: não envia e-mail, não grava arquivo e não publica nada.</p></section>}
    <section className="bloco"><div className="bloco-topo"><h3>O que a conexão libera</h3></div>
      <table><thead><tr><th style={{ width: '26%' }}>Serviço</th><th>O que a EAR faz</th><th style={{ width: '30%' }}>Onde usar</th></tr></thead>
        <tbody>{ligados.map((s) => <tr key={s.k}><td><b>{s.nome}</b></td><td>{s.faz}{s.k === 'onedrive' && <><br /><small className="nota">Destino: {cfg.destino === 'canal' ? `arquivos do canal ${cfg.equipe.nome} › ${cfg.canal.nome}` : 'o seu OneDrive'}, pasta {cfg.pasta}/obra/tela.</small></>}
          {s.k === 'teams' && <><br /><small className="nota">{cfg.canal ? `Canal: ${cfg.equipe.nome} › ${cfg.canal.nome}.` : 'Falta a empresa escolher o canal, em Configuração.'}</small></>}</td>
          <td>{s.k === 'entrada' ? <>Aba <b>Receber</b>, nesta tela</> : <>Botão <b>Microsoft</b>, no alto de todas as telas</>}</td></tr>)}
        {!ligados.length && <tr><td colSpan={3} className="vazio">Nenhum serviço ligado pela empresa.</td></tr>}</tbody></table>
    </section>
  </>)
}

// ---------- Configuração da empresa (só quem tem acesso total grava)
const EM_BRANCO = { ativo: true, clientId: '', tenant: '', servicos: Object.fromEntries(SERVICOS.map((s) => [s.k, ligadoPorPadrao(s)])), pasta: 'EAR', destino: 'pessoal', equipe: null, canal: null, escopos: [],
  plano: null, balde: null, tarefas: 'todo', caixa: '' }
function Configuracao({ linha, cfg, eu, recarregar, recarregarApp }) {
  const [f, setF] = useState(() => (cfg ? { ...cfg } : { ...EM_BRANCO, ...(linha?.valor && typeof linha.valor === 'object' ? { clientId: linha.valor.clientId || '', tenant: linha.valor.tenant || '' } : {}) }))
  const [extras, setExtras] = useState(() => (cfg?.escopos || []).join(' ')); const [gravando, setGravando] = useState(false)
  const [equipes, setEquipes] = useState(null); const [canais, setCanais] = useState(null); const [buscando, setBuscando] = useState(null)
  const [entrada, setEntrada] = useState(null)
  useEffect(() => { entradaMicrosoft().then(setEntrada) }, [])
  const up = (k, v) => setF((x) => ({ ...x, [k]: v }))
  const rascunho = () => ({ ...f, clientId: f.clientId.trim(), tenant: f.tenant.trim(), pasta: limparPasta(f.pasta) || 'EAR', escopos: [...new Set(extras.split(/[\s,;]+/).filter(Boolean))], destino: f.destino === 'canal' && f.canal ? 'canal' : 'pessoal',
    tarefas: f.tarefas === 'planner' && f.plano && f.balde ? 'planner' : 'todo', caixa: String(f.caixa || '').trim().toLowerCase() })
  const valido = GUID.test(f.clientId.trim()) && DIRETORIO.test(f.tenant.trim())
  const previa = lerConfig(rascunho())   // como a configuração fica depois de gravada (null enquanto os dois IDs não estão no formato)
  const mudou = JSON.stringify(previa) !== JSON.stringify(cfg)
  const gravar = async (e) => {
    e.preventDefault(); const v = rascunho()
    if (!GUID.test(v.clientId)) return avisar('O ID do aplicativo (cliente) tem o formato 00000000-0000-0000-0000-000000000000. Copie do cadastro do aplicativo na Microsoft.')
    if (!DIRETORIO.test(v.tenant)) return avisar('O ID do diretório (locatário) tem o formato 00000000-0000-0000-0000-000000000000, ou é o domínio da empresa na Microsoft (exemplo: empresa.onmicrosoft.com).')
    const ruim = v.escopos.find((x) => !/^[A-Za-z0-9._:/-]{3,120}$/.test(x)); if (ruim) return avisar(`“${ruim}” não é um nome de permissão válido. Use o nome como aparece na Microsoft, por exemplo Sites.ReadWrite.All.`)
    if (v.caixa && !emailValido(v.caixa)) return avisar('A caixa da empresa precisa ser um endereço de e-mail, por exemplo ear@empresa.com.br. Deixe em branco se não for usar a parte do servidor.')
    if (v.servicos.teams && !v.canal && !(await confirmar('O Teams está ligado, mas ainda não há equipe e canal escolhidos. O botão “Publicar no Teams” só aparece depois que o canal for escolhido.', { titulo: 'Gravar sem o canal do Teams', ok: 'Gravar assim mesmo' }))) return
    setGravando(true)
    await tentar(async () => { if (linha) await q(sb.from('regras').update({ valor: v }).eq('id', linha.id)); else await q(sb.from('regras').insert({ chave: 'microsoft', valor: v })) },
      () => { recarregar(); recarregarApp && recarregarApp() }, 'Configuração da Microsoft gravada.')
    setGravando(false)
  }
  const remover = async () => {
    if (!(await confirmar('A configuração da Microsoft é apagada e o botão Microsoft some de todas as telas. As contas vinculadas e o registro de envios continuam guardados. O aplicativo cadastrado na Microsoft não é alterado.', { titulo: 'Remover o vínculo com a Microsoft', ok: 'Remover', perigo: true }))) return
    tentar(() => q(sb.from('regras').delete().eq('id', linha.id)), () => { recarregar(); recarregarApp && recarregarApp() }, 'Vínculo com a Microsoft removido.')
  }
  // equipes e canais vêm da conta Microsoft de quem está configurando (a pessoa precisa participar da equipe)
  const comTeams = () => ({ ...cfg, servicos: { ...cfg.servicos, teams: true } })
  const buscarEquipes = async () => { setBuscando('equipes'); try { const c = comTeams(); const { m } = await usar(c, eu); setEquipes(await m.equipes(c)) } catch (e) { avisar(erroDeRede(e)) } finally { setBuscando(null) } }
  const escolherEquipe = async (id) => {
    const t = (equipes || []).find((x) => x.id === id) || null; setF((x) => ({ ...x, equipe: t && { id: t.id, nome: t.nome }, canal: null, destino: 'pessoal' })); setCanais(null); if (!t) return
    setBuscando('canais'); try { const c = comTeams(); const { m } = await usar(c, eu); setCanais(await m.canais(c, id)) } catch (e) { avisar(erroDeRede(e)) } finally { setBuscando(null) } }
  const escolherCanal = (id) => { const c = (canais || []).find((x) => x.id === id) || null; setF((x) => ({ ...x, canal: c && { id: c.id, nome: c.nome }, destino: c ? x.destino : 'pessoal' })) }
  const permissoes = previa ? escoposDe(previa) : escoposDe({ ...EM_BRANCO, servicos: f.servicos })
  const retorno = enderecoDeRetorno()
  return (<>
    <form className="bloco" onSubmit={gravar}><div className="bloco-topo"><h3>Aplicativo da empresa na Microsoft</h3>{cfg ? <Selo tom={cfg.ativo ? 'ok' : 'alerta'}>{cfg.ativo ? 'vínculo ligado' : 'vínculo desligado'}</Selo> : <Selo tom="alerta">não configurado</Selo>}</div>
      <p className="nota">Os dois identificadores vêm do cadastro do aplicativo no portal da Microsoft (passo a passo abaixo). Eles não são segredo: esta conexão não usa senha de aplicativo, e a senha de cada pessoa é digitada só na Microsoft.</p>
      <div className="form">
        <label><span>ID do aplicativo (cliente) *</span><input data-edita value={f.clientId} onChange={(e) => up('clientId', e.target.value)} placeholder="00000000-0000-0000-0000-000000000000" spellCheck={false} autoComplete="off" required /></label>
        <label><span>ID do diretório (locatário) *</span><input data-edita value={f.tenant} onChange={(e) => up('tenant', e.target.value)} placeholder="00000000-0000-0000-0000-000000000000" spellCheck={false} autoComplete="off" required />
          <small>Com o ID do diretório, só contas da empresa conectam.</small></label>
        <label><span>Pasta dos arquivos</span><input data-edita value={f.pasta} onChange={(e) => up('pasta', e.target.value)} maxLength={120} /><small>Dentro dela a EAR cria uma pasta por obra e por tela.</small></label>
        <label><span>Situação</span><select data-edita value={f.ativo ? 's' : 'n'} onChange={(e) => up('ativo', e.target.value === 's')}><option value="s">Ligado: o botão Microsoft aparece nas telas</option><option value="n">Desligado: guarda a configuração, sem o botão</option></select></label>
      </div>
      <div className="ms-servicos">{SERVICOS.map((s) => <label key={s.k} className="linha"><input data-edita type="checkbox" checked={!!f.servicos[s.k]} onChange={(e) => up('servicos', { ...f.servicos, [s.k]: e.target.checked })} />
        <span><b>{s.nome}</b><small>{s.faz}</small></span></label>)}</div>
      <div className="form">
        <label className="cheio"><span>Permissões adicionais (opcional)</span><input data-edita value={extras} onChange={(e) => setExtras(e.target.value)} placeholder="Exemplo: Sites.ReadWrite.All Tasks.ReadWrite" spellCheck={false} />
          <small>Para liberar outros serviços do Microsoft Graph no futuro sem mexer no sistema: informe os nomes das permissões delegadas, separados por espaço. Elas passam a ser pedidas na conexão de cada pessoa.</small></label>
      </div>
      <div className="ms-teams">
        <b>Canal do Teams</b>
        {!cfg ? <p className="nota">Grave os dois identificadores e conecte a sua conta; depois volte aqui para escolher a equipe e o canal.</p> : <>
          <p className="nota">Atual: {f.equipe && f.canal ? <b>{f.equipe.nome} › {f.canal.nome}</b> : 'nenhum canal escolhido'}. A lista traz as equipes de que a sua conta Microsoft participa.</p>
          <div className="linha">
            <button type="button" data-grava className="sec" onClick={buscarEquipes} disabled={!!buscando}>{buscando === 'equipes' ? 'Buscando…' : equipes ? 'Atualizar a lista de equipes' : 'Buscar minhas equipes'}</button>
            {equipes && <select data-edita value={f.equipe?.id || ''} onChange={(e) => escolherEquipe(e.target.value)} aria-label="Equipe do Teams"><option value="">Escolha a equipe…</option>
              {f.equipe && !equipes.some((t) => t.id === f.equipe.id) && <option value={f.equipe.id}>{f.equipe.nome}</option>}{equipes.map((t) => <option key={t.id} value={t.id}>{t.nome}</option>)}</select>}
            {buscando === 'canais' && <span className="nota">Buscando os canais…</span>}
            {canais && <select data-edita value={f.canal?.id || ''} onChange={(e) => escolherCanal(e.target.value)} aria-label="Canal do Teams"><option value="">Escolha o canal…</option>
              {canais.map((c) => <option key={c.id} value={c.id}>{c.nome}{c.tipo === 'private' ? ' (privado)' : c.tipo === 'shared' ? ' (compartilhado)' : ''}</option>)}</select>}
            {f.canal && <button type="button" data-grava className="link" onClick={() => setF((x) => ({ ...x, equipe: null, canal: null, destino: 'pessoal' }))}>Limpar</button>}
          </div>
          {equipes && !equipes.length && <p className="nota">A sua conta Microsoft não participa de nenhuma equipe do Teams.</p>}
          <label className="linha"><span>Onde salvar as planilhas</span><select data-edita value={f.destino === 'canal' && f.canal ? 'canal' : 'pessoal'} onChange={(e) => up('destino', e.target.value)} disabled={!f.canal}>
            <option value="pessoal">No OneDrive de quem salvou</option><option value="canal">Nos arquivos do canal (SharePoint da equipe), à vista de todos do canal</option></select></label>
        </>}
      </div>
      <ConfigTarefas f={f} setF={setF} cfg={cfg} eu={eu} />
      <div className="form">
        <label className="cheio"><span>Caixa da empresa para a parte do servidor (opcional)</span><input data-edita type="email" value={f.caixa || ''} onChange={(e) => up('caixa', e.target.value)} placeholder="ear@empresa.com.br" spellCheck={false} autoComplete="off" maxLength={254} />
          <small>É por ela que saem os e-mails automáticos (resumo diário, link do checklist) e é nela que a EAR avisa quando chega e-mail novo. Só funciona depois dos passos da aba Servidor e avisos.</small></label>
      </div>
      <div className="form-acoes">
        {linha && <button type="button" data-grava className="link perigo" onClick={remover}>Remover o vínculo</button>}
        <button data-grava disabled={gravando || !valido || !mudou}>{gravando ? 'Gravando…' : 'Gravar a configuração'}</button></div>
      {linha && <p className="nota">Última alteração por {linha.por || '—'} em {dataHora(linha.em)}. Toda alteração fica na auditoria.</p>}
    </form>

    <section className="bloco"><div className="bloco-topo"><h3>Como cadastrar o aplicativo na Microsoft</h3></div>
      <p className="nota">Feito uma vez, por um administrador do Microsoft 365 da empresa, em <b>entra.microsoft.com</b> (Microsoft Entra). Leva cerca de dez minutos.</p>
      <ol className="ms-passos">
        <li>Abra <b>Registros de aplicativo</b> (App registrations; a busca no alto do portal encontra) e clique em <b>Novo registro</b>.</li>
        <li>Nome: <b>EAR DAS Engenharia</b>. Em “Tipos de conta com suporte”, escolha <b>Somente contas neste diretório organizacional</b> (locatário único).</li>
        <li>Em “URI de redirecionamento”, escolha a plataforma <b>Aplicativo de página única (SPA)</b> e informe exatamente este endereço: <Copiavel texto={retorno} rotulo="Endereço de retorno" /></li>
        <li>Clique em <b>Registrar</b>. Na página do aplicativo, copie o <b>ID do aplicativo (cliente)</b> e o <b>ID do diretório (locatário)</b> para os campos acima e grave.</li>
        <li>Em <b>Permissões de API → Adicionar uma permissão → Microsoft Graph → Permissões delegadas</b>, marque as permissões dos serviços ligados acima:
          <span className="ms-escopos">{permissoes.map((x) => <code key={x}>{x}</code>)}<button type="button" className="link" onClick={() => copiar(permissoes.join(' '), 'Lista de permissões copiada.')}>Copiar a lista</button></span></li>
        <li>Ainda em Permissões de API, clique em <b>Conceder consentimento do administrador</b>. Assim ninguém precisa aprovar as permissões ao conectar; se a empresa bloqueia o consentimento de usuários, este passo é obrigatório.</li>
        <li>A conexão das pessoas não usa segredo de cliente. O segredo só é criado para a entrada com Microsoft (abaixo) ou para a parte do servidor (aba Servidor e avisos).</li>
      </ol>
      <p className="nota">Estas permissões são <b>delegadas</b>: a EAR só faz, em nome de cada pessoa, o que a conta dela já pode fazer na Microsoft. Ao mudar os serviços ligados, a lista do passo 5 muda junto. A parte do servidor, opcional, usa permissões de aplicativo e tem passo a passo próprio na aba Servidor e avisos.</p>
    </section>

    <section className="bloco"><div className="bloco-topo"><h3>Entrar na EAR com a conta Microsoft</h3>{entrada === null ? <Selo>conferindo…</Selo> : entrada ? <Selo tom="ok">ligado</Selo> : <Selo>desligado</Selo>}</div>
      <p>{entrada ? 'O botão “Entrar com Microsoft” está na tela de entrada.' : 'Opcional. Ligado, a tela de entrada ganha o botão “Entrar com Microsoft”, ao lado do e-mail e senha.'} Quem entra pela primeira vez com a conta Microsoft fica aguardando a liberação do setor e das obras, como qualquer conta nova.</p>
      <ol className="ms-passos">
        <li>No mesmo aplicativo, em <b>Autenticação → Adicionar uma plataforma → Web</b>, informe este endereço: <Copiavel texto={retornoDaEntrada()} rotulo="Endereço de retorno da entrada" /></li>
        <li>Em <b>Certificados e segredos → Novo segredo do cliente</b>, crie o segredo e copie o campo <b>Valor</b> (ele aparece uma única vez). Anote o vencimento: ao vencer, a entrada com Microsoft para até o segredo ser trocado.</li>
        <li>No <b>Manifesto</b> do aplicativo, inclua a declaração opcional <code>xms_edov</code> (e <code>email</code>) no token de identificação. É ela que garante à plataforma que o e-mail informado pela Microsoft foi verificado; sem ela, não ligue a entrada.</li>
        <li>A Drap liga o provedor no painel do serviço de contas da plataforma (Supabase → Authentication → Sign In / Providers → Azure), com o ID do aplicativo, o Valor do segredo e o endereço <code>https://login.microsoftonline.com/ID-do-diretório</code>. O segredo é digitado direto nesse painel: não vai por conversa, e-mail nem para o código.</li>
      </ol>
      <p className="nota">A conta criada com e-mail e senha continua valendo. O convite por link e a verificação em duas etapas da EAR seguem iguais.</p>
    </section>
  </>)
}

// ---------- Contas vinculadas (quem tem acesso total)
function Contas() {
  const { dados, erro } = useDados(async () => { const [c, p] = await Promise.all([q(sb.from('microsoft_contas').select('*').order('vinculada_em', { ascending: false })), q(sb.from('perfis').select('user_id, nome, email'))])
    return c.map((x) => ({ ...x, pessoa: p.find((y) => y.user_id === x.user_id) })) }, [])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  return <section className="bloco"><div className="bloco-topo"><h3>Contas vinculadas</h3><Selo>{dados.length}</Selo></div>
    <table><thead><tr><th>Pessoa na EAR</th><th>Conta Microsoft</th><th>Nome na Microsoft</th><th>Vinculada em</th></tr></thead>
      <tbody>{dados.map((c) => <tr key={c.user_id}><td>{c.pessoa?.nome || c.pessoa?.email || '—'}</td><td>{c.conta}</td><td>{c.nome || '—'}</td><td>{dataHora(c.vinculada_em)}</td></tr>)}
        {!dados.length && <tr><td colSpan={4} className="vazio">Ninguém conectou a conta Microsoft ainda.</td></tr>}</tbody></table>
    <p className="nota">Cada pessoa conecta e desconecta a própria conta, em Minha conexão. Para cortar o acesso de alguém de imediato, o administrador do Microsoft 365 revoga as sessões da pessoa (ou o aplicativo) no portal da Microsoft.</p>
  </section>
}

// ---------- Envios (cada um vê os seus; quem tem acesso total vê todos)
function Envios({ todos }) {
  const [servico, setServico] = useState('')
  const { dados, erro } = useDados(async () => { let c = sb.from('microsoft_envios').select('*, obras(codigo)').order('em', { ascending: false }).limit(300); if (servico) c = c.eq('servico', servico); return q(c) }, [servico])
  if (erro) return <Erro msg={erro} />
  return <section className="bloco"><div className="bloco-topo"><h3>{todos ? 'Envios pela Microsoft' : 'Meus envios pela Microsoft'}</h3>
    <select value={servico} onChange={(e) => setServico(e.target.value)} aria-label="Serviço"><option value="">Todos os serviços</option>{TIPOS_DE_ENVIO.map((k) => <option key={k} value={k}>{NOME_SERVICO[k]}</option>)}</select></div>
    {!dados ? <Carregando /> : <table><thead><tr><th>Quando</th>{todos && <th>Quem</th>}<th>Serviço</th><th>Tela</th><th>Obra</th><th>Destino</th><th>Arquivo</th></tr></thead>
      <tbody>{dados.map((e) => <tr key={e.id}><td>{dataHora(e.em)}</td>{todos && <td>{e.quem}</td>}<td>{NOME_SERVICO[e.servico] || e.servico}</td><td>{e.tela || '—'}</td><td>{e.obras?.codigo || '—'}</td><td>{e.destino || '—'}</td>
        <td>{/^https:\/\//i.test(e.link || '') ? <a href={e.link} target="_blank" rel="noopener noreferrer">{e.arquivo || 'abrir'}</a> : e.arquivo || '—'}</td></tr>)}
        {!dados.length && <tr><td colSpan={todos ? 7 : 6} className="vazio">Nenhum envio registrado.</td></tr>}</tbody></table>}
    <p className="nota">Registro do que saiu da plataforma pela Microsoft: não se altera nem se apaga. Mostra os 300 mais recentes.</p>
  </section>
}

export default function Microsoft() {
  const { eu, eh, consulta, recarregarApp } = useApp(); const edita = eh('diretor') && !consulta
  const [abaEsc, setAba] = useState('conexao')
  const { dados, erro, recarregar } = useDados(() => q(sb.from('regras').select('*').eq('chave', 'microsoft').is('obra_id', null)), [])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const linha = dados[0] || null; const cfg = lerConfig(linha?.valor)
  const abas = abasDe('microsoft', { receber: !!(cfg?.ativo && cfg.servicos.entrada), config: eh('diretor'), contas: eh('diretor'), servidor: eh('diretor') }); const aba = abaValida(abas, abaEsc)
  if (!abas.length) return <SemAbas />
  return (<>
    <p className="nota">Vínculo da EAR com a Microsoft 365 da empresa. Uma conexão por pessoa libera, ao mesmo tempo, OneDrive e SharePoint (com o Excel), Outlook (e-mail e calendário), Teams e tarefas (To Do e Planner), pelo botão <b>Microsoft</b> no alto de todas as telas. O que vem da Microsoft para a EAR entra pela aba Receber.</p>
    <div className="abas">{abas.map(([id, l]) => <button key={id} className={aba === id ? 'ativo' : ''} onClick={() => setAba(id)}>{l}</button>)}</div>
    {aba === 'conexao' && <MinhaConexao cfg={cfg} eu={eu} consulta={consulta} edita={edita} />}
    {aba === 'config' && eh('diretor') && <Configuracao key={linha ? linha.id + linha.em : 'novo'} linha={linha} cfg={cfg} eu={eu} recarregar={recarregar} recarregarApp={recarregarApp} />}
    {aba === 'contas' && eh('diretor') && <Contas />}
    {aba === 'receber' && cfg?.ativo && cfg.servicos.entrada && <Receber cfg={cfg} eu={eu} />}
    {aba === 'servidor' && eh('diretor') && <Servidor cfg={cfg} edita={edita} />}
    {aba === 'envios' && <Envios todos={eh('diretor')} />}
  </>)
}
