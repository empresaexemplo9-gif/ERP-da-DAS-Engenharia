// Envia por e-mail o link de validação do checklist ao dono do equipamento (ou à sede, se o equipamento é próprio).
// Só funciona depois de a empresa configurar o serviço de envio: segredos RESEND_API_KEY e EMAIL_REMETENTE na função.
// Sem eles, responde "não configurado" e a tela continua com o e-mail manual.
import { createClient } from 'npm:@supabase/supabase-js@2'

const cors = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' }
const json = (corpo: unknown, status = 200) => new Response(JSON.stringify(corpo), { status, headers: { ...cors, 'Content-Type': 'application/json' } })
const esc = (s: unknown) => String(s ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c] as string))

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors })
  if (req.method !== 'POST') return json({ erro: 'Método não permitido.' }, 405)
  const chave = Deno.env.get('RESEND_API_KEY'), remetente = Deno.env.get('EMAIL_REMETENTE')
  if (!chave || !remetente) return json({ erro: 'nao_configurado' }, 200)
  let id = '', link = ''
  try { const b = await req.json(); id = String(b?.id ?? ''); link = String(b?.link ?? '') } catch { return json({ erro: 'Pedido inválido.' }, 400) }
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)) return json({ erro: 'Pedido inválido.' }, 400)
  // tudo com as permissões de quem chamou: só quem enxerga o checklist consegue mandar
  const sb = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_ANON_KEY')!, { global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } }, auth: { persistSession: false } })
  const { data: c, error } = await sb.from('chk').select('id, tipo, status, token, obra_id, equipamentos(codigo, descricao, propriedade, email_dono), obras(codigo, nome)').eq('id', id).maybeSingle()
  if (error || !c || c.status !== 'finalizado' || !['entrada', 'saida'].includes(c.tipo)) return json({ erro: 'Checklist não encontrado ou ainda não finalizado.' }, 404)
  // o link enviado ao dono tem de ser o do próprio sistema: endereço do site (SITE_URL, se configurado; senão, a origem de quem chamou) + o token deste checklist
  const site = (Deno.env.get('SITE_URL') || req.headers.get('Origin') || '').replace(/\/+$/, '')
  if (!/^https?:\/\/[^/]+$/.test(site) || !(link === site || link.startsWith(site + '/') || link.startsWith(site + '#')) || !link.includes(String(c.token))) return json({ erro: 'Link de validação inválido.' }, 400)
  const eq = c.equipamentos as Record<string, string>, ob = c.obras as Record<string, string>
  let destino = eq?.email_dono || ''
  if (eq?.propriedade === 'proprio') { const { data: e } = await sb.from('empresa').select('email_equipamentos').limit(1).maybeSingle(); destino = e?.email_equipamentos || destino }
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(destino)) return json({ erro: 'O equipamento não tem e-mail do dono (ou da sede) cadastrado.' }, 400)
  const { error: e2 } = await sb.rpc('chk_registrar_envio', { p_id: id })
  if (e2) return json({ erro: e2.message }, 403)
  const assunto = `Checklist de ${c.tipo === 'entrada' ? 'entrada' : 'saída'} · ${eq.codigo} · ${ob.codigo}`
  const html = `<p>Olá,</p><p>O checklist de ${c.tipo === 'entrada' ? 'entrada' : 'saída'} do equipamento <b>${esc(eq.codigo)} · ${esc(eq.descricao)}</b> na obra ${esc(ob.codigo)} · ${esc(ob.nome)} foi finalizado.</p><p>Confira e valide ou conteste pelo link: <a href="${esc(link)}">${esc(link)}</a></p><p>Sem resposta no prazo, o checklist vale como validado.</p>`
  const r = await fetch('https://api.resend.com/emails', { method: 'POST', headers: { Authorization: `Bearer ${chave}`, 'Content-Type': 'application/json' }, body: JSON.stringify({ from: remetente, to: [destino], subject: assunto, html }) })
  if (!r.ok) return json({ erro: 'O serviço de e-mail recusou o envio.' }, 502)
  return json({ enviado: destino })
})
