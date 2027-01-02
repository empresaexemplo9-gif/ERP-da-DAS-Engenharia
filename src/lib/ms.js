// Vínculo com a Microsoft 365 — parte leve, que fica no pacote inicial.
// Lê a configuração da empresa (regra geral "microsoft"), diz quais serviços estão ligados e cuida do vínculo da pessoa
// (qual conta Microsoft é de qual usuário da EAR). O SDK da Microsoft (MSAL + Microsoft Graph) fica em ./microsoft.js
// e só é baixado quando alguém usa: quem não usa o vínculo não paga por ele na entrada do sistema.
//
// Nada aqui é segredo: o ID do aplicativo e o do diretório são públicos, e a conexão usa o fluxo de aplicativo de página
// única da Microsoft (código de autorização com PKCE), que não tem senha de aplicativo. As credenciais de cada pessoa
// ficam no navegador dela, guardadas pelo SDK, e nunca vão para o banco da EAR.
import { sb, q } from './sb'

export const GUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
export const DIRETORIO = /^([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}|common|organizations|consumers|[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+)$/i
const ESCOPO = /^[A-Za-z0-9._:/-]{3,120}$/
const REF = /^[A-Za-z0-9:@._!-]{6,200}$/

// Serviços que a empresa liga ou desliga. "escopos" são as permissões pedidas à Microsoft, todas delegadas: a EAR só faz,
// em nome da pessoa, o que a própria pessoa já pode fazer na conta dela. Para ligar um serviço novo no futuro, basta
// acrescentar aqui (ou, sem programação, informar a permissão em "Permissões adicionais" na tela Microsoft 365).
export const SERVICOS = [
  { k: 'onedrive', nome: 'OneDrive e SharePoint', faz: 'Salva a planilha da tela na nuvem da empresa, pronta para abrir no Excel.', escopos: ['Files.ReadWrite.All'] },
  { k: 'email', nome: 'Outlook · e-mail', faz: 'Envia a planilha da tela por e-mail, pela caixa de quem enviou.', escopos: ['Mail.Send'] },
  { k: 'calendario', nome: 'Outlook · calendário', faz: 'Agenda compromissos e reuniões do Teams a partir de qualquer tela.', escopos: ['Calendars.ReadWrite'] },
  { k: 'teams', nome: 'Teams', faz: 'Publica avisos no canal da empresa, com a planilha da tela anexada.', escopos: ['Team.ReadBasic.All', 'Channel.ReadBasic.All', 'ChannelMessage.Send', 'Files.ReadWrite.All'] },
  // Serviços acrescentados depois: nascem desligados (padrao: false), porque pedem permissão nova na conta de cada pessoa.
  { k: 'tarefas', nome: 'Tarefas · To Do e Planner', faz: 'Cria tarefa a partir de qualquer tela, na lista da pessoa (To Do) ou no plano da equipe (Planner).', escopos: ['Tasks.ReadWrite'], padrao: false },
  { k: 'entrada', nome: 'Receber da Microsoft', faz: 'Traz para a EAR anexos de e-mail do Outlook e arquivos do OneDrive, guardados na obra e registrados.', escopos: ['Mail.Read', 'Files.ReadWrite.All'], padrao: false },
]
// o serviço vem ligado quando a configuração não diz nada? Os quatro primeiros, sim; os acrescentados depois, não.
export const ligadoPorPadrao = (s) => s.padrao !== false

// endereço de retorno da conexão: é o que se cadastra no aplicativo, no portal da Microsoft
export const enderecoDeRetorno = () => window.location.origin + '/microsoft.html'

// nomes de arquivo e de pasta aceitos pelo OneDrive e pelo SharePoint
export const limparNome = (s) => String(s ?? '').normalize('NFC').replace(/["*:<>?/\\|#%~&{}]+/g, ' ').replace(/\s+/g, ' ').replace(/^[ .]+|[ .]+$/g, '').slice(0, 80)
export const limparPasta = (p) => String(p ?? '').split(/[\\/]+/).map(limparNome).filter(Boolean).slice(0, 6).join('/')
export const listaDeEmails = (t) => [...new Set(String(t ?? '').split(/[\s,;]+/).map((e) => e.trim().toLowerCase()).filter(Boolean))]
export const emailValido = (e) => /^[^@\s<>"']+@[^@\s<>"']+\.[^@\s<>"']+$/.test(e) && e.length <= 254

// A regra gravada vira a configuração usada pela tela; qualquer coisa fora do formato é descartada aqui (e também no banco).
export function lerConfig(valor) {
  const v = valor && typeof valor === 'object' && !Array.isArray(valor) ? valor : null
  if (!v || !GUID.test(v.clientId || '') || !DIRETORIO.test(v.tenant || '')) return null
  const ref = (x) => (x && typeof x.id === 'string' && REF.test(x.id) ? { id: x.id, nome: String(x.nome || '').slice(0, 120) } : null)
  const equipe = ref(v.equipe); const canal = equipe ? ref(v.canal) : null
  const plano = ref(v.plano); const balde = plano ? ref(v.balde) : null
  return {
    ativo: v.ativo !== false, clientId: v.clientId.toLowerCase(), tenant: v.tenant.toLowerCase(),
    servicos: Object.fromEntries(SERVICOS.map((s) => [s.k, ligadoPorPadrao(s) ? v.servicos?.[s.k] !== false : v.servicos?.[s.k] === true])),
    pasta: limparPasta(v.pasta) || 'EAR', destino: v.destino === 'canal' && canal ? 'canal' : 'pessoal', equipe, canal,
    // tarefas: na lista de quem cria (To Do) ou no plano e no grupo de tarefas escolhidos pela empresa (Planner)
    plano, balde, tarefas: v.tarefas === 'planner' && balde ? 'planner' : 'todo',
    // caixa da empresa usada pela parte do servidor (envios automáticos e avisos de e-mail novo); em branco = sem servidor
    caixa: emailValido(String(v.caixa || '').trim().toLowerCase()) ? String(v.caixa).trim().toLowerCase() : '',
    escopos: (Array.isArray(v.escopos) ? v.escopos : []).filter((e) => typeof e === 'string' && ESCOPO.test(e)).slice(0, 20),
  }
}
export const escoposDe = (cfg) => [...new Set(['User.Read', ...SERVICOS.filter((s) => cfg.servicos[s.k]).flatMap((s) => s.escopos), ...cfg.escopos])]
// o serviço está ligado e tem o que precisa para funcionar (o Teams precisa do canal escolhido)
export const servicoPronto = (cfg, k) => !!cfg?.servicos?.[k] && (k !== 'teams' || !!cfg.canal)
// serviços que aparecem no botão Microsoft do cabeçalho ("entrada" fica na tela Microsoft 365 › Receber)
export const SERVICOS_DO_MENU = ['onedrive', 'email', 'calendario', 'teams', 'tarefas']

// ---------- "Entrar com Microsoft" na tela de entrada
// Quem liga é o serviço de contas da plataforma (provedor Azure, no painel do Supabase). A EAR só pergunta se está ligado:
// ligado, o botão aparece na entrada; desligado ou sem resposta, não aparece. O segredo do aplicativo fica só naquele painel.
const SERVIDOR = String(import.meta.env.VITE_SUPABASE_URL || '').replace(/\/+$/, '')
export const retornoDaEntrada = () => SERVIDOR + '/auth/v1/callback'
let entrada = null
export const entradaMicrosoft = () => (entrada ||= fetch(SERVIDOR + '/auth/v1/settings', { headers: { apikey: import.meta.env.VITE_SUPABASE_KEY || '' } })
  .then((r) => (r.ok ? r.json() : null)).then((j) => j?.external?.azure === true, () => { entrada = null; return false }))

// ---------- SDK sob demanda
let carga = null
export const sdk = () => (carga ||= import('./microsoft').catch((e) => { carga = null; throw new Error(navigator.onLine ? 'Não foi possível baixar o componente da Microsoft. Recarregue a página e tente de novo.' : 'Sem internet: o vínculo com a Microsoft precisa de conexão.', { cause: e }) }))

// ---------- vínculo da pessoa
// A conexão fica guardada no navegador. Como um computador de obra costuma ser usado por mais de uma pessoa, ela só vale
// para o usuário da EAR que a fez: outro usuário que entre no mesmo navegador começa desconectado.
const DONO = 'ear-ms-dono'
const dono = { get: () => { try { return localStorage.getItem(DONO) } catch { return null } }, set: (v) => { try { v ? localStorage.setItem(DONO, v) : localStorage.removeItem(DONO) } catch { /* sem armazenamento */ } } }
const ouvintes = new Set(); let estado = { user: null, conta: undefined }   // conta: undefined = ainda não consultada; null = desconectada
const publicar = (user, conta) => { estado = { user, conta }; ouvintes.forEach((f) => f(conta)) }
export const aoMudarConta = (f) => { ouvintes.add(f); return () => ouvintes.delete(f) }
export const contaConhecida = (eu) => (estado.user === eu?.user_id ? estado.conta : undefined)

const registrar = async (eu, c) => {
  const atual = await sb.from('microsoft_contas').select('conta, ms_id').eq('user_id', eu.user_id).maybeSingle().then((r) => r.data, () => null)
  if (atual && atual.conta === c.conta && (atual.ms_id || '') === (c.id || '')) return
  await q(sb.from('microsoft_contas').upsert({ user_id: eu.user_id, conta: c.conta, nome: c.nome || null, diretorio: c.diretorio || null, ms_id: c.id || null, vinculada_em: new Date().toISOString() }))
}

// conta conectada neste navegador para este usuário (sem abrir janela): null quando não há
export async function contaConectada(cfg, eu) {
  if (!cfg || !eu?.user_id) return null
  const m = await sdk()
  if (dono.get() && dono.get() !== eu.user_id) { await m.esquecer(cfg).catch(() => null); dono.set(null) }
  const c = dono.get() === eu.user_id ? await m.contaAtual(cfg) : null
  publicar(eu.user_id, c); return c
}
// abre a janela da Microsoft para a pessoa escolher a conta e autorizar os serviços ligados, todos de uma vez
export async function conectar(cfg, eu) {
  const m = await sdk()
  if (dono.get() && dono.get() !== eu.user_id) { await m.esquecer(cfg).catch(() => null); dono.set(null) }
  const c = await m.conectar(cfg)
  dono.set(eu.user_id); publicar(eu.user_id, c)
  await registrar(eu, c)
  return c
}
export async function desconectar(cfg, eu) {
  const m = await sdk()
  await m.esquecer(cfg).catch(() => null); dono.set(null); publicar(eu.user_id, null)
  await q(sb.from('microsoft_contas').delete().eq('user_id', eu.user_id))
}
// ao sair da EAR neste navegador: a conexão com a Microsoft não fica para a próxima pessoa
export async function aoSair(cfg) {
  if (!dono.get()) return
  dono.set(null); publicar(null, undefined)
  if (cfg) await Promise.race([sdk().then((m) => m.esquecer(cfg)), new Promise((r) => setTimeout(r, 2500))]).catch(() => null)
}
// antes de usar um serviço: garante a conta conectada (abre a janela se for preciso) e devolve o SDK pronto
// Chamar direto do clique da pessoa: se for preciso abrir a janela da Microsoft, o navegador só deixa logo após um clique.
export async function usar(cfg, eu) {
  const m = await sdk()
  let c = (await contaConectada(cfg, eu)) || (await conectar(cfg, eu))
  if (m.precisaReconectar()) { c = await m.reconectar(cfg); publicar(eu.user_id, c); await registrar(eu, c) }
  return { m, conta: c }
}
// ao abrir o menu: baixa o SDK, lê a conta e já tenta renovar a credencial em silêncio, para o clique seguinte não esperar
export async function preparar(cfg, eu) {
  const c = await contaConectada(cfg, eu)
  if (c) (await sdk()).renovar(cfg).catch(() => null)
  return c
}
// registro do que saiu da plataforma (quem, quando, por qual serviço e para onde); falha aqui não desfaz o envio já feito
// o que foi trazido da Microsoft para a EAR: o arquivo vai para os anexos da obra e a linha fica no registro (não se altera nem se apaga)
export const LIMITE_RECEBER = 25 * 1024 * 1024
export async function guardarRecebido({ obraId, origem, remetente, assunto, nome, tipo, bytes, descricao, recebidoEm }) {
  const limpo = (limparNome(nome).replace(/\s+/g, '_').replace(/[^\w.\-]/g, '_') || 'arquivo').slice(-120)
  const path = `${obraId}/microsoft/${Date.now()}-${limpo}`
  const { error } = await sb.storage.from('anexos').upload(path, new Blob([bytes], { type: tipo || 'application/octet-stream' }), { contentType: tipo || 'application/octet-stream' })
  if (error) throw new Error(/row-level security|not authorized|unauthorized/i.test(error.message) ? 'O seu setor não anexa arquivos nesta obra.' : 'Não foi possível guardar o arquivo: ' + error.message)
  await q(sb.from('microsoft_recebidos').insert({ obra_id: obraId, origem, remetente: String(remetente || '').slice(0, 320) || null, assunto: String(assunto || '').slice(0, 500) || null,
    arquivo: String(nome || 'arquivo').slice(0, 300), tipo: String(tipo || '').slice(0, 200) || null, bytes: bytes.byteLength ?? bytes.length ?? null, path, descricao: String(descricao || '').slice(0, 500) || null, recebido_em: recebidoEm || null }))
  return path
}
export const registrarEnvio = (e) => sb.from('microsoft_envios').insert({ obra_id: e.obra_id || null, tela: e.tela || null, servico: e.servico, destino: String(e.destino || '').slice(0, 2000) || null,
  arquivo: String(e.arquivo || '').slice(0, 300) || null, link: String(e.link || '').slice(0, 2000) || null }).then((r) => !r.error, () => false)
