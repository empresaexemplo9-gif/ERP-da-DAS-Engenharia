// Envia por e-mail o link de validação do checklist ao dono do equipamento (ou à sede, se o equipamento é próprio).
// Sai pela caixa da empresa na Microsoft 365, quando a parte do servidor do vínculo está configurada (ver ../_shared/microsoft.ts);
// senão, pelo serviço de envio (segredos RESEND_API_KEY e EMAIL_REMETENTE na função).
// Sem eles, responde "não configurado" e a tela continua com o e-mail manual.
import { createClient } from 'npm:@supabase/supabase-js@2'
import { transporteDeEmail, anotarEnvio } from '../_shared/microsoft.ts'

const cors = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' }
const json = (corpo: unknown, status = 200) => new Response(JSON.stringify(corpo), { status, headers: { ...cors, 'Content-Type': 'application/json' } })
const esc = (s: unknown) => String(s ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c] as string))

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors })
  if (req.method !== 'POST') return json({ erro: 'Método não permitido.' }, 405)
  // tudo com as permissões de quem chamou: só quem enxerga o checklist consegue mandar
  const sb = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_ANON_KEY')!, { global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } }, auth: { persistSession: false } })
  const envio = await transporteDeEmail(sb)
  if (!envio) return json({ erro: 'nao_configurado' }, 200)
  let id = '', link = ''
  try { const b = await req.json(); id = String(b?.id ?? ''); link = String(b?.link ?? '') } catch { return json({ erro: 'Pedido inválido.' }, 400) }
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)) return json({ erro: 'Pedido inválido.' }, 400)
  const { data: c, error } = await sb.from('chk').select('id, tipo, status, token, obra_id, data_hora, medidor, tanque, feito_por, equipamentos(codigo, descricao, propriedade, email_dono, medidor), obras(codigo, nome, chk_prazo_dias)').eq('id', id).maybeSingle()
  if (error || !c || c.status !== 'finalizado' || !['entrada', 'saida'].includes(c.tipo)) return json({ erro: 'Checklist não encontrado ou ainda não finalizado.' }, 404)
  // o link enviado ao dono tem de ser o do próprio sistema: endereço do site (SITE_URL, se configurado; senão, a origem de quem chamou) + o token deste checklist
  const site = (Deno.env.get('SITE_URL') || req.headers.get('Origin') || '').replace(/\/+$/, '')
  if (!/^https?:\/\/[^/]+$/.test(site) || !(link === site || link.startsWith(site + '/') || link.startsWith(site + '#')) || !link.includes(String(c.token))) return json({ erro: 'Link de validação inválido.' }, 400)
  const eq = c.equipamentos as Record<string, string>, ob = c.obras as Record<string, string>
  let destino = eq?.email_dono || ''
  if (eq?.propriedade === 'proprio') { const { data: e } = await sb.from('empresa').select('email_equipamentos').limit(1).maybeSingle(); destino = e?.email_equipamentos || destino }
  // pode haver mais de um e-mail (separados por vírgula, ponto e vírgula ou espaço): vai para todos os válidos
  const destinos = [...new Set(destino.split(/[,;\s]+/).map((s) => s.trim()).filter((s) => /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(s)))].slice(0, 10)
  if (!destinos.length) return json({ erro: 'O equipamento não tem e-mail do dono (ou da sede) cadastrado.' }, 400)
  const { error: e2 } = await sb.rpc('chk_registrar_envio', { p_id: id })
  if (e2) return json({ erro: e2.message }, 403)
  const tipoTxt = c.tipo === 'entrada' ? 'entrada' : 'saída'
  const assunto = `Checklist de ${tipoTxt} · ${eq.codigo} · ${ob.codigo}`
  // o e-mail leva os dados do checklist: data, medidor, tanque, itens NÃO OK e as fotos (links que valem pelo prazo de resposta)
  const prazo = Number((ob as Record<string, unknown>)?.chk_prazo_dias) || 5
  const quando = new Date(c.data_hora as string).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo', dateStyle: 'short', timeStyle: 'short' })
  const { data: nok } = await sb.from('chk_respostas').select('grupo, descricao, obs, foto_path').eq('chk_id', id).eq('resposta', 'nao_ok').order('ordem')
  const { data: fotos } = await sb.from('chk_fotos').select('tipo, path').eq('chk_id', id)
  const NOME: Record<string, string> = { frente: 'Frente', traseira: 'Traseira', lateral_esq: 'Lateral esquerda', lateral_dir: 'Lateral direita', painel: 'Painel com horímetro', pneus: 'Pneus', tanque: 'Marcador do tanque', avaria: 'Avaria' }
  const caminhos = [...(fotos || []).map((f) => ({ nome: NOME[f.tipo as string] || String(f.tipo), path: f.path as string })), ...(nok || []).filter((r) => r.foto_path).map((r) => ({ nome: `NÃO OK: ${r.descricao}`, path: r.foto_path as string }))].slice(0, 30)
  let linksFotos = ''
  if (caminhos.length) { const { data: ass } = await sb.storage.from('equip').createSignedUrls(caminhos.map((x) => x.path), prazo * 86400)
    const ok = (ass || []).map((a, i) => (a?.signedUrl ? `<li><a href="${esc(a.signedUrl)}">${esc(caminhos[i].nome)}</a></li>` : '')).join('')
    linksFotos = ok ? `<p><b>Fotos (${caminhos.length}):</b></p><ul>${ok}</ul>` : `<p><b>Fotos:</b> ${caminhos.length} foto(s) na página do link de validação.</p>` }
  const itens = (nok || []).length ? `<p><b>Itens NÃO OK (${nok!.length}):</b></p><ul>${nok!.map((r) => `<li>${esc(r.grupo)}: ${esc(r.descricao)}${r.obs ? ' · ' + esc(r.obs) : ''}</li>`).join('')}</ul>` : '<p><b>Itens NÃO OK:</b> nenhum.</p>'
  const html = `<p>Olá,</p><p>O checklist de ${tipoTxt} do equipamento <b>${esc(eq.codigo)} · ${esc(eq.descricao)}</b> na obra ${esc(ob.codigo)} · ${esc(ob.nome)} foi finalizado.</p>`
    + `<p><b>Data:</b> ${esc(quando)}${c.feito_por ? ' · feito por ' + esc(c.feito_por) : ''}<br><b>${eq.medidor === 'odometro' ? 'Odômetro' : 'Horímetro'}:</b> ${esc(c.medidor)}<br><b>Tanque:</b> ${esc(c.tanque)}</p>${itens}${linksFotos}`
    + `<p>Para <b>validar ou contestar</b>, com campo para comentário, acesse: <a href="${esc(link)}">${esc(link)}</a></p><p>Sem resposta em ${prazo} dia(s), o checklist é considerado validado.</p>`
  if (!(await envio.enviar(destinos, assunto, html))) return json({ erro: 'O serviço de e-mail recusou o envio.' }, 502)
  await anotarEnvio(sb, envio, { obra_id: c.obra_id as string, tela: 'Checklist de equipamentos', destino: destinos.join(', ') })
  return json({ enviado: destinos.join(', ') })
})
