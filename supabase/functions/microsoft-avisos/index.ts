// Avisos da Microsoft para a EAR (Microsoft Graph, "change notifications") e comando da parte do servidor do vínculo.
//
// Esta função atende a três tipos de chamada, no mesmo endereço:
//   1. a Microsoft confirmando o endereço ao criar a assinatura (?validationToken=...): devolve o texto recebido;
//   2. a Microsoft avisando que chegou e-mail na caixa da empresa: confere o segredo do aviso, busca remetente e assunto
//      e entrega ao banco, que registra e põe no sino de quem tem acesso total;
//   3. a EAR mandando (JSON com "acao"): situacao, testar, teste_envio, ligar, renovar, desligar. Só quem tem acesso total,
//      ou o agendamento diário do banco, que se identifica com a chave MS_CHAVE no cabeçalho x-ms-chave.
//
// A Microsoft chama sem credencial do Supabase: publicar esta função SEM a verificação de JWT (como a função "integracao").
// Segredos da função: MS_CLIENT_SECRET (segredo do aplicativo na Microsoft) e MS_CHAVE (texto longo e aleatório, criado
// pela Drap; o mesmo valor vai para o cofre do banco como "microsoft_chave"). Ver docs/microsoft-365.md.
import { createClient, type SupabaseClient } from 'npm:@supabase/supabase-js@2'
import { cfgMs, graphMs, erroMs, enviarPelaCaixa, temSegredo, type CfgMs } from '../_shared/microsoft.ts'

const URL_BANCO = Deno.env.get('SUPABASE_URL')!
const cors = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type, x-ms-chave', 'Access-Control-Allow-Methods': 'POST, OPTIONS' }
const json = (corpo: unknown, status = 200) => new Response(JSON.stringify(corpo), { status, headers: { ...cors, 'Content-Type': 'application/json' } })
const adm = createClient(URL_BANCO, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } })
const AQUI = URL_BANCO.replace(/\/+$/, '') + '/functions/v1/microsoft-avisos'
const DIAS = 2   // validade pedida a cada assinatura; o agendamento renova todo dia, então sempre sobra um dia de folga
const validade = () => new Date(Date.now() + DIAS * 86400e3).toISOString()
const recursoDe = (caixa: string) => `users/${caixa}/mailFolders('inbox')/messages`

// comparação que não entrega, pelo tempo de resposta, quantos caracteres conferem
function iguais(a: string, b: string) {
  if (a.length !== b.length) return false
  let d = 0; for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i)
  return d === 0
}
const chave = () => Deno.env.get('MS_CHAVE') || ''
const chaveBoa = () => chave().length >= 24
// o segredo que a Microsoft devolve em cada aviso é derivado da chave: a chave em si nunca sai daqui
let estadoGuardado = ''
async function estado() {
  if (!estadoGuardado) estadoGuardado = [...new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode('avisos:' + chave())))].map((b) => b.toString(16).padStart(2, '0')).join('')
  return estadoGuardado
}

// ---------- assinaturas
async function criar(c: CfgMs, por: string | null) {
  const r = await graphMs(c, '/subscriptions', { method: 'POST', body: JSON.stringify({ changeType: 'created', notificationUrl: AQUI, lifecycleNotificationUrl: AQUI,
    resource: recursoDe(c.caixa), expirationDateTime: validade(), clientState: await estado() }) })
  if (!r.ok) throw new Error(await erroMs(r))
  const s = await r.json()
  const { error } = await adm.from('microsoft_assinaturas').upsert({ id: s.id, recurso: s.resource || recursoDe(c.caixa), caixa: c.caixa, expira_em: s.expirationDateTime, ativa: true, criada_por: por, ultimo_erro: null })
  if (error) throw new Error('A assinatura foi criada na Microsoft, mas não foi gravada na EAR: ' + error.message)
  return s.id as string
}
async function encerrar(c: CfgMs | null, id: string, motivo: string | null) {
  if (c) await graphMs(c, `/subscriptions/${encodeURIComponent(id)}`, { method: 'DELETE' }).catch(() => null)   // se já não existe na Microsoft, tanto faz
  await adm.from('microsoft_assinaturas').update({ ativa: false, ultimo_erro: motivo }).eq('id', id)
}
// renova o que está ativo; a assinatura que a Microsoft já esqueceu (venceu, ou a caixa mudou) é refeita
async function renovar(c: CfgMs) {
  const { data } = await adm.from('microsoft_assinaturas').select('id, caixa').eq('ativa', true)
  let renovadas = 0, refeitas = 0; const erros: string[] = []
  for (const a of data ?? []) {
    try {
      if (a.caixa !== c.caixa) { await encerrar(c, a.id, 'A caixa da empresa mudou na configuração.'); await criar(c, 'renovação automática'); refeitas++; continue }
      const r = await graphMs(c, `/subscriptions/${encodeURIComponent(a.id)}`, { method: 'PATCH', body: JSON.stringify({ expirationDateTime: validade() }) })
      if (r.status === 404) { await encerrar(null, a.id, 'A assinatura tinha vencido na Microsoft e foi refeita.'); await criar(c, 'renovação automática'); refeitas++; continue }
      if (!r.ok) throw new Error(await erroMs(r))
      const s = await r.json()
      await adm.from('microsoft_assinaturas').update({ expira_em: s.expirationDateTime, renovada_em: new Date().toISOString(), ultimo_erro: null }).eq('id', a.id); renovadas++
    } catch (e) { const m = String((e as Error).message).slice(0, 500); erros.push(m); await adm.from('microsoft_assinaturas').update({ ultimo_erro: m }).eq('id', a.id) }
  }
  return { renovadas, refeitas, erros }
}

// ---------- avisos que chegam da Microsoft
type Aviso = { subscriptionId?: string; clientState?: string; changeType?: string; lifecycleEvent?: string; resourceData?: { id?: string } }
async function receber(avisos: Aviso[]) {
  const esperado = await estado(); let c: CfgMs | null | undefined
  for (const n of avisos.slice(0, 200)) {
    try {
      if (!n?.subscriptionId || !iguais(String(n.clientState || ''), esperado)) continue   // não veio de uma assinatura criada por esta função
      if (c === undefined) c = await cfgMs(adm)
      if (n.lifecycleEvent) {   // a Microsoft avisando sobre a própria assinatura
        if (n.lifecycleEvent === 'subscriptionRemoved') await adm.from('microsoft_assinaturas').update({ ativa: false, ultimo_erro: 'A Microsoft encerrou a assinatura. Ligue os avisos de novo.' }).eq('id', n.subscriptionId)
        else if (c) await renovar(c)
        continue
      }
      const item = n.resourceData?.id; if (!item) continue
      const { data: a } = await adm.from('microsoft_assinaturas').select('caixa').eq('id', n.subscriptionId).eq('ativa', true).maybeSingle()
      if (!a) continue
      let m: Record<string, any> | null = null
      if (c && n.changeType !== 'deleted') { const r = await graphMs(c, `/users/${encodeURIComponent(a.caixa)}/messages/${encodeURIComponent(item)}?$select=subject,from,receivedDateTime,hasAttachments`); if (r.ok) m = await r.json() }
      const de = m?.from?.emailAddress ? `${m.from.emailAddress.name || ''} <${m.from.emailAddress.address || ''}>`.trim() : null
      await adm.rpc('microsoft_aviso_registrar', { p_assinatura: n.subscriptionId, p_tipo: n.changeType || 'created', p_item: item, p_caixa: a.caixa, p_remetente: de, p_assunto: m?.subject ?? null,
        p_tem_anexo: m ? !!m.hasAttachments : null, p_recebido: m?.receivedDateTime ?? null })
    } catch (e) { console.error('microsoft aviso', (e as Error).message) }
  }
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors })
  if (req.method !== 'POST') return json({ erro: 'Método não permitido.' }, 405)
  // 1. confirmação do endereço: a Microsoft espera o mesmo texto de volta, em texto puro, em até 10 segundos
  const token = new URL(req.url).searchParams.get('validationToken')
  if (token !== null) return new Response(token.slice(0, 2000), { status: 200, headers: { 'Content-Type': 'text/plain; charset=utf-8' } })

  const texto = await req.text()
  if (texto.length > 1_000_000) return json({ erro: 'Pedido grande demais.' }, 413)
  let corpo: Record<string, any>
  try { corpo = JSON.parse(texto) } catch { return json({ erro: 'Pedido inválido.' }, 400) }

  // 2. avisos: responde na hora (a Microsoft desiste de quem demora) e processa em seguida
  if (Array.isArray(corpo?.value)) {
    if (!chaveBoa()) return new Response(null, { status: 202 })
    const tarefa = receber(corpo.value as Aviso[])
    const rt = (globalThis as any).EdgeRuntime
    if (rt?.waitUntil) rt.waitUntil(tarefa); else await tarefa
    return new Response(null, { status: 202 })
  }

  // 3. comandos da EAR
  const acao = String(corpo?.acao ?? '')
  const peloAgendamento = chaveBoa() && iguais(req.headers.get('x-ms-chave') || '', chave())
  let por: string | null = 'agendamento'; let meuEmail = ''; let eu: SupabaseClient | null = null
  if (!peloAgendamento) {
    eu = createClient(URL_BANCO, Deno.env.get('SUPABASE_ANON_KEY')!, { global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } }, auth: { persistSession: false } })
    const { data: pode } = await eu.rpc('microsoft_admin')
    if (pode !== true) return json({ erro: 'Só quem tem acesso total comanda a parte do servidor do vínculo com a Microsoft.' }, 403)
    const { data: nome } = await eu.rpc('meu_nome'); por = typeof nome === 'string' ? nome : null
    const { data: u } = await eu.auth.getUser(); meuEmail = u?.user?.email || ''
  } else if (acao !== 'renovar') return json({ erro: 'O agendamento só renova.' }, 400)

  const c = await cfgMs(adm)
  const situacao = async () => ({ segredo: temSegredo(), chave: chaveBoa(), caixa: c?.caixa || null, pronto: !!c && chaveBoa(), endereco: AQUI,
    assinaturas: (await adm.from('microsoft_assinaturas').select('id, caixa, expira_em, ativa, criada_por, criada_em, renovada_em, ultimo_erro').order('criada_em', { ascending: false }).limit(10)).data ?? [] })
  if (acao === 'situacao') return json(await situacao())
  if (acao === 'desligar') {   // desliga mesmo com a configuração incompleta: na EAR fica desligado e a Microsoft deixa a assinatura vencer
    const { data: ativas } = await adm.from('microsoft_assinaturas').select('id').eq('ativa', true)
    for (const a of ativas ?? []) await encerrar(c, a.id, `Desligada por ${por ?? 'quem tem acesso total'}.`)
    return json({ ok: 'Avisos desligados.', ...(await situacao()) })
  }
  if (!c) return json({ erro: !temSegredo() ? 'Falta gravar o segredo do aplicativo (MS_CLIENT_SECRET) nos segredos das funções.' : 'Falta informar a caixa da empresa em Microsoft 365 › Configuração (e o vínculo precisa estar ligado).' }, 400)
  try {
    if (acao === 'testar') {   // só consulta: confere o segredo e a permissão de leitura da caixa
      const r = await graphMs(c, `/users/${encodeURIComponent(c.caixa)}/mailFolders/inbox?$select=displayName,totalItemCount`)
      if (!r.ok) return json({ erro: await erroMs(r) }, 200)
      const p = await r.json(); return json({ ok: `Segredo aceito e caixa ${c.caixa} acessível (${p.totalItemCount ?? 0} mensagens na entrada).` })
    }
    if (acao === 'teste_envio') {
      if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(meuEmail)) return json({ erro: 'A sua conta na EAR não tem e-mail para receber o teste.' }, 400)
      const ok = await enviarPelaCaixa(c, [meuEmail], 'EAR · teste de envio automático', `<p>Este é um teste do envio automático da EAR pela caixa <b>${c.caixa}</b>, pedido por ${String(por ?? '').replace(/[&<>"]/g, '')}.</p><p>Se você recebeu, o resumo diário e o link do checklist já saem por esta caixa.</p>`)
      if (!ok) return json({ erro: 'A Microsoft recusou o envio pela caixa da empresa. Confira a permissão de aplicativo Mail.Send e o consentimento do administrador.' }, 200)
      // o teste entra no registro de envios no nome de quem pediu
      await eu!.from('microsoft_envios').insert({ tela: 'Microsoft 365', servico: 'automatico', destino: `${meuEmail} · teste pela caixa ${c.caixa}` }).then(() => null, () => null)
      return json({ ok: `E-mail de teste enviado para ${meuEmail} pela caixa ${c.caixa}.` })
    }
    if (!chaveBoa()) return json({ erro: 'Falta gravar a chave MS_CHAVE (24 caracteres ou mais) nos segredos das funções. Sem ela a EAR não tem como conferir que o aviso veio mesmo da Microsoft.' }, 400)
    if (acao === 'ligar') {
      // primeiro a nova; só depois de ela existir as anteriores são encerradas
      const { data: ativas } = await adm.from('microsoft_assinaturas').select('id').eq('ativa', true)
      const nova = await criar(c, por)
      for (const a of ativas ?? []) if (a.id !== nova) await encerrar(c, a.id, 'Substituída ao ligar de novo.')
      return json({ ok: `Avisos ligados: cada e-mail novo em ${c.caixa} aparece no sino de quem tem acesso total.`, ...(await situacao()) })
    }
    if (acao === 'renovar') { const r = await renovar(c); return json({ ok: `${r.renovadas} renovada(s), ${r.refeitas} refeita(s).`, ...r, ...(peloAgendamento ? {} : await situacao()) }, r.erros.length && !r.renovadas && !r.refeitas ? 502 : 200) }
  } catch (e) { return json({ erro: String((e as Error).message).slice(0, 500) }, 200) }
  return json({ erro: 'Ação desconhecida.' }, 400)
})
