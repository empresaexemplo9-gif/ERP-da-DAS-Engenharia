// Parte do servidor do vínculo com a Microsoft 365: o que roda sem ninguém conectado.
// A tela usa a conta de cada pessoa (permissões delegadas, sem segredo). Aqui é o contrário: o aplicativo da empresa se
// identifica com o próprio segredo (credenciais do cliente) e usa permissões de aplicativo, concedidas pelo administrador
// do Microsoft 365. Por isso o segredo fica só nos segredos das funções (MS_CLIENT_SECRET): nunca no banco nem no navegador.
// O ID do aplicativo, o do diretório e a caixa da empresa vêm da regra "microsoft", gravada em Microsoft 365 › Configuração.
import type { SupabaseClient } from 'npm:@supabase/supabase-js@2'

const GUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
// no servidor o diretório tem de ser o da empresa (identificador ou domínio): "common" e afins não valem sem usuário
const DIRETORIO = /^([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}|[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+)$/i
const EMAIL = /^[^@\s<>"'\/\\?#]+@[^@\s<>"'\/\\?#]+\.[^@\s<>"'\/\\?#]+$/
export type CfgMs = { clientId: string; tenant: string; caixa: string }
export const GRAPH = 'https://graph.microsoft.com/v1.0'
export const temSegredo = () => (Deno.env.get('MS_CLIENT_SECRET') || '').length > 0

// configuração do servidor: null quando falta o segredo, a regra ou a caixa da empresa
export async function cfgMs(sb: SupabaseClient): Promise<CfgMs | null> {
  if (!temSegredo()) return null
  const { data } = await sb.from('regras').select('valor').eq('chave', 'microsoft').is('obra_id', null).maybeSingle()
  const v = data?.valor as Record<string, unknown> | undefined
  const caixa = String(v?.caixa ?? '').trim().toLowerCase()
  if (!v || v.ativo === false || !GUID.test(String(v.clientId ?? '')) || !DIRETORIO.test(String(v.tenant ?? '')) || !EMAIL.test(caixa) || caixa.length > 254) return null
  return { clientId: String(v.clientId).toLowerCase(), tenant: String(v.tenant).toLowerCase(), caixa }
}

// credencial do aplicativo: vale cerca de uma hora; guardada na memória da função enquanto ela estiver de pé
let guardada: { k: string; token: string; ate: number } | null = null
export async function tokenMs(c: CfgMs): Promise<string> {
  const k = c.clientId + '|' + c.tenant
  if (guardada && guardada.k === k && guardada.ate > Date.now() + 60_000) return guardada.token
  const r = await fetch(`https://login.microsoftonline.com/${c.tenant}/oauth2/v2.0/token`, { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ client_id: c.clientId, client_secret: Deno.env.get('MS_CLIENT_SECRET')!, scope: 'https://graph.microsoft.com/.default', grant_type: 'client_credentials' }) })
  const j = await r.json().catch(() => null)
  if (!r.ok || !j?.access_token) throw new Error(traduzirMs(r.status, String(j?.error_description || j?.error || '')))
  guardada = { k, token: j.access_token, ate: Date.now() + (Number(j.expires_in) || 3000) * 1000 }
  return guardada.token
}
export async function graphMs(c: CfgMs, caminho: string, init: RequestInit = {}): Promise<Response> {
  const token = await tokenMs(c)
  return fetch(GRAPH + caminho, { ...init, headers: { Authorization: `Bearer ${token}`, ...(init.body ? { 'Content-Type': 'application/json' } : {}), ...(init.headers || {}) } })
}
// resposta com erro da Microsoft vira frase em português, com o que fazer
export async function erroMs(r: Response): Promise<string> {
  const j = await r.json().catch(() => null)
  return traduzirMs(r.status, String(j?.error?.code || '') + ' ' + String(j?.error?.message || ''))
}
export function traduzirMs(status: number, texto: string): string {
  const aad = (texto.match(/AADSTS\d+/) || [''])[0]
  if (aad === 'AADSTS7000215' || aad === 'AADSTS7000216') return 'O segredo do aplicativo não confere. Gere um novo segredo no portal da Microsoft e grave o campo Valor (não o ID do segredo) em MS_CLIENT_SECRET.'
  if (aad === 'AADSTS7000222') return 'O segredo do aplicativo venceu. Gere um novo no portal da Microsoft e troque MS_CLIENT_SECRET.'
  if (aad === 'AADSTS700016' || aad === 'AADSTS90002') return 'A Microsoft não encontrou o aplicativo ou o diretório. Confira os dois identificadores em Microsoft 365 › Configuração.'
  if (status === 401 || status === 403 || /Authorization_RequestDenied|AccessDenied|ErrorAccessDenied/i.test(texto)) return 'O aplicativo não tem permissão de aplicativo para isto na Microsoft. O administrador do Microsoft 365 precisa adicionar as permissões de aplicativo e conceder o consentimento.'
  if (status === 404 || /ErrorInvalidUser|ResourceNotFound|MailboxNotEnabledForRESTAPI/i.test(texto)) return 'A Microsoft não encontrou a caixa da empresa informada (ou ela não tem correio no Microsoft 365). Confira o endereço em Microsoft 365 › Configuração.'
  if (status === 429) return 'A Microsoft pediu para aguardar um pouco. Tente de novo em instantes.'
  if (status >= 500) return 'O serviço da Microsoft está com instabilidade. Tente de novo em instantes.'
  return 'A Microsoft respondeu: ' + texto.replace(/\s+/g, ' ').trim().slice(0, 300)
}

// e-mail pela caixa da empresa (fica nos itens enviados dela)
export async function enviarPelaCaixa(c: CfgMs, para: string[], assunto: string, html: string): Promise<boolean> {
  const r = await graphMs(c, `/users/${encodeURIComponent(c.caixa)}/sendMail`, { method: 'POST',
    body: JSON.stringify({ message: { subject: assunto, body: { contentType: 'HTML', content: html }, toRecipients: para.map((e) => ({ emailAddress: { address: e } })) }, saveToSentItems: true }) })
  if (!r.ok) console.error('microsoft sendMail', r.status, await erroMs(r))
  return r.ok
}

// Por onde sai o e-mail automático da EAR: pela caixa da empresa na Microsoft, quando a parte do servidor está configurada;
// senão, pelo serviço de envio já usado (segredos RESEND_API_KEY e EMAIL_REMETENTE); sem nenhum dos dois, não há envio automático.
export type Transporte = { nome: 'microsoft' | 'resend'; de: string; enviar: (para: string[], assunto: string, html: string) => Promise<boolean> }
export async function transporteDeEmail(sb: SupabaseClient): Promise<Transporte | null> {
  const c = await cfgMs(sb).catch(() => null)
  if (c) return { nome: 'microsoft', de: c.caixa, enviar: (para, assunto, html) => enviarPelaCaixa(c, para, assunto, html).catch(() => false) }
  const chave = Deno.env.get('RESEND_API_KEY'), remetente = Deno.env.get('EMAIL_REMETENTE')
  if (!chave || !remetente) return null
  return { nome: 'resend', de: remetente, enviar: async (para, assunto, html) => (await fetch('https://api.resend.com/emails', { method: 'POST',
    headers: { Authorization: `Bearer ${chave}`, 'Content-Type': 'application/json' }, body: JSON.stringify({ from: remetente, to: para, subject: assunto, html }) })).ok }
}
// o envio pela Microsoft entra no registro de envios da EAR, no nome de quem pediu (falha aqui não desfaz o envio)
export async function anotarEnvio(sb: SupabaseClient, t: Transporte, e: { obra_id?: string | null; tela: string; destino: string }) {
  if (t.nome !== 'microsoft') return
  await sb.from('microsoft_envios').insert({ obra_id: e.obra_id || null, tela: e.tela, servico: 'automatico', destino: `${e.destino} · pela caixa ${t.de}`.slice(0, 2000) }).then(() => null, () => null)
}
