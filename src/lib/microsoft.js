// Vínculo com a Microsoft 365 — parte pesada, baixada só quando alguém usa (ver ./ms.js).
// Usa os SDKs oficiais: MSAL (conexão da conta no navegador, código de autorização com PKCE, sem senha de aplicativo)
// e Microsoft Graph (OneDrive/SharePoint, Excel, Outlook, calendário, Teams, To Do e Planner). Uma única conexão autoriza todos os serviços
// ligados pela empresa, e cada chamada reaproveita a mesma credencial.
import { PublicClientApplication, InteractionRequiredAuthError } from '@azure/msal-browser'
import { Client, ResponseType } from '@microsoft/microsoft-graph-client'
import { escoposDe, enderecoDeRetorno, limparNome, limparPasta } from './ms'

// ---------- conexão (MSAL)
let pca = null; let chave = ''
async function aplicativo(cfg) {
  const k = cfg.clientId + '|' + cfg.tenant
  if (pca && chave === k) return pca
  const novo = new PublicClientApplication({
    auth: { clientId: cfg.clientId, authority: `https://login.microsoftonline.com/${cfg.tenant}`, redirectUri: enderecoDeRetorno() },
    // guardada no navegador para a pessoa não reconectar a cada aba; ./ms.js limita a conexão ao usuário da EAR que a fez
    cache: { cacheLocation: 'localStorage' },
    // a janela fica aberta enquanto a pessoa digita senha e código de verificação: cinco minutos de espera
    system: { popupBridgeTimeout: 300000 },
  })
  await novo.initialize()
  pca = novo; chave = k
  return pca
}
const ativa = (p) => { const a = p.getActiveAccount() || p.getAllAccounts()[0] || null; if (a && !p.getActiveAccount()) p.setActiveAccount(a); return a }
const resumo = (a) => (a ? { conta: a.username || '', nome: a.name || '', diretorio: a.tenantId || '', id: a.localAccountId || '' } : null)

export async function contaAtual(cfg) { return resumo(ativa(await aplicativo(cfg))) }
export async function conectar(cfg) {
  const p = await aplicativo(cfg)
  const r = await p.loginPopup({ scopes: escoposDe(cfg), prompt: 'select_account', overrideInteractionInProgress: true }).catch((e) => { throw new Error(traduzir(e), { cause: e }) })
  p.setActiveAccount(r.account); concedidos = r.scopes || []; pedeJanela = false
  return resumo(r.account)
}
// apaga a conexão deste navegador (não encerra a sessão da pessoa na Microsoft, que pode estar em uso em outras abas)
export async function esquecer(cfg) {
  const p = await aplicativo(cfg)
  for (const a of p.getAllAccounts()) await p.clearCache({ account: a }).catch(() => null)
  p.setActiveAccount(null); concedidos = []; pedeJanela = false
}

// A credencial vale cerca de uma hora e é renovada sem a pessoa perceber. Depois de um dia sem uso (ou quando a empresa
// liga um serviço novo, que pede permissão nova), a Microsoft exige a janela de novo. O navegador só deixa abrir janela
// logo depois de um clique; por isso, quando a renovação silenciosa falha, fica anotado em "pedeJanela" e a próxima ação
// abre a janela no próprio clique (ver usar() em ./ms.js), em vez de esperar a tentativa silenciosa e ser bloqueada.
let concedidos = []; let pedeJanela = false
const precisaJanela = (e) => e instanceof InteractionRequiredAuthError || /^(timed_out|monitor_window_timeout|no_account_error|no_tokens_found|silent_sso_error|interaction_required|login_required|consent_required)$/.test(e?.errorCode || '')
export const precisaReconectar = () => pedeJanela
// só a tentativa silenciosa: true quando a credencial está em dia; false quando a próxima ação vai precisar da janela
export async function renovar(cfg) {
  const p = await aplicativo(cfg); const a = ativa(p); if (!a) return false
  try { const r = await p.acquireTokenSilent({ scopes: escoposDe(cfg), account: a }); concedidos = r.scopes || concedidos; pedeJanela = false; return true }
  catch (e) { if (precisaJanela(e)) pedeJanela = true; return false }
}
// abre a janela da Microsoft para a conta já conectada renovar a autorização (chamar direto de um clique)
export async function reconectar(cfg) {
  const p = await aplicativo(cfg); const a = ativa(p); const scopes = escoposDe(cfg)
  const r = await (a ? p.acquireTokenPopup({ scopes, account: a, overrideInteractionInProgress: true }) : p.loginPopup({ scopes, prompt: 'select_account', overrideInteractionInProgress: true })).catch((e) => { throw new Error(traduzir(e), { cause: e }) })
  p.setActiveAccount(r.account); concedidos = r.scopes || concedidos; pedeJanela = false
  return resumo(r.account)
}
async function credencial(cfg) {
  const p = await aplicativo(cfg); const scopes = escoposDe(cfg); const a = ativa(p)
  if (!a) throw new Error('Conecte a sua conta Microsoft primeiro.')
  let r
  try { r = await p.acquireTokenSilent({ scopes, account: a }) }
  catch (e) { if (!precisaJanela(e)) throw e; pedeJanela = true; r = await p.acquireTokenPopup({ scopes, account: a, overrideInteractionInProgress: true }) }
  concedidos = r.scopes || concedidos; pedeJanela = false
  return r.accessToken
}

// ---------- Microsoft Graph
const clientes = new Map()
function graph(cfg) {
  const k = cfg.clientId + '|' + cfg.tenant + '|' + escoposDe(cfg).join(' ')
  if (!clientes.has(k)) clientes.set(k, Client.initWithMiddleware({ authProvider: { getAccessToken: () => credencial(cfg) } }))
  return clientes.get(k)
}
const enc = encodeURIComponent
const caminho = (p) => p.split('/').map(enc).join('/')
// toda chamada passa por aqui: o erro da Microsoft chega à tela em português, com o que fazer
const chamar = (f) => f().catch((e) => { throw new Error(traduzir(e), { cause: e }) })
const escapar = (s) => String(s ?? '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;')
const paragrafos = (t) => String(t ?? '').trim().split(/\n{2,}/).filter(Boolean).map((p) => `<p>${escapar(p).replace(/\n/g, '<br>')}</p>`).join('')
const rodape = (origem) => (origem ? `<p style="color:#6b6558;font-size:12px">Enviado pela EAR · ${escapar(origem)}</p>` : '')
const base64 = (bytes) => { let s = ''; for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000)); return btoa(s) }

export const eu = (cfg) => chamar(() => graph(cfg).api('/me').select('displayName,mail,userPrincipalName').get())

// ----- arquivos: OneDrive de quem envia ou a pasta de arquivos do canal do Teams (SharePoint), conforme a configuração
const pastasDeCanal = new Map()
async function raizDosArquivos(cfg, noCanal) {
  if ((noCanal || cfg.destino === 'canal') && cfg.equipe && cfg.canal) {
    const k = cfg.equipe.id + '|' + cfg.canal.id
    if (!pastasDeCanal.has(k)) {
      const f = await graph(cfg).api(`/teams/${enc(cfg.equipe.id)}/channels/${enc(cfg.canal.id)}/filesFolder`).get()
      pastasDeCanal.set(k, { base: `/drives/${enc(f.parentReference.driveId)}/items/${enc(f.id)}`, onde: `Arquivos do canal ${cfg.equipe.nome} › ${cfg.canal.nome}` })
    }
    return pastasDeCanal.get(k)
  }
  return { base: '/me/drive/root', onde: 'OneDrive' }
}
async function criarPastas(cfg, base, pasta) {
  const partes = pasta.split('/')
  for (let i = 0; i < partes.length; i++) {
    const pai = partes.slice(0, i).join('/')
    try { await graph(cfg).api(pai ? `${base}:/${caminho(pai)}:/children` : `${base}/children`).post({ name: partes[i], folder: {}, '@microsoft.graph.conflictBehavior': 'fail' }) }
    catch (e) { if (e?.statusCode !== 409 && e?.code !== 'nameAlreadyExists') throw e }   // já existe: segue
  }
}
// grava o arquivo em <pasta da empresa>/<pasta>; se já houver um com o mesmo nome, a Microsoft acrescenta um número.
// Com "fixa", o arquivo de mesmo nome é substituído: o endereço continua o mesmo e a Microsoft guarda as versões anteriores
// (histórico de versões do OneDrive/SharePoint). É a planilha fixa do Excel: quem tem o link sempre abre a mais recente.
export function salvarArquivo(cfg, { nome, bytes, tipo, pasta, noCanal = false, fixa = false }) {
  return chamar(async () => {
    const { base, onde } = await raizDosArquivos(cfg, noCanal)
    const dir = limparPasta(`${cfg.pasta}/${pasta || ''}`)
    const ext = (String(nome).match(/\.[A-Za-z0-9]{1,6}$/) || [''])[0]; const arq = (limparNome(String(nome).slice(0, String(nome).length - ext.length)).slice(0, 70) || 'arquivo') + ext
    const enviar = () => graph(cfg).api(`${base}:/${caminho(dir + '/' + arq)}:/content`).query({ '@microsoft.graph.conflictBehavior': fixa ? 'replace' : 'rename' })
      .header('Content-Type', tipo || 'application/octet-stream').put(new Blob([bytes], { type: tipo || 'application/octet-stream' }))
    let item
    try { item = await enviar() } catch (e) { if (e?.statusCode !== 404) throw e; await criarPastas(cfg, base, dir); item = await enviar() }
    return { id: item.id, nome: item.name || arq, link: item.webUrl || '', onde: `${onde} › ${dir}` }
  })
}

// ----- Outlook: e-mail pela caixa de quem envia (fica nos itens enviados da pessoa)
export const LIMITE_ANEXO = 3 * 1024 * 1024
export function enviarEmail(cfg, { para, cc = [], assunto, texto, anexo, origem }) {
  const dest = (l) => l.map((e) => ({ emailAddress: { address: e } }))
  const message = { subject: assunto, body: { contentType: 'HTML', content: paragrafos(texto) + rodape(origem) }, toRecipients: dest(para), ...(cc.length ? { ccRecipients: dest(cc) } : {}),
    ...(anexo ? { attachments: [{ '@odata.type': '#microsoft.graph.fileAttachment', name: anexo.nome, contentType: anexo.tipo, contentBytes: base64(anexo.bytes) }] } : {}) }
  return chamar(() => graph(cfg).api('/me/sendMail').post({ message, saveToSentItems: true }))
}

// ----- Outlook: compromisso no calendário de quem agenda, com convidados e, se pedido, reunião do Teams
export function criarEvento(cfg, { titulo, inicio, fim, convidados = [], texto, online = false, local, origem }) {
  const hora = (d) => d.toISOString().slice(0, 19)   // em UTC: o Outlook mostra no fuso de cada pessoa
  const evento = { subject: titulo, body: { contentType: 'HTML', content: paragrafos(texto) + rodape(origem) }, start: { dateTime: hora(inicio), timeZone: 'UTC' }, end: { dateTime: hora(fim), timeZone: 'UTC' },
    attendees: convidados.map((e) => ({ emailAddress: { address: e }, type: 'required' })), ...(local ? { location: { displayName: local } } : {}),
    ...(online ? { isOnlineMeeting: true, onlineMeetingProvider: 'teamsForBusiness' } : {}) }
  return chamar(async () => { const r = await graph(cfg).api('/me/events').post(evento); return { link: r?.webLink || '', reuniao: r?.onlineMeeting?.joinUrl || '' } })
}

// ----- Teams: equipes e canais de quem configura, e aviso publicado no canal escolhido pela empresa
export const equipes = (cfg) => chamar(async () => ((await graph(cfg).api('/me/joinedTeams').select('id,displayName').get())?.value || []).map((t) => ({ id: t.id, nome: t.displayName })).sort((a, b) => a.nome.localeCompare(b.nome, 'pt-BR')))
export const canais = (cfg, equipeId) => chamar(async () => ((await graph(cfg).api(`/teams/${enc(equipeId)}/channels`).select('id,displayName,membershipType').get())?.value || [])
  .map((c) => ({ id: c.id, nome: c.displayName, tipo: c.membershipType || 'standard' })).sort((a, b) => a.nome.localeCompare(b.nome, 'pt-BR')))
export function publicarNoTeams(cfg, { texto, link, nomeLink, origem }) {
  const content = paragrafos(texto) + (link ? `<p><a href="${escapar(link)}">${escapar(nomeLink || 'Abrir a planilha')}</a></p>` : '') + rodape(origem)
  return chamar(async () => { const r = await graph(cfg).api(`/teams/${enc(cfg.equipe.id)}/channels/${enc(cfg.canal.id)}/messages`).post({ body: { contentType: 'html', content } }); return { link: r?.webUrl || '' } })
}

// ----- tarefas: To Do (lista padrão de quem cria) ou Planner (plano e grupo de tarefas escolhidos pela empresa)
export const planos = (cfg) => chamar(async () => ((await graph(cfg).api('/me/planner/plans').select('id,title').get())?.value || []).map((x) => ({ id: x.id, nome: x.title || '(sem nome)' })).sort((a, b) => a.nome.localeCompare(b.nome, 'pt-BR')))
export const baldes = (cfg, planoId) => chamar(async () => ((await graph(cfg).api(`/planner/plans/${enc(planoId)}/buckets`).select('id,name').get())?.value || []).map((x) => ({ id: x.id, nome: x.name || '(sem nome)' })))
// prazo: "AAAA-MM-DD" ou vazio. O meio-dia em UTC cai no mesmo dia em qualquer fuso do Brasil.
export function criarTarefa(cfg, { titulo, prazo, texto, origem, contaId }) {
  const nota = [String(texto || '').trim(), origem ? `Criada pela EAR · ${origem}` : ''].filter(Boolean).join('\n\n')
  return chamar(async () => {
    if (cfg.tarefas === 'planner' && cfg.plano && cfg.balde) {
      const t = await graph(cfg).api('/planner/tasks').post({ planId: cfg.plano.id, bucketId: cfg.balde.id, title: titulo, ...(prazo ? { dueDateTime: `${prazo}T12:00:00Z` } : {}),
        ...(contaId ? { assignments: { [contaId]: { '@odata.type': '#microsoft.graph.plannerAssignment', orderHint: ' !' } } } : {}) })
      // a descrição do Planner fica em outro recurso e exige a versão atual (If-Match); se falhar, a tarefa já existe e segue sem a descrição
      let comDescricao = !nota
      if (nota) try { const d = await graph(cfg).api(`/planner/tasks/${enc(t.id)}/details`).get()
        await graph(cfg).api(`/planner/tasks/${enc(t.id)}/details`).header('If-Match', d['@odata.etag']).header('Prefer', 'return=representation').patch({ description: nota, previewType: 'description' }); comDescricao = true } catch { /* segue sem a descrição */ }
      return { onde: `Planner › ${cfg.plano.nome} › ${cfg.balde.nome}`, link: '', comDescricao }
    }
    const listas = (await graph(cfg).api('/me/todo/lists').get())?.value || []
    const lista = listas.find((l) => l.wellknownListName === 'defaultList') || listas[0]
    if (!lista) throw new Error('A sua conta não tem lista de tarefas no Microsoft To Do. Abra o To Do uma vez e tente de novo.')
    const t = await graph(cfg).api(`/me/todo/lists/${enc(lista.id)}/tasks`).post({ title: titulo, ...(nota ? { body: { content: nota, contentType: 'text' } } : {}),
      ...(prazo ? { dueDateTime: { dateTime: `${prazo}T12:00:00`, timeZone: 'UTC' } } : {}) })
    return { onde: `To Do › ${lista.displayName || 'Tarefas'}`, link: t?.id ? `https://to-do.office.com/tasks/id/${enc(t.id)}/details` : '', comDescricao: true }
  })
}

// ----- receber: e-mails com anexo da caixa de entrada de quem está conectado, e arquivos do OneDrive ou do canal
const nomeDe = (p) => (p?.emailAddress ? `${p.emailAddress.name || ''} <${p.emailAddress.address || ''}>`.replace(/^ </, '<').trim() : '')
export const emailsComAnexo = (cfg, busca) => chamar(async () => {
  const campos = 'id,subject,from,receivedDateTime,hasAttachments'
  // a busca da Microsoft não combina com filtro nem ordenação: com texto, pede-se "com anexo" na própria busca
  const t = String(busca || '').replace(/["\\]/g, ' ').trim().slice(0, 80)
  const r = t ? await graph(cfg).api('/me/mailFolders/inbox/messages').select(campos).top(40).search(`"hasAttachments:true ${t}"`).get()
    : await graph(cfg).api('/me/mailFolders/inbox/messages').select(campos).top(40).filter('receivedDateTime ge 1900-01-01T00:00:00Z and hasAttachments eq true').orderby('receivedDateTime desc').get()
  return (r?.value || []).filter((m) => m.hasAttachments).map((m) => ({ id: m.id, assunto: m.subject || '(sem assunto)', de: nomeDe(m.from), em: m.receivedDateTime }))
})
// só anexo de arquivo (não imagem do corpo da mensagem, nem item do Outlook anexado)
export const anexosDoEmail = (cfg, id) => chamar(async () => ((await graph(cfg).api(`/me/messages/${enc(id)}/attachments`).select('id,name,contentType,size,isInline').get())?.value || [])
  .filter((a) => /fileAttachment$/.test(a['@odata.type'] || '') && !a.isInline).map((a) => ({ id: a.id, nome: a.name || 'anexo', tipo: a.contentType || '', bytes: a.size || 0 })))
export const baixarAnexo = (cfg, emailId, anexoId) => chamar(async () => new Uint8Array(await graph(cfg).api(`/me/messages/${enc(emailId)}/attachments/${enc(anexoId)}/$value`).responseType(ResponseType.ARRAYBUFFER).get()))
// pasta do OneDrive (ou dos arquivos do canal): sem "pasta", abre a raiz
export const listarPasta = (cfg, pasta) => chamar(async () => {
  const raiz = await raizDosArquivos(cfg, false)
  const base = pasta ? `/drives/${enc(pasta.drive)}/items/${enc(pasta.id)}` : raiz.base
  const r = await graph(cfg).api(`${base}/children`).select('id,name,size,folder,file,lastModifiedDateTime,parentReference').top(200).orderby('name').get()
  return { onde: raiz.onde, itens: (r?.value || []).map((i) => ({ id: i.id, drive: i.parentReference?.driveId || '', nome: i.name, bytes: i.size || 0, pasta: !!i.folder, tipo: i.file?.mimeType || '', em: i.lastModifiedDateTime }))
    .sort((a, b) => (a.pasta === b.pasta ? a.nome.localeCompare(b.nome, 'pt-BR', { numeric: true }) : a.pasta ? -1 : 1)) }
})
// O conteúdo do arquivo é baixado pelo endereço temporário que a Microsoft entrega (vale poucos minutos e não leva a credencial).
export const baixarArquivo = (cfg, item) => chamar(async () => {
  const i = await graph(cfg).api(`/drives/${enc(item.drive)}/items/${enc(item.id)}`).select('id,name,@microsoft.graph.downloadUrl').get()
  const url = i?.['@microsoft.graph.downloadUrl']; if (!/^https:\/\//i.test(url || '')) throw new Error('A Microsoft não liberou o conteúdo deste arquivo.')
  const r = await fetch(url); if (!r.ok) throw Object.assign(new Error('download'), { statusCode: r.status })
  return new Uint8Array(await r.arrayBuffer())
})

// ----- conferência: uma chamada simples por serviço ligado, para a pessoa ver o que já funciona na conta dela
export async function testar(cfg) {
  const out = []; const passo = async (k, f) => { try { out.push({ k, ok: true, texto: await f() }) } catch (e) { out.push({ k, ok: false, texto: traduzir(e) }) } }
  await passo('conta', async () => { const m = await graph(cfg).api('/me').select('displayName,mail,userPrincipalName').get(); return `${m.displayName || ''} · ${m.mail || m.userPrincipalName || ''}`.replace(/^ · /, '') })
  if (out[0] && !out[0].ok) return out
  const tem = (e) => concedidos.some((c) => c.toLowerCase() === e.toLowerCase())
  if (cfg.servicos.onedrive) await passo('onedrive', async () => { const { base, onde } = await raizDosArquivos(cfg, false); await graph(cfg).api(base).select('id,name').get(); return `${onde} acessível. Os arquivos vão para a pasta ${cfg.pasta}.` })
  if (cfg.servicos.email) await passo('email', async () => { if (!tem('Mail.Send')) throw new Error('A permissão de envio de e-mail ainda não foi concedida. Desconecte e conecte a conta de novo para autorizar.'); return 'Envio de e-mail autorizado pela sua caixa.' })
  if (cfg.servicos.calendario) await passo('calendario', async () => { const c = await graph(cfg).api('/me/calendar').select('name').get(); return `Calendário “${c?.name || 'principal'}” acessível.` })
  if (cfg.servicos.teams) await passo('teams', async () => {
    if (!cfg.canal) { const n = ((await graph(cfg).api('/me/joinedTeams').select('id').get())?.value || []).length; return `Você participa de ${n} equipe(s). Falta a empresa escolher o canal dos avisos, em Configuração.` }
    const c = await graph(cfg).api(`/teams/${enc(cfg.equipe.id)}/channels/${enc(cfg.canal.id)}`).select('displayName').get(); return `Canal “${c?.displayName || cfg.canal.nome}” acessível.` })
  if (cfg.servicos.tarefas) await passo('tarefas', async () => {
    if (cfg.tarefas === 'planner' && cfg.plano) { const p = await graph(cfg).api(`/planner/plans/${enc(cfg.plano.id)}`).select('title').get(); return `Plano “${p?.title || cfg.plano.nome}” do Planner acessível.` }
    const n = ((await graph(cfg).api('/me/todo/lists').get())?.value || []).length; return `Microsoft To Do acessível (${n} lista(s)).` })
  if (cfg.servicos.entrada) await passo('entrada', async () => { if (!tem('Mail.Read')) throw new Error('A permissão de leitura de e-mail ainda não foi concedida. Desconecte e conecte a conta de novo para autorizar.')
    const c = await graph(cfg).api('/me/mailFolders/inbox').select('totalItemCount').get(); return `Caixa de entrada acessível (${c?.totalItemCount ?? 0} mensagens). Nada é trazido sem você escolher.` })
  return out
}

// ---------- erros da Microsoft em português, com o que fazer
export function traduzir(e) {
  if (!e) return 'A Microsoft não respondeu.'
  if (e.cause && !e.errorCode && !e.statusCode && e.message) return e.message   // já traduzido
  const cod = String(e.errorCode || e.code || ''); const msg = String(e.errorMessage || e.message || e); const st = e.statusCode
  const aad = (msg.match(/AADSTS\d+/) || [''])[0]
  const adm = 'Peça ao administrador do Microsoft 365 da empresa para aprovar o aplicativo da EAR (consentimento do administrador).'
  if (aad === 'AADSTS50011') return `O endereço de retorno não está cadastrado no aplicativo da Microsoft. Cadastre ${enderecoDeRetorno()} como URI de redirecionamento do tipo “Aplicativo de página única (SPA)”.`
  if (aad === 'AADSTS9002326' || aad === 'AADSTS7000218' || aad === 'AADSTS9002327') return `O endereço de retorno está cadastrado no tipo errado. No aplicativo da Microsoft, cadastre ${enderecoDeRetorno()} na plataforma “Aplicativo de página única (SPA)”, não em “Web”.`
  if (aad === 'AADSTS700016') return 'A Microsoft não encontrou o aplicativo neste diretório. Confira o ID do aplicativo e o ID do diretório na configuração.'
  if (aad === 'AADSTS90002' || aad === 'AADSTS900023' || aad === 'AADSTS900971') return 'A Microsoft não encontrou o diretório informado. Confira o ID do diretório na configuração.'
  if (aad === 'AADSTS50020' || aad === 'AADSTS500208' || aad === 'AADSTS50194') return 'Esta conta Microsoft não pertence ao diretório configurado. Use a conta da empresa.'
  if (aad === 'AADSTS90094' || aad === 'AADSTS900941' || aad === 'AADSTS65002') return 'A Microsoft exige a aprovação do administrador para estas permissões. ' + adm
  if (aad === 'AADSTS65001' || aad === 'AADSTS65004' || cod === 'consent_required' || cod === 'access_denied') return 'A conexão não foi autorizada: é preciso aceitar as permissões que a janela da Microsoft mostra. Se a janela pedir aprovação do administrador, ' + adm.charAt(0).toLowerCase() + adm.slice(1)
  if (aad === 'AADSTS50076' || aad === 'AADSTS50079' || aad === 'AADSTS53003') return 'A política de segurança da empresa na Microsoft exigiu uma verificação a mais (ou bloqueou este acesso). Conecte a conta de novo e conclua a verificação.'
  if (cod === 'user_cancelled') return 'Conexão cancelada.'
  if (cod === 'popup_window_error' || cod === 'empty_window_error') return 'O navegador não abriu a janela da Microsoft. Clique de novo; se repetir, permita janelas (pop-ups) para este site.'
  if (cod === 'timed_out' || cod === 'monitor_window_timeout') return 'A janela da Microsoft foi fechada antes de concluir, ou demorou demais. Clique de novo para conectar.'
  if (cod === 'interaction_in_progress') return 'Já há uma janela da Microsoft aberta. Conclua ou feche essa janela e tente de novo.'
  if (cod === 'interaction_in_progress_cancelled') return 'A conexão anterior foi cancelada.'
  if (/no_network_connectivity|post_request_failed|get_request_failed|endpoints_resolution_error|network_error/.test(cod) || /Failed to fetch|NetworkError|Load failed/i.test(msg)) return 'Sem conexão com a Microsoft. Verifique a internet e tente de novo.'
  if (/MailboxNotEnabledForRESTAPI|MailboxNotSupportedForRESTAPI/i.test(cod + msg)) return 'Esta conta não tem caixa de correio no Microsoft 365 (Exchange Online), então não envia e-mail nem agenda por aqui.'
  if (/ErrorInvalidRecipients|ErrorInvalidSmtpAddress/i.test(cod)) return 'Algum destinatário não é um endereço de e-mail válido. Confira e envie de novo.'
  if (/quotaLimitReached|insufficientStorage/i.test(cod) || st === 507) return 'Não há espaço livre no destino (OneDrive ou SharePoint).'
  if (st === 401 || /InvalidAuthenticationToken/i.test(cod)) return 'A Microsoft recusou a credencial. Desconecte e conecte a conta de novo, em Microsoft 365 → Minha conexão.'
  if (st === 403 || /accessDenied|Authorization_RequestDenied|Forbidden/i.test(cod)) return 'A sua conta Microsoft não tem permissão para isto. Se a permissão é nova, desconecte e conecte a conta de novo; se for bloqueio da empresa, ' + adm.charAt(0).toLowerCase() + adm.slice(1)
  if (st === 404 || /itemNotFound|NotFound/i.test(cod)) return 'A Microsoft não encontrou o destino (pasta, equipe, canal, plano ou mensagem). Confira a configuração em Microsoft 365.'
  if (st === 412 || st === 409) return 'O item foi alterado por outra pessoa no mesmo instante. Tente de novo.'
  if (st === 423 || /locked/i.test(cod)) return 'O arquivo está aberto ou bloqueado por outra pessoa. Feche-o e tente de novo.'
  if (st === 413) return 'O arquivo é grande demais para este envio.'
  if (st === 429 || /TooManyRequests|activityLimitReached/i.test(cod)) return 'A Microsoft pediu para aguardar um pouco antes de novos envios. Tente de novo em instantes.'
  if (st >= 500) return 'O serviço da Microsoft está com instabilidade. Tente de novo em instantes.'
  return 'A Microsoft respondeu: ' + msg.replace(/\s+/g, ' ').slice(0, 300)
}
